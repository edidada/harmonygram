/*
 * Copyright 2026 The HarmonyGram Authors
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { describe, expect, it } from 'vitest';
import { BytesReader, BytesWriter, ProtocolError } from '../src/main/ets/protocol/Bytes';
import {
  MAX_SKIP,
  SECRET_VERSION,
  SecretChatSession,
  SecretEnvelope,
  aadFor,
  advanceChain,
  deriveSessionKeys,
  nonceFor,
  readSecretEnvelope,
  writeSecretEnvelope
} from '../src/main/ets/crypto/ChainRatchet';
import { nodePrimitives, x25519Public, x25519Shared } from './support/node-primitives';

function bytes(count: number, seed: number = 1): Uint8Array {
  const out: Uint8Array = new Uint8Array(count);
  for (let i = 0; i < count; i++) {
    out[i] = (seed + i) & 0xff;
  }
  return out;
}

function pair(role: 'initiator' | 'responder' = 'initiator'): { a: SecretChatSession; b: SecretChatSession } {
  const shared: Uint8Array = bytes(32, 7);
  const salt: Uint8Array = bytes(16, 3);
  return {
    a: SecretChatSession.fromSharedSecret(9, shared, salt, 'initiator', nodePrimitives),
    b: SecretChatSession.fromSharedSecret(9, shared, salt, 'responder', nodePrimitives)
  };
}

const text = (value: string): Uint8Array => new TextEncoder().encode(value);
const utf8 = (value: Uint8Array): string => new TextDecoder().decode(value);
const hex = (value: Uint8Array): string => Buffer.from(value).toString('hex');

describe('chain ratchet primitives', () => {
  it('derives distinct directional chains from one shared secret', () => {
    const keys = deriveSessionKeys(bytes(32, 7), bytes(16, 3), nodePrimitives);
    expect(hex(keys.initiator)).not.toBe(hex(keys.responder));
    expect(keys.initiator).toHaveLength(32);
  });

  it('is deterministic for the same inputs', () => {
    const first = deriveSessionKeys(bytes(32, 7), bytes(16, 3), nodePrimitives);
    const second = deriveSessionKeys(bytes(32, 7), bytes(16, 3), nodePrimitives);
    expect(hex(first.initiator)).toBe(hex(second.initiator));
  });

  it('changes every chain key', () => {
    const chain: Uint8Array = bytes(32, 5);
    const first = advanceChain(chain, nodePrimitives);
    expect(hex(first.nextChainKey)).not.toBe(hex(chain));
    expect(hex(first.messageKey)).not.toBe(hex(first.nextChainKey));
    const second = advanceChain(first.nextChainKey, nodePrimitives);
    expect(hex(second.messageKey)).not.toBe(hex(first.messageKey));
  });

  it('rejects a short chain key', () => {
    expect(() => advanceChain(bytes(31), nodePrimitives)).toThrow(ProtocolError);
  });

  it('derives a nonce and aad from session and counter', () => {
    expect(hex(nonceFor(1, 2))).toBe('01000000' + '02000000' + '00000000');
    expect(hex(aadFor(1, 2))).toBe('01' + '01000000' + '02000000');
  });
});

describe('secret chat session', () => {
  it('round-trips a message between two roles', () => {
    const { a, b } = pair();
    const envelope: SecretEnvelope = a.encrypt(text('hello 秘密'));
    expect(utf8(b.decrypt(envelope))).toBe('hello 秘密');
    expect(a.pendingSendCounter).toBe(1);
    expect(b.pendingReceiveCounter).toBe(1);
  });

  it('round-trips in both directions', () => {
    const { a, b } = pair();
    expect(utf8(b.decrypt(a.encrypt(text('a to b'))))).toBe('a to b');
    expect(utf8(a.decrypt(b.encrypt(text('b to a'))))).toBe('b to a');
  });

  it('never reuses a key: two messages differ under identical plaintext', () => {
    const { a } = pair();
    const first: SecretEnvelope = a.encrypt(text('same'));
    const second: SecretEnvelope = a.encrypt(text('same'));
    expect(hex(first.ciphertext)).not.toBe(hex(second.ciphertext));
    expect(first.counter).toBe(0);
    expect(second.counter).toBe(1);
  });

  it('tolerates out-of-order delivery and caches skipped keys', () => {
    const { a, b } = pair();
    const envelopes: SecretEnvelope[] = [0, 1, 2, 3].map((index: number) => a.encrypt(text(`m${index}`)));
    expect(utf8(b.decrypt(envelopes[3]))).toBe('m3');
    expect(b.skippedCount).toBe(3);
    expect(utf8(b.decrypt(envelopes[1]))).toBe('m1');
    expect(utf8(b.decrypt(envelopes[0]))).toBe('m0');
    expect(utf8(b.decrypt(envelopes[2]))).toBe('m2');
    expect(b.skippedCount).toBe(0);
  });

  it('rejects a replay', () => {
    const { a, b } = pair();
    const envelope: SecretEnvelope = a.encrypt(text('once'));
    b.decrypt(envelope);
    expect(() => b.decrypt(envelope)).toThrow(/replay or too old/);
  });

  it('rejects a tampered ciphertext', () => {
    const { a, b } = pair();
    const envelope: SecretEnvelope = a.encrypt(text('integrity'));
    const tampered: SecretEnvelope = { ...envelope, ciphertext: envelope.ciphertext.slice() };
    (tampered.ciphertext as Uint8Array)[0] ^= 0xff;
    expect(() => b.decrypt(tampered)).toThrow();
  });

  it('rejects an envelope from another session', () => {
    const { a, b } = pair();
    const envelope: SecretEnvelope = a.encrypt(text('cross'));
    expect(() => b.decrypt({ ...envelope, sessionId: 10 })).toThrow(/another session/);
  });

  it('rejects an envelope too far ahead', () => {
    const { a, b } = pair();
    const envelope: SecretEnvelope = a.encrypt(text('far'));
    expect(() => b.decrypt({ ...envelope, counter: MAX_SKIP + 5 })).toThrow(/too far ahead/);
  });

  it('rejects a mismatched shared secret', () => {
    const salt: Uint8Array = bytes(16, 3);
    const a = SecretChatSession.fromSharedSecret(9, bytes(32, 7), salt, 'initiator', nodePrimitives);
    const stranger = SecretChatSession.fromSharedSecret(9, bytes(32, 8), salt, 'responder', nodePrimitives);
    expect(() => stranger.decrypt(a.encrypt(text('nope')))).toThrow();
  });
});

describe('secret envelope codec', () => {
  it('round-trips through the wire format', () => {
    const { a } = pair();
    const envelope: SecretEnvelope = a.encrypt(text('wire'));
    const writer: BytesWriter = new BytesWriter();
    writeSecretEnvelope(writer, envelope);
    const decoded: SecretEnvelope = readSecretEnvelope(new BytesReader(writer.toUint8Array()));
    expect(decoded.sessionId).toBe(envelope.sessionId);
    expect(decoded.counter).toBe(envelope.counter);
    expect(hex(decoded.nonce)).toBe(hex(envelope.nonce));
    expect(hex(decoded.ciphertext)).toBe(hex(envelope.ciphertext));
  });

  it('rejects an unknown version', () => {
    const bytesValue: Uint8Array = new Uint8Array([99, 1, 0, 0, 0, 0, 0, 0, 0, 12]);
    expect(() => readSecretEnvelope(new BytesReader(bytesValue))).toThrow(/unsupported secret envelope version/);
  });

  it('rejects a bad nonce length', () => {
    const writer: BytesWriter = new BytesWriter();
    writer.u8(SECRET_VERSION).u32(1).u32(0).bytesBlock(new Uint8Array(8)).bytesBlock(new Uint8Array(16));
    expect(() => readSecretEnvelope(new BytesReader(writer.toUint8Array()))).toThrow(/nonce must be 12 bytes/);
  });
});

describe('x25519 handshake (RFC 7748 §6.1)', () => {
  const aliceSecret: Uint8Array = Buffer.from(
    '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a',
    'hex'
  );
  const alicePublic: Uint8Array = Buffer.from(
    '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a',
    'hex'
  );
  const bobSecret: Uint8Array = Buffer.from(
    '5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb',
    'hex'
  );
  const bobPublic: Uint8Array = Buffer.from(
    'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f',
    'hex'
  );
  const shared: string = '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742';

  it('derives the published public keys', () => {
    expect(hex(x25519Public(aliceSecret))).toBe(hex(alicePublic));
    expect(hex(x25519Public(bobSecret))).toBe(hex(bobPublic));
  });

  it('agrees on the shared secret', () => {
    expect(hex(x25519Shared(aliceSecret, bobPublic))).toBe(shared);
    expect(hex(x25519Shared(bobSecret, alicePublic))).toBe(shared);
  });
});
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

import { BytesReader, BytesWriter, ProtocolError } from '../protocol/Bytes';

/**
 * Symmetric-key ratchet for secret chats.
 *
 * Honest scope: this is a *chain* ratchet with per-message keys and out-of-order
 * tolerance, modelled on the symmetric half of the Signal Double Ratchet. It is
 * NOT the full protocol:
 *
 *  - there is no DH ratchet step, so there is no post-compromise security;
 *  - skipped keys live in memory only (the caller persists them);
 *  - it has not been audited.
 *
 * What it does give: every message is sealed with a one-shot key derived from
 * the chain, the chain advances on use, and a replayed or reordered envelope
 * either decrypts against a stored key or is rejected. That is strictly better
 * than "AES with one long-lived key", which is what most hobby clients ship.
 *
 * Primitives are injected so the ArkTS runtime can use HUKS/cryptoFramework
 * while the tests use node:crypto — and so the exact same algebra is checked
 * against Swift/CommonCrypto by the shared vectors.
 */

export interface RatchetPrimitives {
  /** HMAC-SHA256(key, data) -> 32 bytes. */
  hmacSha256(key: Uint8Array, data: Uint8Array): Uint8Array;
  /** HKDF-SHA256 extract-and-expand. */
  hkdfSha256(ikm: Uint8Array, salt: Uint8Array, info: Uint8Array, length: number): Uint8Array;
  /** AES-256-GCM seal -> ciphertext || tag. */
  seal(key: Uint8Array, nonce: Uint8Array, plaintext: Uint8Array, aad: Uint8Array): Uint8Array;
  /** AES-256-GCM open -> plaintext, throws when the tag does not verify. */
  open(key: Uint8Array, nonce: Uint8Array, ciphertext: Uint8Array, aad: Uint8Array): Uint8Array;
}

export const SECRET_VERSION: number = 1;
/** How far ahead of the expected counter an envelope may arrive. */
export const MAX_SKIP: number = 2000;
const CHAIN_MESSAGE_KEY: number = 0x01;
const CHAIN_NEXT_KEY: number = 0x02;
const ROOT_KEY_LENGTH: number = 32;
const INFO_ROOT: string = 'hgtp1-secret-root-v1';
const INFO_INITIATOR: string = 'hgtp1-secret-i2r-v1';
const INFO_RESPONDER: string = 'hgtp1-secret-r2i-v1';

export type SecretRole = 'initiator' | 'responder';

export interface ChainStep {
  readonly messageKey: Uint8Array;
  readonly nextChainKey: Uint8Array;
}

function concat(first: Uint8Array, second: Uint8Array): Uint8Array {
  const out: Uint8Array = new Uint8Array(first.length + second.length);
  out.set(first, 0);
  out.set(second, first.length);
  return out;
}

function utf8Bytes(text: string): Uint8Array {
  const encoded: Uint8Array = new Uint8Array(text.length);
  let length: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code > 0x7f) {
      throw new ProtocolError('non-ascii info string');
    }
    encoded[length++] = code;
  }
  return encoded.slice(0, length);
}

/** Derives the chain key for the next message and the message key for this one. */
export function advanceChain(chainKey: Uint8Array, primitives: RatchetPrimitives): ChainStep {
  if (chainKey.length !== 32) {
    throw new ProtocolError('chain key must be 32 bytes');
  }
  return {
    messageKey: primitives.hmacSha256(chainKey, new Uint8Array([CHAIN_MESSAGE_KEY])),
    nextChainKey: primitives.hmacSha256(chainKey, new Uint8Array([CHAIN_NEXT_KEY]))
  };
}

/**
 * Turns an X25519 shared secret into the two directional chain keys.
 *
 * `salt` binds the handshake: both sides pass the same value (in practice the
 * hash of the two public keys in canonical order), which stops a reflective
 * replay of one side's DH output into the other side's slot.
 */
export function deriveSessionKeys(
  sharedSecret: Uint8Array,
  salt: Uint8Array,
  primitives: RatchetPrimitives
): { readonly initiator: Uint8Array; readonly responder: Uint8Array } {
  if (sharedSecret.length !== 32) {
    throw new ProtocolError('shared secret must be 32 bytes');
  }
  const root: Uint8Array = primitives.hkdfSha256(
    sharedSecret,
    salt,
    utf8Bytes(INFO_ROOT),
    ROOT_KEY_LENGTH
  );
  return {
    initiator: primitives.hkdfSha256(root, salt, utf8Bytes(INFO_INITIATOR), ROOT_KEY_LENGTH),
    responder: primitives.hkdfSha256(root, salt, utf8Bytes(INFO_RESPONDER), ROOT_KEY_LENGTH)
  };
}

/** Sealed message as it appears on the wire inside a secret chat. */
export interface SecretEnvelope {
  readonly version: number;
  readonly sessionId: number;
  readonly counter: number;
  readonly nonce: Uint8Array;
  readonly ciphertext: Uint8Array;
}

/** 12-byte nonce: session id and counter, both little endian. Never random —
 * determinism is what lets both clients be checked against the same vectors. */
export function nonceFor(sessionId: number, counter: number): Uint8Array {
  const nonce: Uint8Array = new Uint8Array(12);
  for (let i = 0; i < 4; i++) {
    nonce[i] = (sessionId >>> (8 * i)) & 0xff;
  }
  for (let i = 0; i < 8; i++) {
    nonce[4 + i] = i < 4 ? (counter >>> (8 * i)) & 0xff : 0;
  }
  return nonce;
}

/** Additional data bound into the tag: version, session, counter. */
export function aadFor(sessionId: number, counter: number): Uint8Array {
  const aad: Uint8Array = new Uint8Array(9);
  aad[0] = SECRET_VERSION;
  for (let i = 0; i < 4; i++) {
    aad[1 + i] = (sessionId >>> (8 * i)) & 0xff;
  }
  for (let i = 0; i < 4; i++) {
    aad[5 + i] = (counter >>> (8 * i)) & 0xff;
  }
  return aad;
}

export function writeSecretEnvelope(writer: BytesWriter, envelope: SecretEnvelope): void {
  writer.u8(envelope.version);
  writer.u32(envelope.sessionId);
  writer.u32(envelope.counter);
  writer.bytesBlock(envelope.nonce);
  writer.bytesBlock(envelope.ciphertext);
}

export function readSecretEnvelope(reader: BytesReader): SecretEnvelope {
  const version: number = reader.u8();
  if (version !== SECRET_VERSION) {
    throw new ProtocolError(`unsupported secret envelope version ${version}`);
  }
  const sessionId: number = reader.u32();
  const counter: number = reader.u32();
  const nonce: Uint8Array = reader.bytesBlock();
  if (nonce.length !== 12) {
    throw new ProtocolError('secret envelope nonce must be 12 bytes');
  }
  const ciphertext: Uint8Array = reader.bytesBlock();
  if (ciphertext.length < 16) {
    throw new ProtocolError('secret envelope ciphertext shorter than a GCM tag');
  }
  return { version, sessionId, counter, nonce, ciphertext };
}

/**
 * One direction-safe ratchet session.
 *
 * The initiator seals on the `i2r` chain and opens on `r2i`; the responder does
 * the opposite. Sharing a single chain in both directions would make two
 * simultaneous messages reuse a key, which is exactly the failure mode that
 * breaks GCM.
 */
export class SecretChatSession {
  readonly sessionId: number;
  private readonly primitives: RatchetPrimitives;
  private sendChain: Uint8Array;
  private receiveChain: Uint8Array;
  private sendCounter: number = 0;
  private receiveCounter: number = 0;
  private skipped: Map<number, Uint8Array> = new Map<number, Uint8Array>();

  private constructor(
    sessionId: number,
    primitives: RatchetPrimitives,
    sendChain: Uint8Array,
    receiveChain: Uint8Array
  ) {
    this.sessionId = sessionId;
    this.primitives = primitives;
    this.sendChain = sendChain;
    this.receiveChain = receiveChain;
  }

  static fromSharedSecret(
    sessionId: number,
    sharedSecret: Uint8Array,
    salt: Uint8Array,
    role: SecretRole,
    primitives: RatchetPrimitives
  ): SecretChatSession {
    const keys = deriveSessionKeys(sharedSecret, salt, primitives);
    const send: Uint8Array = role === 'initiator' ? keys.initiator : keys.responder;
    const receive: Uint8Array = role === 'initiator' ? keys.responder : keys.initiator;
    return new SecretChatSession(sessionId, primitives, send, receive);
  }

  get pendingSendCounter(): number {
    return this.sendCounter;
  }

  get pendingReceiveCounter(): number {
    return this.receiveCounter;
  }

  get skippedCount(): number {
    return this.skipped.size;
  }

  /** Seals `plaintext` and advances the sending chain. */
  encrypt(plaintext: Uint8Array): SecretEnvelope {
    const counter: number = this.sendCounter;
    const step: ChainStep = advanceChain(this.sendChain, this.primitives);
    this.sendChain = step.nextChainKey;
    this.sendCounter = counter + 1;

    const nonce: Uint8Array = nonceFor(this.sessionId, counter);
    const aad: Uint8Array = aadFor(this.sessionId, counter);
    const ciphertext: Uint8Array = this.primitives.seal(step.messageKey, nonce, plaintext, aad);
    return { version: SECRET_VERSION, sessionId: this.sessionId, counter, nonce, ciphertext };
  }

  /**
   * Opens an envelope, tolerating out-of-order delivery within {@link MAX_SKIP}.
   *
   * Replays fail: a key is removed from the skipped map the moment it is used,
   * and counters behind the receive window have no key at all.
   */
  decrypt(envelope: SecretEnvelope): Uint8Array {
    if (envelope.sessionId !== this.sessionId) {
      throw new ProtocolError('secret envelope belongs to another session');
    }
    const aad: Uint8Array = aadFor(this.sessionId, envelope.counter);

    const stored: Uint8Array | undefined = this.skipped.get(envelope.counter);
    if (stored !== undefined) {
      const plaintext: Uint8Array = this.primitives.open(stored, envelope.nonce, envelope.ciphertext, aad);
      this.skipped.delete(envelope.counter);
      return plaintext;
    }

    if (envelope.counter < this.receiveCounter) {
      throw new ProtocolError(`secret envelope ${envelope.counter} is a replay or too old`);
    }
    if (envelope.counter - this.receiveCounter > MAX_SKIP) {
      throw new ProtocolError(`secret envelope ${envelope.counter} is too far ahead`);
    }

    let chain: Uint8Array = this.receiveChain;
    let counter: number = this.receiveCounter;
    let messageKey: Uint8Array | undefined = undefined;
    while (counter <= envelope.counter) {
      const step: ChainStep = advanceChain(chain, this.primitives);
      if (counter === envelope.counter) {
        messageKey = step.messageKey;
      } else {
        if (this.skipped.size >= MAX_SKIP) {
          throw new ProtocolError('skipped key store is full');
        }
        this.skipped.set(counter, step.messageKey);
      }
      chain = step.nextChainKey;
      counter += 1;
    }
    this.receiveChain = chain;
    this.receiveCounter = envelope.counter + 1;

    if (messageKey === undefined) {
      throw new ProtocolError('internal ratchet error: no message key produced');
    }
    return this.primitives.open(messageKey, envelope.nonce, envelope.ciphertext, aad);
  }
}

export { concat as concatBytes, utf8Bytes as asciiInfo };
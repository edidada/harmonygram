/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { BytesReader, BytesWriter, ProtocolError } from '../src/main/ets/protocol/Bytes';
import {
  DoubleRatchetSession,
  RATCHET_VERSION,
  RatchetHeader,
  RatchetMessage,
  ratchetAad,
  readRatchetHeader,
  writeRatchetHeader
} from '../src/main/ets/crypto/DoubleRatchet';
import { keyPairFromSecret, secretKey, scriptedDh } from './support/node-dh';

const SESSION: number = 0x10203040;
const SHARED: Uint8Array = new Uint8Array(32).fill(0x5a);

function text(value: string): Uint8Array {
  return new Uint8Array(Buffer.from(value, 'utf8'));
}

function utf8(bytes: Uint8Array): string {
  return Buffer.from(bytes).toString('utf8');
}

function bobPair(): { privateKey: Uint8Array; publicKey: Uint8Array } {
  return keyPairFromSecret(secretKey(11));
}

/**
 * Alice starts with key 1 and generates one key per ratchet step (2, 3, 4);
 * Bob is handed key 11 and generates 12 then 13. Seeds are fixed so the same
 * conversation can be replayed byte for byte by the Swift client.
 */
function build(): { alice: DoubleRatchetSession; bob: DoubleRatchetSession } {
  const alice: DoubleRatchetSession = DoubleRatchetSession.initiator(
    SESSION,
    SHARED,
    bobPair().publicKey,
    scriptedDh([1, 2, 3, 4]).primitives
  );
  const bob: DoubleRatchetSession = DoubleRatchetSession.responder(
    SESSION,
    SHARED,
    bobPair(),
    scriptedDh([12, 13]).primitives
  );
  return { alice, bob };
}

describe('DoubleRatchetSession', () => {
  it('derives a sending chain for the initiator but not for the responder', () => {
    const { alice, bob } = build();
    expect(alice.canSend).toBe(true);
    expect(bob.canSend).toBe(false);
    expect(() => bob.encrypt(text('nope'))).toThrow(/no sending chain/);
  });

  it('carries a round trip across two ratchet steps', () => {
    const { alice, bob } = build();

    const a1: RatchetMessage = alice.encrypt(text('a1'));
    expect(utf8(bob.decrypt(a1.header, a1.ciphertext))).toBe('a1');
    expect(bob.canSend).toBe(true);

    const b1: RatchetMessage = bob.encrypt(text('b1'));
    expect(utf8(alice.decrypt(b1.header, b1.ciphertext))).toBe('b1');

    const a2: RatchetMessage = alice.encrypt(text('a2'));
    expect(utf8(bob.decrypt(a2.header, a2.ciphertext))).toBe('a2');

    // Alice sent two messages total (both on separate chains, counter resets).
    expect(alice.sendingCounter).toBe(1);
    // Bob rotated his key when a2 arrived and has not sent on the new chain yet.
    expect(bob.sendingCounter).toBe(0);
  });

  it('tolerates out-of-order delivery within a chain', () => {
    const { alice, bob } = build();
    const first: RatchetMessage = alice.encrypt(text('one'));
    const second: RatchetMessage = alice.encrypt(text('two'));
    expect(utf8(bob.decrypt(second.header, second.ciphertext))).toBe('two');
    expect(bob.storedKeyCount).toBe(1);
    expect(utf8(bob.decrypt(first.header, first.ciphertext))).toBe('one');
    expect(bob.storedKeyCount).toBe(0);
  });

  it('rejects replays and messages from a foreign session', () => {
    const { alice, bob } = build();
    const a1: RatchetMessage = alice.encrypt(text('once'));
    bob.decrypt(a1.header, a1.ciphertext);
    expect(() => bob.decrypt(a1.header, a1.ciphertext)).toThrow(ProtocolError);

    const stranger: DoubleRatchetSession = DoubleRatchetSession.responder(
      SESSION + 1,
      SHARED,
      bobPair(),
      scriptedDh([12]).primitives
    );
    expect(() => stranger.decrypt(a1.header, a1.ciphertext)).toThrow(/another session/);
  });

  it('binds the header into the AAD', () => {
    const { alice, bob } = build();
    const a1: RatchetMessage = alice.encrypt(text('bound'));
    const tampered: RatchetHeader = {
      ...a1.header,
      previousChainLength: a1.header.previousChainLength + 1
    };
    expect(() => bob.decrypt(tampered, a1.ciphertext)).toThrow(ProtocolError);
  });

  it('recovers after a compromise once the compromised side ratchets', () => {
    const { alice, bob } = build();

    // Bob reads one message, then an attacker copies his complete state.
    const a1: RatchetMessage = alice.encrypt(text('before'));
    expect(utf8(bob.decrypt(a1.header, a1.ciphertext))).toBe('before');
    const stolen = bob.exportState();

    // Normal traffic continues. The attacker can follow it: this is expected,
    // and is exactly what "post-compromise" means — the loss is temporary.
    const b1: RatchetMessage = bob.encrypt(text('b1'));
    expect(utf8(alice.decrypt(b1.header, b1.ciphertext))).toBe('b1');
    const a2: RatchetMessage = alice.encrypt(text('a2'));
    expect(utf8(bob.decrypt(a2.header, a2.ciphertext))).toBe('a2');

    // Bob's next message uses a ratchet key generated *after* the theft, so the
    // stolen root key cannot produce it.
    const b2: RatchetMessage = bob.encrypt(text('after'));
    expect(utf8(alice.decrypt(b2.header, b2.ciphertext))).toBe('after');

    const attacker: DoubleRatchetSession = DoubleRatchetSession.fromState(
      stolen,
      scriptedDh([99]).primitives
    );
    expect(() => attacker.decrypt(b2.header, b2.ciphertext)).toThrow(ProtocolError);
  });

  it('survives a restart through a snapshot', () => {
    const { alice, bob } = build();
    const a1: RatchetMessage = alice.encrypt(text('persisted'));
    bob.decrypt(a1.header, a1.ciphertext);

    const restored: DoubleRatchetSession = DoubleRatchetSession.fromState(
      bob.exportState(),
      scriptedDh([77]).primitives
    );
    const b1: RatchetMessage = restored.encrypt(text('still here'));
    expect(utf8(alice.decrypt(b1.header, b1.ciphertext))).toBe('still here');
  });

  it('round-trips the header codec', () => {
    const { alice } = build();
    const a1: RatchetMessage = alice.encrypt(text('header'));
    const writer: BytesWriter = new BytesWriter();
    writeRatchetHeader(writer, a1.header);
    const parsed: RatchetHeader = readRatchetHeader(new BytesReader(writer.toUint8Array()));
    expect(parsed.version).toBe(RATCHET_VERSION);
    expect(parsed.sessionId).toBe(a1.header.sessionId);
    expect(parsed.counter).toBe(a1.header.counter);
    expect(parsed.previousChainLength).toBe(a1.header.previousChainLength);
    expect(Array.from(parsed.publicKey)).toEqual(Array.from(a1.header.publicKey));
    expect(Array.from(ratchetAad(parsed))).toEqual(Array.from(ratchetAad(a1.header)));
  });

  it('rejects a header with the wrong version or key length', () => {
    const writer: BytesWriter = new BytesWriter();
    writer.u8(RATCHET_VERSION + 1);
    writer.u32(SESSION);
    writer.u32(0);
    writer.u32(0);
    writer.bytesBlock(new Uint8Array(32));
    expect(() => readRatchetHeader(new BytesReader(writer.toUint8Array()))).toThrow(/version/);

    const short: BytesWriter = new BytesWriter();
    short.u8(RATCHET_VERSION);
    short.u32(SESSION);
    short.u32(0);
    short.u32(0);
    short.bytesBlock(new Uint8Array(16));
    expect(() => readRatchetHeader(new BytesReader(short.toUint8Array()))).toThrow(/32 bytes/);
  });
});
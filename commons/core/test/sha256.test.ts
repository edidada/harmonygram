/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { Sha256, sha256Hex } from '../src/main/ets/crypto/Sha256';
import { ProtocolError } from '../src/main/ets/protocol/Bytes';

function ascii(text: string): Uint8Array {
  return new Uint8Array(Buffer.from(text, 'utf8'));
}

describe('Sha256', () => {
  it('matches the NIST vectors', () => {
    expect(sha256Hex(new Uint8Array(0))).toBe(
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'
    );
    expect(sha256Hex(ascii('abc'))).toBe(
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
    );
    expect(
      sha256Hex(ascii('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'))
    ).toBe('248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1');
  });

  it('hashes the 1,000,000 "a" vector incrementally', () => {
    const hasher: Sha256 = new Sha256();
    const block: Uint8Array = new Uint8Array(1000).fill(0x61);
    for (let i = 0; i < 1000; i++) {
      hasher.update(block);
    }
    expect(hasher.hexDigest()).toBe(
      'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0'
    );
  });

  it('gives the same digest regardless of how the input is split', () => {
    const message: Uint8Array = new Uint8Array(200);
    for (let i = 0; i < message.length; i++) {
      message[i] = (i * 37) & 0xff;
    }
    const whole: string = sha256Hex(message);
    for (const split of [1, 55, 56, 63, 64, 65, 127]) {
      const hasher: Sha256 = new Sha256();
      for (let offset = 0; offset < message.length; offset += split) {
        hasher.update(message.subarray(offset, Math.min(offset + split, message.length)));
      }
      expect(hasher.hexDigest()).toBe(whole);
    }
  });

  it('refuses a second digest and further updates after finishing', () => {
    const hasher: Sha256 = new Sha256().update(ascii('abc'));
    hasher.hexDigest();
    expect(() => hasher.hexDigest()).toThrow(ProtocolError);
    expect(() => hasher.update(ascii('x'))).toThrow(ProtocolError);
  });
});
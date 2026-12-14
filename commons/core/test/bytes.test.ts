/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import {
  BytesReader,
  BytesWriter,
  ProtocolError,
  decodeUtf8,
  encodeUtf8
} from '../src/main/ets/protocol/Bytes';

describe('BytesWriter / BytesReader', () => {
  it('round-trips unsigned and signed 32-bit integers', () => {
    const buffer: Uint8Array = new BytesWriter()
      .u32(0)
      .u32(0xffffffff)
      .i32(-1)
      .i32(-2147483648)
      .i32(2147483647)
      .toUint8Array();
    const reader: BytesReader = new BytesReader(buffer);
    expect(reader.u32()).toBe(0);
    expect(reader.u32()).toBe(0xffffffff);
    expect(reader.i32()).toBe(-1);
    expect(reader.i32()).toBe(-2147483648);
    expect(reader.i32()).toBe(2147483647);
    expect(reader.remaining).toBe(0);
  });

  it('round-trips 64-bit halves', () => {
    const buffer: Uint8Array = new BytesWriter().u64(0xdeadbeef, 0x01020304).toUint8Array();
    expect(Array.from(buffer)).toEqual([0x04, 0x03, 0x02, 0x01, 0xef, 0xbe, 0xad, 0xde]);
    expect(new BytesReader(buffer).u64()).toEqual({ hi: 0xdeadbeef, lo: 0x01020304 });
  });

  it('round-trips varUint at every boundary', () => {
    const values: number[] = [0, 1, 127, 128, 16383, 16384, 2097151, 2097152, 2 ** 31, 2 ** 53 - 1];
    const writer: BytesWriter = new BytesWriter();
    for (const value of values) {
      writer.varUint(value);
    }
    const reader: BytesReader = new BytesReader(writer.toUint8Array());
    for (const value of values) {
      expect(reader.varUint()).toBe(value);
    }
  });

  it('rejects negative and unsafe varUint input', () => {
    expect(() => new BytesWriter().varUint(-1)).toThrow(ProtocolError);
    expect(() => new BytesWriter().varUint(2 ** 53)).toThrow(ProtocolError);
  });

  it('round-trips UTF-8 text including CJK and astral code points', () => {
    const samples: string[] = ['', 'hello', '中文消息测试', '👨‍👩‍👧‍👦 emoji', 'a\u0000b'];
    const writer: BytesWriter = new BytesWriter();
    for (const sample of samples) {
      writer.string(sample);
    }
    const reader: BytesReader = new BytesReader(writer.toUint8Array());
    for (const sample of samples) {
      expect(reader.string()).toBe(sample);
    }
  });

  it('round-trips raw byte blocks', () => {
    const payload: Uint8Array = Uint8Array.from([0, 1, 2, 250, 255]);
    const buffer: Uint8Array = new BytesWriter().bytesBlock(payload).toUint8Array();
    expect(Array.from(new BytesReader(buffer).bytesBlock())).toEqual(Array.from(payload));
  });

  it('throws ProtocolError on a truncated frame', () => {
    const buffer: Uint8Array = new BytesWriter().u32(7).toUint8Array();
    const reader: BytesReader = new BytesReader(buffer.slice(0, 2));
    expect(() => reader.u32()).toThrow(ProtocolError);
  });

  it('throws ProtocolError when a byte block claims more data than available', () => {
    const buffer: Uint8Array = new BytesWriter().varUint(10).raw(Uint8Array.from([1, 2])).toUint8Array();
    expect(() => new BytesReader(buffer).bytesBlock()).toThrow(/truncated frame/);
  });

  it('grows the internal buffer past the initial capacity', () => {
    const writer: BytesWriter = new BytesWriter();
    for (let i = 0; i < 5000; i++) {
      writer.u32(i);
    }
    expect(writer.size).toBe(20000);
    expect(new BytesReader(writer.toUint8Array()).u32()).toBe(0);
  });
});

describe('UTF-8 codec', () => {
  it('matches the platform encoder for multi-byte text', () => {
    const samples: string[] = ['中文', 'Grüße', '🎉🎉', 'mix 中 文 🎉'];
    for (const sample of samples) {
      expect(Array.from(encodeUtf8(sample))).toEqual(Array.from(Buffer.from(sample, 'utf8')));
      expect(decodeUtf8(encodeUtf8(sample))).toBe(sample);
    }
  });

  it('rejects lone surrogates', () => {
    expect(() => encodeUtf8('\ud800')).toThrow(ProtocolError);
    expect(() => encodeUtf8('a\udc00')).toThrow(ProtocolError);
  });

  it('rejects invalid, overlong and truncated sequences', () => {
    expect(() => decodeUtf8(Uint8Array.from([0xff]))).toThrow(ProtocolError);
    expect(() => decodeUtf8(Uint8Array.from([0xc0, 0xaf]))).toThrow(ProtocolError);
    expect(() => decodeUtf8(Uint8Array.from([0xe4, 0xb8]))).toThrow(ProtocolError);
    expect(() => decodeUtf8(Uint8Array.from([0xed, 0xa0, 0x80]))).toThrow(ProtocolError);
    expect(() => decodeUtf8(Uint8Array.from([0xf4, 0x90, 0x80, 0x80]))).toThrow(ProtocolError);
  });
});
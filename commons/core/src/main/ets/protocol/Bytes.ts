/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { MsgId } from './Types';

/** Raised for any malformed or truncated frame. Never caught silently. */
export class ProtocolError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ProtocolError';
  }
}

const MAX_STRING_BYTES: number = 1 << 20;

/** Little-endian, length-prefixed encoder for the HGTP/1 wire format. */
export class BytesWriter {
  private buffer: Uint8Array = new Uint8Array(256);
  private length: number = 0;

  get size(): number {
    return this.length;
  }

  u8(value: number): BytesWriter {
    this.ensure(1);
    this.buffer[this.length++] = value & 0xff;
    return this;
  }

  u32(value: number): BytesWriter {
    this.ensure(4);
    const v: number = value >>> 0;
    for (let i = 0; i < 4; i++) {
      this.buffer[this.length++] = (v >>> (8 * i)) & 0xff;
    }
    return this;
  }

  i32(value: number): BytesWriter {
    return this.u32(value | 0);
  }

  /** Writes an unsigned 64-bit integer split into halves. */
  u64(hi: number, lo: number): BytesWriter {
    this.u32(lo);
    this.u32(hi);
    return this;
  }

  msgId(id: MsgId): BytesWriter {
    return this.u64(id.hi, id.lo);
  }

  /** LEB128 variable length integer, safe up to 2^53 - 1. */
  varUint(value: number): BytesWriter {
    if (!Number.isSafeInteger(value) || value < 0) {
      throw new ProtocolError(`varUint out of range: ${value}`);
    }
    let rest: number = value;
    do {
      let byte: number = rest % 0x80;
      rest = Math.floor(rest / 0x80);
      if (rest > 0) {
        byte = byte | 0x80;
      }
      this.u8(byte);
    } while (rest > 0);
    return this;
  }

  raw(bytes: Uint8Array): BytesWriter {
    this.ensure(bytes.length);
    this.buffer.set(bytes, this.length);
    this.length += bytes.length;
    return this;
  }

  /** Length-prefixed raw byte block. */
  bytesBlock(bytes: Uint8Array): BytesWriter {
    this.varUint(bytes.length);
    return this.raw(bytes);
  }

  /** Length-prefixed UTF-8 text. */
  string(text: string): BytesWriter {
    const encoded: Uint8Array = encodeUtf8(text);
    if (encoded.length > MAX_STRING_BYTES) {
      throw new ProtocolError(`string too long: ${encoded.length} bytes`);
    }
    return this.bytesBlock(encoded);
  }

  toUint8Array(): Uint8Array {
    return this.buffer.slice(0, this.length);
  }

  private ensure(extra: number): void {
    if (this.length + extra <= this.buffer.length) {
      return;
    }
    let capacity: number = this.buffer.length * 2;
    while (capacity < this.length + extra) {
      capacity = capacity * 2;
    }
    const grown: Uint8Array = new Uint8Array(capacity);
    grown.set(this.buffer.subarray(0, this.length), 0);
    this.buffer = grown;
  }
}

/** Strict reader: every overrun is a {@link ProtocolError}, never `undefined`. */
export class BytesReader {
  private readonly source: Uint8Array;
  private offset: number = 0;

  constructor(source: Uint8Array) {
    this.source = source;
  }

  get remaining(): number {
    return this.source.length - this.offset;
  }

  u8(): number {
    this.require(1);
    return this.source[this.offset++];
  }

  u32(): number {
    this.require(4);
    const base: number = this.offset;
    this.offset += 4;
    return (
      this.source[base] |
      (this.source[base + 1] << 8) |
      (this.source[base + 2] << 16) |
      (this.source[base + 3] << 24)
    ) >>> 0;
  }

  i32(): number {
    return this.u32() | 0;
  }

  u64(): MsgId {
    const lo: number = this.u32();
    const hi: number = this.u32();
    return { hi: hi, lo: lo };
  }

  varUint(): number {
    let result: number = 0;
    let factor: number = 1;
    for (let i = 0; i < 8; i++) {
      const byte: number = this.u8();
      result += (byte & 0x7f) * factor;
      if ((byte & 0x80) === 0) {
        if (!Number.isSafeInteger(result)) {
          throw new ProtocolError('varUint overflow');
        }
        return result;
      }
      factor = factor * 0x80;
    }
    throw new ProtocolError('varUint too long');
  }

  bytesBlock(): Uint8Array {
    const size: number = this.varUint();
    this.require(size);
    const slice: Uint8Array = this.source.slice(this.offset, this.offset + size);
    this.offset += size;
    return slice;
  }

  string(): string {
    return decodeUtf8(this.bytesBlock());
  }

  private require(extra: number): void {
    if (this.offset + extra > this.source.length) {
      throw new ProtocolError(
        `truncated frame: need ${extra} byte(s) at offset ${this.offset}, have ${this.source.length}`
      );
    }
  }
}

/** UTF-8 encoder implemented in-tree so the codec runs identically on ArkTS and Node.js. */
export function encodeUtf8(text: string): Uint8Array {
  const out: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let code: number = text.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff) {
      if (i + 1 >= text.length) {
        throw new ProtocolError('lone high surrogate in string');
      }
      const low: number = text.charCodeAt(i + 1);
      if (low < 0xdc00 || low > 0xdfff) {
        throw new ProtocolError('lone high surrogate in string');
      }
      code = 0x10000 + ((code - 0xd800) << 10) + (low - 0xdc00);
      i++;
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      throw new ProtocolError('lone low surrogate in string');
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code < 0x10000) {
      out.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    } else {
      out.push(
        0xf0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3f),
        0x80 | ((code >> 6) & 0x3f),
        0x80 | (code & 0x3f)
      );
    }
  }
  return Uint8Array.from(out);
}

/** Strict UTF-8 decoder: rejects overlong forms and out-of-range code points. */
export function decodeUtf8(bytes: Uint8Array): string {
  const parts: string[] = [];
  let i: number = 0;
  while (i < bytes.length) {
    const first: number = bytes[i];
    let code: number = 0;
    let extra: number = 0;
    if (first < 0x80) {
      code = first;
      extra = 0;
    } else if (first >= 0xc2 && first <= 0xdf) {
      code = first & 0x1f;
      extra = 1;
    } else if (first >= 0xe0 && first <= 0xef) {
      code = first & 0x0f;
      extra = 2;
    } else if (first >= 0xf0 && first <= 0xf4) {
      code = first & 0x07;
      extra = 3;
    } else {
      throw new ProtocolError(`invalid UTF-8 lead byte 0x${first.toString(16)}`);
    }
    if (extra > 0 && i + extra >= bytes.length) {
      throw new ProtocolError('truncated UTF-8 sequence');
    }
    for (let k = 1; k <= extra; k++) {
      const next: number = bytes[i + k];
      if ((next & 0xc0) !== 0x80) {
        throw new ProtocolError('invalid UTF-8 continuation byte');
      }
      code = (code << 6) | (next & 0x3f);
    }
    i += extra + 1;
    if (code > 0x10ffff) {
      throw new ProtocolError('code point out of range');
    }
    if (code < 0x80 && extra > 0) {
      throw new ProtocolError('overlong UTF-8 encoding');
    }
    if (code < 0x800 && extra > 1) {
      throw new ProtocolError('overlong UTF-8 encoding');
    }
    if (code < 0x10000 && extra > 2) {
      throw new ProtocolError('overlong UTF-8 encoding');
    }
    if (code >= 0xd800 && code <= 0xdfff) {
      throw new ProtocolError('surrogate code point encoded in UTF-8');
    }
    if (code < 0x10000) {
      parts.push(String.fromCharCode(code));
    } else {
      const adjusted: number = code - 0x10000;
      parts.push(
        String.fromCharCode(0xd800 + (adjusted >> 10)),
        String.fromCharCode(0xdc00 + (adjusted & 0x3ff))
      );
    }
  }
  return parts.join('');
}
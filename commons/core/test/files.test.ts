/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import {
  FileChunkSink,
  FileChunkSource,
  FileDownloader,
  FileTransferError,
  FileTransport,
  FileUploader,
  hashSource,
  sha256Hex
} from '../src/main/ets/protocol/index';

/** In-memory bytes, exposed as a source and as a sink. */
class MemoryFile implements FileChunkSource, FileChunkSink {
  readonly size: number;
  readonly bytes: Uint8Array;
  readonly writes: Array<{ offset: number; length: number }> = [];

  constructor(bytes: Uint8Array) {
    this.bytes = bytes;
    this.size = bytes.length;
  }

  async read(offset: number, length: number): Promise<Uint8Array> {
    return this.bytes.slice(offset, Math.min(offset + length, this.size));
  }

  async write(offset: number, chunk: Uint8Array): Promise<void> {
    this.bytes.set(chunk, offset);
    this.writes.push({ offset, length: chunk.length });
  }
}

interface FakeOptions {
  /** Offsets the fake server refuses to advance to before succeeding. */
  stallAt?: number[];
  /** Ranges the fake server answers with a short body once. */
  shortReadAt?: number[];
  /** Range requests the fake server fails once with a transport error. */
  failAt?: number[];
  digest?: string;
}

class FakeTransport implements FileTransport {
  readonly chunks: Array<{ offset: number; length: number }> = [];
  allocated: Array<{ size: number; sha256Hex: string; mime: string }> = [];
  store: Uint8Array = new Uint8Array(0);
  private stalls: number[];
  private shorts: number[];
  private failures: number[];
  private digest: string;

  constructor(store: Uint8Array, options?: FakeOptions) {
    this.store = store.slice();
    this.stalls = options?.stallAt === undefined ? [] : options.stallAt.slice();
    this.shorts = options?.shortReadAt === undefined ? [] : options.shortReadAt.slice();
    this.failures = options?.failAt === undefined ? [] : options.failAt.slice();
    this.digest = options?.digest === undefined ? '' : options.digest;
  }

  async allocate(size: number, sha256HexValue: string, mime: string): Promise<number> {
    this.allocated.push({ size, sha256Hex: sha256HexValue, mime });
    return 7;
  }

  async uploadChunk(fileId: number, offset: number, bytes: Uint8Array): Promise<number> {
    expect(fileId).toBe(7);
    this.chunks.push({ offset, length: bytes.length });
    if (this.stalls.includes(offset)) {
      this.stalls.splice(this.stalls.indexOf(offset), 1);
      return offset;
    }
    if (this.store.length < offset + bytes.length) {
      const grown: Uint8Array = new Uint8Array(offset + bytes.length);
      grown.set(this.store, 0);
      this.store = grown;
    }
    this.store.set(bytes, offset);
    return offset + bytes.length;
  }

  async downloadRange(fileId: number, offset: number, length: number): Promise<Uint8Array> {
    expect(fileId).toBe(7);
    if (this.failures.includes(offset)) {
      this.failures = this.failures.filter((value) => value !== offset);
      throw new Error('socket reset');
    }
    if (this.shorts.includes(offset)) {
      this.shorts = this.shorts.filter((value) => value !== offset);
      return this.store.slice(offset, offset + Math.max(1, Math.floor(length / 2)));
    }
    return this.store.slice(offset, Math.min(offset + length, this.store.length));
  }

  get declaredDigest(): string {
    return this.digest;
  }
}

function payload(length: number): Uint8Array {
  const bytes: Uint8Array = new Uint8Array(length);
  for (let i = 0; i < length; i++) {
    bytes[i] = (i * 13 + 5) & 0xff;
  }
  return bytes;
}

describe('hashSource', () => {
  it('hashes without holding the file in memory', async () => {
    const bytes: Uint8Array = payload(1000);
    expect(await hashSource(new MemoryFile(bytes), 64)).toBe(sha256Hex(bytes));
  });

  it('rejects a source that ends early', async () => {
    const lying: FileChunkSource = {
      size: 10,
      read: async () => new Uint8Array(0)
    };
    await expect(hashSource(lying, 8)).rejects.toThrow(/ended early/);
  });
});

describe('FileUploader', () => {
  it('uploads in chunks and reports monotonic progress', async () => {
    const bytes: Uint8Array = payload(10);
    const transport: FakeTransport = new FakeTransport(new Uint8Array(10));
    const progress: number[] = [];
    const result = await new FileUploader(transport, { chunkBytes: 4 }).upload(
      new MemoryFile(bytes),
      'application/octet-stream',
      (value) => progress.push(value.transferred)
    );

    expect(result.fileId).toBe(7);
    expect(result.size).toBe(10);
    expect(result.sha256Hex).toBe(sha256Hex(bytes));
    expect(transport.chunks.map((chunk) => chunk.offset)).toEqual([0, 4, 8]);
    expect(progress).toEqual([4, 8, 10]);
    expect(Array.from(transport.store)).toEqual(Array.from(bytes));
    expect(transport.allocated[0].mime).toBe('application/octet-stream');
  });

  it('retries a chunk the server did not store, then continues', async () => {
    const bytes: Uint8Array = payload(8);
    const transport: FakeTransport = new FakeTransport(new Uint8Array(8), { stallAt: [4] });
    const result = await new FileUploader(transport, { chunkBytes: 4 }).upload(
      new MemoryFile(bytes),
      'image/jpeg'
    );
    expect(result.size).toBe(8);
    expect(Array.from(transport.store)).toEqual(Array.from(bytes));
    expect(transport.chunks.map((chunk) => chunk.offset)).toEqual([0, 4, 4]);
  });

  it('gives up after the attempt cap instead of reporting success', async () => {
    const transport: FakeTransport = new FakeTransport(new Uint8Array(8), { stallAt: [0, 0, 0] });
    const uploader: FileUploader = new FileUploader(transport, { chunkBytes: 4, maxAttempts: 2 });
    await expect(uploader.upload(new MemoryFile(payload(8)), 'image/jpeg')).rejects.toThrow(
      FileTransferError
    );
  });

  it('rejects empty files and impossible offsets', async () => {
    const empty: FileUploader = new FileUploader(new FakeTransport(new Uint8Array(0)));
    await expect(empty.upload(new MemoryFile(new Uint8Array(0)), 'x')).rejects.toThrow(/empty/);

    const dishonest: FileTransport = {
      allocate: async () => 7,
      uploadChunk: async () => 999,
      downloadRange: async () => new Uint8Array(0)
    };
    await expect(
      new FileUploader(dishonest).upload(new MemoryFile(payload(4)), 'x')
    ).rejects.toThrow(/impossible offset/);
  });

  it('rejects a server that hands back an unusable file id', async () => {
    const transport: FileTransport = {
      allocate: async () => 0,
      uploadChunk: async () => 0,
      downloadRange: async () => new Uint8Array(0)
    };
    await expect(
      new FileUploader(transport).upload(new MemoryFile(payload(4)), 'x')
    ).rejects.toThrow(/invalid file id/);
  });
});

describe('FileDownloader', () => {
  it('downloads in windows and verifies the digest', async () => {
    const bytes: Uint8Array = payload(10);
    const transport: FakeTransport = new FakeTransport(bytes);
    const sink: MemoryFile = new MemoryFile(new Uint8Array(10));
    const progress: number[] = [];

    await new FileDownloader(transport, { chunkBytes: 4 }).download(
      7,
      10,
      sink,
      sha256Hex(bytes),
      (value) => progress.push(value.transferred)
    );

    expect(Array.from(sink.bytes)).toEqual(Array.from(bytes));
    expect(progress).toEqual([4, 8, 10]);
  });

  it('rejects a payload whose digest does not match', async () => {
    const bytes: Uint8Array = payload(10);
    const transport: FakeTransport = new FakeTransport(bytes);
    const sink: MemoryFile = new MemoryFile(new Uint8Array(10));
    await expect(
      new FileDownloader(transport, { chunkBytes: 4 }).download(7, 10, sink, 'deadbeef')
    ).rejects.toThrow(/digest mismatch/);
  });

  it('retries a transport failure and a short read', async () => {
    const bytes: Uint8Array = payload(9);
    const transport: FakeTransport = new FakeTransport(bytes, { failAt: [0], shortReadAt: [4] });
    const sink: MemoryFile = new MemoryFile(new Uint8Array(9));
    await new FileDownloader(transport, { chunkBytes: 4 }).download(7, 9, sink);
    expect(Array.from(sink.bytes)).toEqual(Array.from(bytes));
  });

  it('refuses an empty file and a permanently empty range', async () => {
    const downloader: FileDownloader = new FileDownloader(new FakeTransport(new Uint8Array(0)));
    await expect(downloader.download(7, 0, new MemoryFile(new Uint8Array(0)))).rejects.toThrow(
      /empty/
    );

    const dead: FileTransport = {
      allocate: async () => 7,
      uploadChunk: async () => 0,
      downloadRange: async () => new Uint8Array(0)
    };
    await expect(
      new FileDownloader(dead, { maxAttempts: 2 }).download(7, 4, new MemoryFile(new Uint8Array(4)))
    ).rejects.toThrow(/empty range/);
  });
});
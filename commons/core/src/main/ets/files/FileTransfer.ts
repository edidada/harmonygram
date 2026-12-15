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

import { Sha256 } from '../crypto/Sha256';

/**
 * File service client: chunked, resumable upload and download.
 *
 * The contract is deliberately about *offsets*, not about "sending a chunk".
 * Every upload response returns how many bytes the server has durably stored;
 * the client continues from there. That single rule is what makes the transfer
 * resumable after a killed process, a dropped socket or a switching network:
 * the client never assumes its own view of progress is the truth.
 *
 * Transport is injected so this file stays framework-free and testable on a
 * plain Node runner, while the device build plugs in an HTTP implementation.
 */

export interface FileChunkSource {
  readonly size: number;
  /** Reads up to `length` bytes at `offset`; may return fewer at EOF. */
  read(offset: number, length: number): Promise<Uint8Array>;
}

export interface FileChunkSink {
  write(offset: number, bytes: Uint8Array): Promise<void>;
}

export interface FileTransport {
  /** Reserves a file id for a known size and digest. Idempotent per digest. */
  allocate(size: number, sha256Hex: string, mime: string): Promise<number>;
  /** Stores one chunk; resolves with the new durable offset. */
  uploadChunk(fileId: number, offset: number, bytes: Uint8Array): Promise<number>;
  /** Reads `length` bytes at `offset`; short reads only at EOF. */
  downloadRange(fileId: number, offset: number, length: number): Promise<Uint8Array>;
}

export interface TransferProgress {
  readonly transferred: number;
  readonly total: number;
}

export interface UploadResult {
  readonly fileId: number;
  readonly size: number;
  readonly sha256Hex: string;
}

export class FileTransferError extends Error {
  readonly retryable: boolean;

  constructor(message: string, retryable: boolean) {
    super(message);
    this.name = 'FileTransferError';
    this.retryable = retryable;
  }
}

/** 256 KiB balances per-request overhead against resume granularity. */
export const DEFAULT_CHUNK_BYTES: number = 256 * 1024;
export const DEFAULT_MAX_ATTEMPTS: number = 4;

export interface TransferOptions {
  readonly chunkBytes?: number;
  readonly maxAttempts?: number;
  /** Injected so tests do not sleep; production passes a real backoff. */
  readonly sleep?: (milliseconds: number) => Promise<void>;
}

function noSleep(milliseconds: number): Promise<void> {
  return Promise.resolve();
}

function backoffMs(attempt: number): number {
  const base: number = 250;
  let delay: number = base;
  for (let i = 1; i < attempt; i++) {
    delay *= 2;
  }
  return delay > 8000 ? 8000 : delay;
}

function chunkSizeOf(options: TransferOptions | undefined): number {
  const requested: number = options === undefined || options.chunkBytes === undefined
    ? DEFAULT_CHUNK_BYTES
    : options.chunkBytes;
  if (requested <= 0) {
    throw new FileTransferError('chunk size must be positive', false);
  }
  return requested;
}

function attemptsOf(options: TransferOptions | undefined): number {
  const requested: number = options === undefined || options.maxAttempts === undefined
    ? DEFAULT_MAX_ATTEMPTS
    : options.maxAttempts;
  if (requested <= 0) {
    throw new FileTransferError('max attempts must be positive', false);
  }
  return requested;
}

/** Hashes a source without holding it in memory. */
export async function hashSource(source: FileChunkSource, chunkBytes: number): Promise<string> {
  const hasher: Sha256 = new Sha256();
  let offset: number = 0;
  while (offset < source.size) {
    const length: number = Math.min(chunkBytes, source.size - offset);
    const chunk: Uint8Array = await source.read(offset, length);
    if (chunk.length === 0) {
      throw new FileTransferError(`source ended early at ${offset}/${source.size}`, false);
    }
    if (chunk.length > length) {
      throw new FileTransferError('source returned more bytes than requested', false);
    }
    hasher.update(chunk);
    offset += chunk.length;
  }
  if (offset !== source.size) {
    throw new FileTransferError(`source size mismatch: ${offset}/${source.size}`, false);
  }
  return hasher.hexDigest();
}

/**
 * Uploads a source, resuming from whatever the server has already stored.
 *
 * Failure policy: a chunk that makes no progress (server answers with an offset
 * that did not advance) is retried up to `maxAttempts`; a transport exception
 * is retried the same way. Past the cap the error propagates — silently
 * "finishing" a partial upload is how corrupt media reaches other devices.
 */
export class FileUploader {
  private readonly transport: FileTransport;
  private readonly options: TransferOptions;

  constructor(transport: FileTransport, options?: TransferOptions) {
    this.transport = transport;
    this.options = options === undefined ? {} : options;
  }

  async upload(
    source: FileChunkSource,
    mime: string,
    onProgress?: (progress: TransferProgress) => void
  ): Promise<UploadResult> {
    if (source.size <= 0) {
      throw new FileTransferError('refusing to upload an empty file', false);
    }
    const chunkBytes: number = chunkSizeOf(this.options);
    const maxAttempts: number = attemptsOf(this.options);
    const sleep: (milliseconds: number) => Promise<void> =
      this.options.sleep === undefined ? noSleep : this.options.sleep;

    const digest: string = await hashSource(source, chunkBytes);
    const fileId: number = await this.transport.allocate(source.size, digest, mime);
    if (!Number.isSafeInteger(fileId) || fileId <= 0) {
      throw new FileTransferError(`server returned an invalid file id ${fileId}`, false);
    }

    let offset: number = 0;
    let attempt: number = 1;
    while (offset < source.size) {
      const length: number = Math.min(chunkBytes, source.size - offset);
      const chunk: Uint8Array = await source.read(offset, length);
      if (chunk.length === 0) {
        throw new FileTransferError(`source ended early at ${offset}/${source.size}`, false);
      }
      try {
        const committed: number = await this.transport.uploadChunk(fileId, offset, chunk);
        if (committed < offset || committed > offset + chunk.length) {
          throw new FileTransferError(
            `server acknowledged an impossible offset ${committed} for ${offset}+${chunk.length}`,
            false
          );
        }
        if (committed === offset) {
          throw new FileTransferError('server stored nothing', true);
        }
        offset = committed;
        attempt = 1;
        if (onProgress !== undefined) {
          onProgress({ transferred: offset, total: source.size });
        }
      } catch (error) {
        const retryable: boolean = !(error instanceof FileTransferError) || error.retryable;
        if (!retryable || attempt >= maxAttempts) {
          throw error instanceof FileTransferError
            ? error
            : new FileTransferError(`upload failed: ${String(error)}`, retryable);
        }
        attempt += 1;
        await sleep(backoffMs(attempt));
      }
    }

    return { fileId, size: source.size, sha256Hex: digest };
  }
}

/**
 * Downloads a file into a sink, window by window.
 *
 * `expectedSha256Hex` is optional but strongly recommended: offset arithmetic
 * can be self-consistent while the bytes on the server belong to another
 * revision of the file, and only a digest catches that.
 */
export class FileDownloader {
  private readonly transport: FileTransport;
  private readonly options: TransferOptions;

  constructor(transport: FileTransport, options?: TransferOptions) {
    this.transport = transport;
    this.options = options === undefined ? {} : options;
  }

  async download(
    fileId: number,
    size: number,
    sink: FileChunkSink,
    expectedSha256Hex?: string,
    onProgress?: (progress: TransferProgress) => void
  ): Promise<void> {
    if (size <= 0) {
      throw new FileTransferError('refusing to download an empty file', false);
    }
    const chunkBytes: number = chunkSizeOf(this.options);
    const maxAttempts: number = attemptsOf(this.options);
    const sleep: (milliseconds: number) => Promise<void> =
      this.options.sleep === undefined ? noSleep : this.options.sleep;
    const hasher: Sha256 = new Sha256();

    let offset: number = 0;
    let attempt: number = 1;
    while (offset < size) {
      const length: number = Math.min(chunkBytes, size - offset);
      try {
        const chunk: Uint8Array = await this.transport.downloadRange(fileId, offset, length);
        if (chunk.length === 0) {
          throw new FileTransferError('server returned an empty range', true);
        }
        if (chunk.length > length) {
          throw new FileTransferError('server returned more bytes than requested', false);
        }
        await sink.write(offset, chunk);
        hasher.update(chunk);
        offset += chunk.length;
        attempt = 1;
        if (onProgress !== undefined) {
          onProgress({ transferred: offset, total: size });
        }
      } catch (error) {
        const retryable: boolean = !(error instanceof FileTransferError) || error.retryable;
        if (!retryable || attempt >= maxAttempts) {
          throw error instanceof FileTransferError
            ? error
            : new FileTransferError(`download failed: ${String(error)}`, retryable);
        }
        attempt += 1;
        await sleep(backoffMs(attempt));
      }
    }

    if (offset !== size) {
      throw new FileTransferError(`download ended at ${offset}/${size}`, true);
    }
    if (expectedSha256Hex !== undefined) {
      const actual: string = hasher.hexDigest();
      if (actual !== expectedSha256Hex.toLowerCase()) {
        throw new FileTransferError(
          `digest mismatch: expected ${expectedSha256Hex}, received ${actual}`,
          false
        );
      }
    }
  }
}
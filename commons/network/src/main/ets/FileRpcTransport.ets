/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { http } from '@kit.NetworkKit';
import { FileTransferError, FileTransport } from '@harmonygram/core';

/**
 * HTTP binding for the file service.
 *
 * Wire contract (offsets, not "chunks"):
 *   POST  /files            size/sha256/mime headers  -> decimal file id
 *   PUT   /files/{id}?offset=N                        -> decimal durable offset
 *   GET   /files/{id}?offset=N&length=M                -> bytes, short only at EOF
 *
 * The server is the authority on progress in both directions, which is what
 * makes `FileUploader` / `FileDownloader` resumable across process death.
 */
export class FileRpcTransport implements FileTransport {
  private readonly endpoint: string;
  private readonly timeoutMs: number;

  constructor(endpoint: string, timeoutMs: number = 60000) {
    this.endpoint = endpoint;
    this.timeoutMs = timeoutMs;
  }

  async allocate(size: number, sha256Hex: string, mime: string): Promise<number> {
    const request: http.HttpRequest = http.createHttp();
    try {
      const response: http.HttpResponse = await request.request(`${this.endpoint}/files`, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'X-File-Size': `${size}`,
          'X-File-Sha256': sha256Hex,
          'X-File-Mime': mime
        },
        connectTimeout: this.timeoutMs,
        readTimeout: this.timeoutMs,
        expectDataType: http.HttpDataType.STRING
      });
      this.ensureOk(response, 'allocate');
      const fileId: number = Number.parseInt(`${response.result}`.trim(), 10);
      if (!Number.isSafeInteger(fileId) || fileId <= 0) {
        throw new FileTransferError(`server returned an invalid file id ${response.result}`, false);
      }
      return fileId;
    } finally {
      request.destroy();
    }
  }

  async uploadChunk(fileId: number, offset: number, bytes: Uint8Array): Promise<number> {
    const request: http.HttpRequest = http.createHttp();
    try {
      const response: http.HttpResponse = await request.request(
        `${this.endpoint}/files/${fileId}?offset=${offset}`,
        {
          method: http.RequestMethod.PUT,
          header: { 'Content-Type': 'application/octet-stream' },
          extraData: bytes.buffer as ArrayBuffer,
          connectTimeout: this.timeoutMs,
          readTimeout: this.timeoutMs,
          expectDataType: http.HttpDataType.STRING
        }
      );
      this.ensureOk(response, 'uploadChunk');
      const committed: number = Number.parseInt(`${response.result}`.trim(), 10);
      if (!Number.isSafeInteger(committed) || committed < 0) {
        throw new FileTransferError(`server returned an invalid offset ${response.result}`, false);
      }
      return committed;
    } finally {
      request.destroy();
    }
  }

  async downloadRange(fileId: number, offset: number, length: number): Promise<Uint8Array> {
    const request: http.HttpRequest = http.createHttp();
    try {
      const response: http.HttpResponse = await request.request(
        `${this.endpoint}/files/${fileId}?offset=${offset}&length=${length}`,
        {
          method: http.RequestMethod.GET,
          header: { 'Accept': 'application/octet-stream' },
          connectTimeout: this.timeoutMs,
          readTimeout: this.timeoutMs,
          expectDataType: http.HttpDataType.ARRAY_BUFFER
        }
      );
      this.ensureOk(response, 'downloadRange');
      return new Uint8Array(response.result as ArrayBuffer);
    } finally {
      request.destroy();
    }
  }

  /**
   * Maps HTTP outcomes onto the retry policy the transfer layer expects:
   * a 5xx or a reset is worth another attempt, a 4xx is not.
   */
  private ensureOk(response: http.HttpResponse, stage: string): void {
    if (response.responseCode >= 200 && response.responseCode < 300) {
      return;
    }
    const retryable: boolean = response.responseCode >= 500 || response.responseCode === 408 || response.responseCode === 429;
    throw new FileTransferError(`${stage} failed with HTTP ${response.responseCode}`, retryable);
  }
}

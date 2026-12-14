/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '@harmonygram/core';
import { FrameTransport, TransportError, isRetryableStatus } from './Transport';

const TAG: string = 'HttpTransport';

/**
 * Binary HTTP carrier used for unary RPCs (`auth.*`, `messages.sendMessage`),
 * i.e. everything that does not need a long-lived socket.
 */
export class HttpTransport implements FrameTransport {
  private readonly endpoint: string;
  private readonly timeoutMs: number;

  constructor(endpoint: string, timeoutMs: number = 15000) {
    this.endpoint = endpoint;
    this.timeoutMs = timeoutMs;
  }

  async send(payload: Uint8Array): Promise<Uint8Array> {
    const request: http.HttpRequest = http.createHttp();
    try {
      const response: http.HttpResponse = await request.request(`${this.endpoint}/rpc`, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/octet-stream',
          'Accept': 'application/octet-stream'
        },
        extraData: payload.buffer as ArrayBuffer,
        connectTimeout: this.timeoutMs,
        readTimeout: this.timeoutMs,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      });
      if (response.responseCode !== 200) {
        throw new TransportError(
          `rpc failed with HTTP ${response.responseCode}`,
          isRetryableStatus(response.responseCode),
          response.responseCode
        );
      }
      return new Uint8Array(response.result as ArrayBuffer);
    } catch (error) {
      if (error instanceof TransportError) {
        throw error;
      }
      const failure: BusinessError = error as BusinessError;
      Logger.warn(TAG, `network failure: ${failure.code} ${failure.message}`);
      // Transport-level failures (DNS, reset, timeout) are worth another attempt.
      throw new TransportError(`network failure: ${failure.message}`, true);
    } finally {
      request.destroy();
    }
  }

  close(): void {
    // Stateless carrier: every call owns and destroys its own request handle.
  }
}
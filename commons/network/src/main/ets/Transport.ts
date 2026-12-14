/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/**
 * Carrier-agnostic transport contract. Implementations live next to this file
 * (`HttpTransport`, `WsTransport`); nothing above this layer knows which one is
 * in use, which keeps the sync worker testable with a fake carrier.
 */
export interface FrameTransport {
  /** Sends one framed payload and resolves with the server frame. */
  send(payload: Uint8Array): Promise<Uint8Array>;
  /** Releases the underlying socket or request handle. Idempotent. */
  close(): void;
}

export class TransportError extends Error {
  readonly retryable: boolean;
  readonly statusCode: number;

  constructor(message: string, retryable: boolean, statusCode: number = 0) {
    super(message);
    this.name = 'TransportError';
    this.retryable = retryable;
    this.statusCode = statusCode;
  }
}

/** HTTP status codes worth retrying: rate limits and 5xx only. */
export function isRetryableStatus(statusCode: number): boolean {
  return statusCode === 408 || statusCode === 425 || statusCode === 429 || statusCode >= 500;
}
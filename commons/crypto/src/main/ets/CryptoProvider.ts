/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/**
 * Record-encryption contract.
 *
 * The interface is platform-free so the sync worker and the database layer can
 * be exercised with a fake provider; the HUKS-backed implementation lives in
 * {@link OhosCryptoProvider}.
 */
export interface CryptoProvider {
  /** Creates the per-install device key if it does not exist yet. Idempotent. */
  ensureKey(alias: string): Promise<void>;

  /** AES-256-GCM encryption; the returned blob is `nonce || ciphertext || tag`. */
  encrypt(alias: string, plaintext: Uint8Array, aad: Uint8Array): Promise<Uint8Array>;

  /** Reverses {@link encrypt}. Throws on authentication failure. */
  decrypt(alias: string, blob: Uint8Array, aad: Uint8Array): Promise<Uint8Array>;

  /** Destroys a key; used on sign-out and by the "panic wipe" flow. */
  deleteKey(alias: string): Promise<void>;
}

export class CryptoError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'CryptoError';
  }
}

/** Default alias for the local record key. */
export const RECORD_KEY_ALIAS: string = 'harmonygram.record.v1';

export const NONCE_BYTES: number = 12;
export const TAG_BYTES: number = 16;
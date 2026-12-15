/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 *
 * Public surface of @harmonygram/crypto.
 */

export {
  CryptoError,
  CryptoProvider,
  NONCE_BYTES,
  RECORD_KEY_ALIAS,
  TAG_BYTES
} from './src/main/ets/CryptoProvider';
export { OhosCryptoProvider } from './src/main/ets/OhosCryptoProvider';
export {
  OhosRatchetPrimitives,
  generateX25519KeyPair,
  randomBytes,
  x25519SharedSecret
} from './src/main/ets/RatchetPrimitives';
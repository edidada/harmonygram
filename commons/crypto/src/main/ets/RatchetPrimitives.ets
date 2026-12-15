/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ProtocolError, RatchetPrimitives } from '@harmonygram/core';
import { CryptoError } from './CryptoProvider';

const GCM_TAG_BYTES: number = 16;
const SYMMETRIC_KEY_BYTES: number = 32;
const HMAC_ALG: string = 'SHA256';
const KDF_ALG: string = 'HKDF|SHA256|EXTRACT_AND_EXPAND';
const CIPHER_ALG: string = 'AES256|GCM|NoPadding';
const AGREEMENT_ALG: string = 'X25519';

function dataOf(bytes: Uint8Array): cryptoFramework.DataBlob {
  const copy: Uint8Array = new Uint8Array(bytes.length);
  copy.set(bytes, 0);
  return { data: copy };
}

function hmacKey(key: Uint8Array): cryptoFramework.SymKey {
  const generator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('HMAC');
  return generator.convertKeySync(dataOf(key));
}

function aesKey(key: Uint8Array): cryptoFramework.SymKey {
  const generator: cryptoFramework.SymKeyGenerator =
    cryptoFramework.createSymKeyGenerator(`AES${SYMMETRIC_KEY_BYTES * 8}`);
  return generator.convertKeySync(dataOf(key));
}

/**
 * Ratchet primitives on top of CryptoArchitectureKit.
 *
 * All calls are the `*Sync` variants: the chain ratchet in `@harmonygram/core`
 * is a synchronous pure function, and making the primitives async would force
 * a promise into every keystroke handler for no benefit — these operations are
 * microseconds on real keys.
 *
 * The algorithm strings are the only platform-specific part; the algebra they
 * implement is pinned byte-for-byte by `spec/hgtp1-vectors.json`, which the
 * Swift client also reproduces. If a platform ever changed one of these
 * mappings, the vectors would fail rather than the two clients silently
 * disagreeing.
 */
export class OhosRatchetPrimitives implements RatchetPrimitives {
  hmacSha256(key: Uint8Array, data: Uint8Array): Uint8Array {
    try {
      const mac: cryptoFramework.Mac = cryptoFramework.createMac(HMAC_ALG);
      mac.initSync(hmacKey(key));
      mac.updateSync(dataOf(data));
      return mac.doFinalSync().data;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      throw new CryptoError(`hmac failed: ${failure.message}`);
    }
  }

  hkdfSha256(ikm: Uint8Array, salt: Uint8Array, info: Uint8Array, length: number): Uint8Array {
    try {
      const kdf: cryptoFramework.Kdf = cryptoFramework.createKdf(KDF_ALG);
      // Since API 12 the input key material travels inside the spec, and
      // `generateSecretSync` takes the spec alone.
      const spec: cryptoFramework.HKDFSpec = {
        algName: 'HKDF',
        key: dataOf(ikm).data,
        salt: dataOf(salt).data,
        info: dataOf(info).data,
        keySize: length * 8
      };
      return kdf.generateSecretSync(spec).data;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      throw new CryptoError(`hkdf failed: ${failure.message}`);
    }
  }

  seal(key: Uint8Array, nonce: Uint8Array, plaintext: Uint8Array, aad: Uint8Array): Uint8Array {
    try {
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher(CIPHER_ALG);
      const params: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: dataOf(nonce),
        aad: dataOf(aad),
        authTag: dataOf(new Uint8Array(GCM_TAG_BYTES))
      };
      cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, aesKey(key), params);
      // The GCM output already carries the tag at the end, which is exactly the
      // `ciphertext || tag` layout the wire format and the vectors expect.
      return cipher.doFinalSync(dataOf(plaintext)).data;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      throw new CryptoError(`seal failed: ${failure.message}`);
    }
  }

  open(key: Uint8Array, nonce: Uint8Array, ciphertext: Uint8Array, aad: Uint8Array): Uint8Array {
    if (ciphertext.length <= GCM_TAG_BYTES) {
      throw new ProtocolError('ciphertext is shorter than a GCM tag');
    }
    const body: Uint8Array = ciphertext.slice(0, ciphertext.length - GCM_TAG_BYTES);
    const tag: Uint8Array = ciphertext.slice(ciphertext.length - GCM_TAG_BYTES);
    try {
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher(CIPHER_ALG);
      const params: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: dataOf(nonce),
        aad: dataOf(aad),
        authTag: dataOf(tag)
      };
      cipher.initSync(cryptoFramework.CryptoMode.DECRYPT_MODE, aesKey(key), params);
      return cipher.doFinalSync(dataOf(body)).data;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      // A tag mismatch is the expected outcome of a replayed or forged
      // envelope, so it surfaces as a protocol error, not a crypto fault.
      throw new ProtocolError(`open failed (tampered or wrong key): ${failure.message}`);
    }
  }
}

/** `length` bytes from the system CSPRNG. */
export function randomBytes(length: number): Uint8Array {
  if (length <= 0) {
    throw new CryptoError(`refusing to generate ${length} random bytes`);
  }
  const generator: cryptoFramework.Random = cryptoFramework.createRandom();
  return generator.generateRandomSync(length).data;
}

/** Generates an ephemeral X25519 key pair for a new secret chat. */
export function generateX25519KeyPair(): cryptoFramework.KeyPair {
  const generator: cryptoFramework.AsyKeyGenerator = cryptoFramework.createAsyKeyGenerator(AGREEMENT_ALG);
  const pair: cryptoFramework.KeyPair = generator.generateKeyPairSync();
  return pair;
}

/**
 * Agrees the 32-byte secret both sides feed into `deriveSessionKeys`.
 *
 * Only the shared secret is returned; the salt that binds the two public keys
 * is the caller's business, because it must be derived from bytes both sides
 * can see in the same order.
 */
export function x25519SharedSecret(
  privateKey: cryptoFramework.PriKey,
  peerPublicKey: cryptoFramework.PubKey
): Uint8Array {
  const agreement: cryptoFramework.KeyAgreement = cryptoFramework.createKeyAgreement(AGREEMENT_ALG);
  try {
    return agreement.generateSecretSync(privateKey, peerPublicKey).data;
  } catch (error) {
    const failure: BusinessError = error as BusinessError;
    throw new CryptoError(`x25519 agreement failed: ${failure.message}`);
  }
}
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

/**
 * node:crypto implementations of the ratchet primitives.
 *
 * Test and vector-generation only: the app uses HUKS-backed cryptoFramework
 * (see `commons/crypto`). Keeping the node version here is what lets CI prove
 * that the Swift and ArkTS ratchets agree byte for byte.
 */
import {
  createCipheriv,
  createDecipheriv,
  createHmac,
  createPrivateKey,
  createPublicKey,
  diffieHellman,
  hkdfSync,
  KeyObject
} from 'node:crypto';
import { RatchetPrimitives } from '../../src/main/ets/crypto/ChainRatchet';

interface Jwk {
  kty: string;
  crv: string;
  d?: string;
  x?: string;
}

function base64Url(bytes: Uint8Array): string {
  return Buffer.from(bytes).toString('base64url');
}

export const nodePrimitives: RatchetPrimitives = {
  hmacSha256(key: Uint8Array, data: Uint8Array): Uint8Array {
    return new Uint8Array(createHmac('sha256', Buffer.from(key)).update(Buffer.from(data)).digest());
  },

  hkdfSha256(ikm: Uint8Array, salt: Uint8Array, info: Uint8Array, length: number): Uint8Array {
    const out: ArrayBuffer = hkdfSync('sha256', Buffer.from(ikm), Buffer.from(salt), Buffer.from(info), length);
    return new Uint8Array(out);
  },

  seal(key: Uint8Array, nonce: Uint8Array, plaintext: Uint8Array, aad: Uint8Array): Uint8Array {
    const cipher = createCipheriv('aes-256-gcm', Buffer.from(key), Buffer.from(nonce), { authTagLength: 16 });
    cipher.setAAD(Buffer.from(aad));
    const body: Buffer = Buffer.concat([cipher.update(Buffer.from(plaintext)), cipher.final()]);
    return new Uint8Array(Buffer.concat([body, cipher.getAuthTag()]));
  },

  open(key: Uint8Array, nonce: Uint8Array, ciphertext: Uint8Array, aad: Uint8Array): Uint8Array {
    if (ciphertext.length < 16) {
      throw new Error('ciphertext shorter than the GCM tag');
    }
    const body: Buffer = Buffer.from(ciphertext.slice(0, ciphertext.length - 16));
    const tag: Buffer = Buffer.from(ciphertext.slice(ciphertext.length - 16));
    const decipher = createDecipheriv('aes-256-gcm', Buffer.from(key), Buffer.from(nonce), { authTagLength: 16 });
    decipher.setAAD(Buffer.from(aad));
    decipher.setAuthTag(tag);
    return new Uint8Array(Buffer.concat([decipher.update(body), decipher.final()]));
  }
};

/**
 * Raw X25519 helpers used by the RFC 7748 known-answer vectors.
 *
 * node cannot import an OKP private key from a bare 32-byte secret, so the raw
 * key is wrapped in the minimal PKCS#8 / SPKI envelope first. The envelope is
 * byte-identical for every X25519 key, which is why it can be a constant here.
 */
const PKCS8_PREFIX: Buffer = Buffer.from('302e020100300506032b656e04220420', 'hex');
const SPKI_PREFIX: Buffer = Buffer.from('302a300506032b656e032100', 'hex');

function privateKeyFromRaw(secretKey: Uint8Array): KeyObject {
  return createPrivateKey({
    key: Buffer.concat([PKCS8_PREFIX, Buffer.from(secretKey)]),
    format: 'der',
    type: 'pkcs8'
  });
}

function publicKeyFromRaw(publicKey: Uint8Array): KeyObject {
  return createPublicKey({
    key: Buffer.concat([SPKI_PREFIX, Buffer.from(publicKey)]),
    format: 'der',
    type: 'spki'
  });
}

/** Raw X25519 ECDH against a peer's 32-byte public key. */
export function x25519Shared(secretKey: Uint8Array, peerPublicKey: Uint8Array): Uint8Array {
  return new Uint8Array(
    diffieHellman({
      privateKey: privateKeyFromRaw(secretKey),
      publicKey: publicKeyFromRaw(peerPublicKey)
    })
  );
}

/** Public key for an X25519 secret key, derived rather than trusted. */
export function x25519Public(secretKey: Uint8Array): Uint8Array {
  const spki: Buffer = createPublicKey(privateKeyFromRaw(secretKey)).export({
    format: 'der',
    type: 'spki'
  }) as Buffer;
  return new Uint8Array(spki.subarray(spki.length - 32));
}

/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { huks } from '@kit.UniversalKeystoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '@harmonygram/core';
import { CryptoError, CryptoProvider, NONCE_BYTES, TAG_BYTES } from './CryptoProvider';

const TAG: string = 'OhosCryptoProvider';
const IV_OFFSET: number = 0;
const CIPHER_OFFSET: number = NONCE_BYTES;

function baseParams(): huks.HuksParam[] {
  return [
    { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
    { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
    {
      tag: huks.HuksTag.HUKS_TAG_PURPOSE,
      value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT
    },
    { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
    { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM }
  ];
}

function sessionOptions(nonce: Uint8Array, aad: Uint8Array, purpose: number): huks.HuksOptions {
  // Session options restate the algorithm because `initSession` reads them from
  // the request, not from the key: exactly one purpose per session, and the
  // nonce/AAD the AEAD needs.
  const properties: huks.HuksParam[] = [
    { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
    { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
    { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: purpose },
    { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
    { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
    { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
    { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: aad }
    // No HUKS_TAG_AE_TAG_LEN: that tag only exists on newer SDKs, and GCM is
    // fixed at a 16-byte tag anyway, which is what TAG_BYTES already encodes.
  ];
  return { properties: properties };
}

function randomNonce(): Uint8Array {
  const generator: cryptoFramework.Random = cryptoFramework.createRandom();
  return generator.generateRandomSync(NONCE_BYTES).data;
}

/** `outData` is optional in the HUKS result type; an absent chunk means empty. */
function outOf(result: huks.HuksReturnResult): Uint8Array {
  const data: Uint8Array | undefined = result.outData;
  return data === undefined ? new Uint8Array(0) : data;
}

/**
 * AES-256-GCM record encryption backed by the system keystore.
 *
 * The key never leaves HUKS: encryption and decryption run inside
 * `huks.initSession` / `updateSession` / `finishSession`, so a compromised app
 * process cannot exfiltrate the raw key material.
 */
export class OhosCryptoProvider implements CryptoProvider {
  async ensureKey(alias: string): Promise<void> {
    const options: huks.HuksOptions = {
      properties: [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
        {
          tag: huks.HuksTag.HUKS_TAG_PURPOSE,
          value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT
        },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
        { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM }
      ]
    };
    try {
      await huks.generateKeyItem(alias, options);
      Logger.info(TAG, `generated device key ${alias}`);
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      // HUKS reports an existing alias as a failure; that is the idempotent case.
      Logger.debug(TAG, `key ${alias} already present (${failure.code})`);
    }
  }

  async encrypt(alias: string, plaintext: Uint8Array, aad: Uint8Array): Promise<Uint8Array> {
    const nonce: Uint8Array = randomNonce();
    const handle: huks.HuksSessionHandle = await huks.initSession(
      alias,
      sessionOptions(nonce, aad, huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT)
    );
    try {
      const updated: huks.HuksReturnResult = await huks.updateSession(
        handle.handle,
        { properties: [] },
        plaintext
      );
      const finished: huks.HuksReturnResult = await huks.finishSession(handle.handle, { properties: [] });
      const payload: Uint8Array = outOf(updated);
      const tagBytes: Uint8Array = outOf(finished);
      const out: Uint8Array = new Uint8Array(NONCE_BYTES + payload.length + tagBytes.length);
      out.set(nonce, IV_OFFSET);
      out.set(payload, CIPHER_OFFSET);
      out.set(tagBytes, CIPHER_OFFSET + payload.length);
      return out;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      throw new CryptoError(`encrypt failed: ${failure.message}`);
    } finally {
      await huks.abortSession(handle.handle, { properties: [] });
    }
  }

  async decrypt(alias: string, blob: Uint8Array, aad: Uint8Array): Promise<Uint8Array> {
    if (blob.length <= NONCE_BYTES + TAG_BYTES) {
      throw new CryptoError('cipher blob is too short to hold a nonce and a tag');
    }
    const nonce: Uint8Array = blob.slice(IV_OFFSET, CIPHER_OFFSET);
    const cipher: Uint8Array = blob.slice(CIPHER_OFFSET);
    const handle: huks.HuksSessionHandle = await huks.initSession(
      alias,
      sessionOptions(nonce, aad, huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT)
    );
    try {
      const updated: huks.HuksReturnResult = await huks.updateSession(
        handle.handle,
        { properties: [] },
        cipher
      );
      const finished: huks.HuksReturnResult = await huks.finishSession(handle.handle, { properties: [] });
      const head: Uint8Array = outOf(updated);
      const tail: Uint8Array = outOf(finished);
      const out: Uint8Array = new Uint8Array(head.length + tail.length);
      out.set(head, 0);
      out.set(tail, head.length);
      return out;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      throw new CryptoError(`decrypt failed (tampered or wrong key): ${failure.message}`);
    } finally {
      await huks.abortSession(handle.handle, { properties: [] });
    }
  }

  async deleteKey(alias: string): Promise<void> {
    const options: huks.HuksOptions = { properties: baseParams() };
    await huks.deleteKeyItem(alias, options);
    Logger.warn(TAG, `destroyed device key ${alias}`);
  }
}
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
 * Deterministic X25519 primitives for tests and vector generation.
 *
 * `scriptedDh` hands out key pairs from a fixed queue, so a whole conversation
 * — including every DH ratchet step — is reproducible byte for byte. The
 * generated vectors are what the Swift client replays; if either side changes
 * the ratchet algebra, the vectors stop matching.
 */
import { DhKeyPair, FullRatchetPrimitives } from '../../src/main/ets/crypto/DoubleRatchet';
import { nodePrimitives, x25519Public, x25519Shared } from './node-primitives';

export function keyPairFromSecret(secretKey: Uint8Array): DhKeyPair {
  return {
    privateKey: secretKey.slice(),
    publicKey: x25519Public(secretKey)
  };
}

/** Secret keys are fixed patterns so the vectors are readable and stable. */
export function secretKey(seed: number): Uint8Array {
  const key: Uint8Array = new Uint8Array(32);
  for (let i = 0; i < 32; i++) {
    key[i] = (seed * 31 + i * 7) & 0xff;
  }
  return key;
}

/**
 * DH primitives that recycle a fixed list of key pairs.
 *
 * `generateKeyPair` throws once the queue is empty: a test that unexpectedly
 * needs a fourth ratchet step should fail loudly rather than invent a key and
 * quietly produce different vectors.
 */
export function scriptedDh(seeds: number[]): { primitives: FullRatchetPrimitives; remaining: () => number } {
  const pairs: DhKeyPair[] = seeds.map((seed: number) => keyPairFromSecret(secretKey(seed)));
  const primitives: FullRatchetPrimitives = scriptedDhFromPairs(pairs);
  let used: number = 0;
  return {
    primitives: primitives,
    remaining: () => seeds.length - used
  };
}

/**
 * Same scripting, but with explicit key pairs.
 *
 * Vector generation uses this: the expected output must be tied to concrete
 * private keys that the Swift test can also load, not to a seed formula that
 * each implementation would have to re-derive.
 */
export function scriptedDhFromPairs(pairs: DhKeyPair[]): FullRatchetPrimitives {
  let cursor: number = 0;
  return {
    ...nodePrimitives,
    dh: {
      generateKeyPair(): DhKeyPair {
        if (cursor >= pairs.length) {
          throw new Error('scripted DH ran out of key pairs');
        }
        const produced: DhKeyPair = pairs[cursor];
        cursor += 1;
        return {
          privateKey: produced.privateKey.slice(),
          publicKey: produced.publicKey.slice()
        };
      },
      dh(privateKey: Uint8Array, publicKey: Uint8Array): Uint8Array {
        return x25519Shared(privateKey, publicKey);
      }
    }
  };
}
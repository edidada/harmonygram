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

import { BytesReader, BytesWriter, ProtocolError } from '../protocol/Bytes';
import { RatchetPrimitives } from './ChainRatchet';

/**
 * Double Ratchet (DH + symmetric chains), the Signal construction.
 *
 * What the single-chain version in `ChainRatchet.ts` could not do, and this
 * one can: **post-compromise security**. Every time a new ratchet public key
 * arrives, both sides mix a fresh X25519 output into the root key, so an
 * attacker who learned the complete state at time T cannot decrypt messages
 * after the next ratchet step — their root key is stale and the DH output that
 * would have advanced it needs a private key they never held.
 *
 * Honest scope: no header encryption, no X3DH prekey bundle (the initial
 * shared secret is supplied by the caller), skipped keys are in memory only,
 * and the code has not been audited. What it does implement is the full DH
 * ratchet with the same skip window and replay rules as the chain-only version.
 */

export interface DhKeyPair {
  readonly privateKey: Uint8Array;
  readonly publicKey: Uint8Array;
}

export interface DhPrimitives {
  generateKeyPair(): DhKeyPair;
  /** X25519(privateKey, publicKey) -> 32-byte shared secret. */
  dh(privateKey: Uint8Array, publicKey: Uint8Array): Uint8Array;
}

export interface FullRatchetPrimitives extends RatchetPrimitives {
  readonly dh: DhPrimitives;
}

export const RATCHET_VERSION: number = 2;
export const RATCHET_KEY_BYTES: number = 32;
export const RATCHET_MAX_SKIP: number = 2000;
/** Hard cap on stored message keys, independent of the per-chain window. */
export const RATCHET_MAX_STORED_KEYS: number = 1000;

const INFO_ROOT: string = 'hgtp1-double-ratchet-root-v1';
const CHAIN_MESSAGE_KEY: number = 0x01;
const CHAIN_NEXT_KEY: number = 0x02;

function asciiBytes(text: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code > 0x7f) {
      throw new ProtocolError('ratchet info strings must be ascii');
    }
    out[i] = code;
  }
  return out;
}

function hexOf(bytes: Uint8Array): string {
  const digits: string = '0123456789abcdef';
  let text: string = '';
  for (let i = 0; i < bytes.length; i++) {
    text += digits.charAt((bytes[i] >>> 4) & 0x0f);
    text += digits.charAt(bytes[i] & 0x0f);
  }
  return text;
}

function sameBytes(left: Uint8Array, right: Uint8Array): boolean {
  if (left.length !== right.length) {
    return false;
  }
  for (let i = 0; i < left.length; i++) {
    if (left[i] !== right[i]) {
      return false;
    }
  }
  return true;
}

function concat(left: Uint8Array, right: Uint8Array): Uint8Array {
  const out: Uint8Array = new Uint8Array(left.length + right.length);
  out.set(left, 0);
  out.set(right, left.length);
  return out;
}

function sessionSalt(sessionId: number): Uint8Array {
  const salt: Uint8Array = new Uint8Array(8);
  for (let i = 0; i < 4; i++) {
    salt[i] = (sessionId >>> (8 * i)) & 0xff;
  }
  return salt;
}

/** Twelve-byte deterministic nonce; uniqueness comes from the counter. */
export function ratchetNonce(sessionId: number, counter: number): Uint8Array {
  const nonce: Uint8Array = new Uint8Array(12);
  for (let i = 0; i < 4; i++) {
    nonce[i] = (sessionId >>> (8 * i)) & 0xff;
    nonce[4 + i] = (counter >>> (8 * i)) & 0xff;
  }
  return nonce;
}

export interface RatchetHeader {
  readonly version: number;
  readonly sessionId: number;
  /** Sender's current ratchet public key. */
  readonly publicKey: Uint8Array;
  /** How many messages that sender put on the previous chain. */
  readonly previousChainLength: number;
  readonly counter: number;
}

/** AAD binds every header field; a rewritten header cannot be replayed validly. */
export function ratchetAad(header: RatchetHeader): Uint8Array {
  const writer: BytesWriter = new BytesWriter();
  writer.u8(header.version);
  writer.u32(header.sessionId);
  writer.u32(header.previousChainLength);
  writer.u32(header.counter);
  writer.bytesBlock(header.publicKey);
  return writer.toUint8Array();
}

export function writeRatchetHeader(writer: BytesWriter, header: RatchetHeader): void {
  writer.u8(header.version);
  writer.u32(header.sessionId);
  writer.u32(header.previousChainLength);
  writer.u32(header.counter);
  writer.bytesBlock(header.publicKey);
}

export function readRatchetHeader(reader: BytesReader): RatchetHeader {
  const version: number = reader.u8();
  if (version !== RATCHET_VERSION) {
    throw new ProtocolError(`unsupported ratchet header version ${version}`);
  }
  const sessionId: number = reader.u32();
  const previousChainLength: number = reader.u32();
  const counter: number = reader.u32();
  const publicKey: Uint8Array = reader.bytesBlock();
  if (publicKey.length !== RATCHET_KEY_BYTES) {
    throw new ProtocolError(`ratchet public key must be ${RATCHET_KEY_BYTES} bytes`);
  }
  return { version, sessionId, publicKey, previousChainLength, counter };
}

export interface RatchetMessage {
  readonly header: RatchetHeader;
  /** `ciphertext || tag`, as produced by AES-256-GCM. */
  readonly ciphertext: Uint8Array;
}

/** Persistable session state (see `exportState`). */
export interface RatchetSnapshot {
  readonly sessionId: number;
  readonly rootKey: Uint8Array;
  readonly selfPrivateKey: Uint8Array;
  readonly selfPublicKey: Uint8Array;
  readonly remotePublicKey: Uint8Array | null;
  readonly sendChain: Uint8Array | null;
  readonly receiveChain: Uint8Array | null;
  readonly sendCounter: number;
  readonly receiveCounter: number;
  readonly previousSendCount: number;
  readonly skippedKeys: ReadonlyArray<string>;
  readonly skippedValues: ReadonlyArray<Uint8Array>;
}

function kdfRoot(
  rootKey: Uint8Array,
  dhOutput: Uint8Array,
  primitives: FullRatchetPrimitives
): { readonly rootKey: Uint8Array; readonly chainKey: Uint8Array } {
  if (rootKey.length !== 32 || dhOutput.length !== 32) {
    throw new ProtocolError('ratchet KDF needs 32-byte inputs');
  }
  const material: Uint8Array = primitives.hkdfSha256(
    dhOutput,
    rootKey,
    asciiBytes(INFO_ROOT),
    64
  );
  return {
    rootKey: material.slice(0, 32),
    chainKey: material.slice(32, 64)
  };
}

export class DoubleRatchetSession {
  /**
   * Everything needed to resume after a restart.
   *
   * Skipped keys are part of the state on purpose: dropping them on restart
   * would turn every in-flight message into an undecryptable one. They are also
   * the most sensitive field — a snapshot is as good as the session.
   */
  exportState(): RatchetSnapshot {
    const skipped: string[] = [];
    this.skipped.forEach((ignored: Uint8Array, key: string) => {
      skipped.push(key);
    });
    return {
      sessionId: this.sessionId,
      rootKey: this.rootKey.slice(),
      selfPrivateKey: this.selfKeyPair.privateKey.slice(),
      selfPublicKey: this.selfKeyPair.publicKey.slice(),
      remotePublicKey: this.remotePublicKey === null ? null : this.remotePublicKey.slice(),
      sendChain: this.sendChain === null ? null : this.sendChain.slice(),
      receiveChain: this.receiveChain === null ? null : this.receiveChain.slice(),
      sendCounter: this.sendCounter,
      receiveCounter: this.receiveCounter,
      previousSendCount: this.previousSendCount,
      skippedKeys: skipped,
      skippedValues: skipped.map((key: string) => {
        const value: Uint8Array | undefined = this.skipped.get(key);
        return value === undefined ? new Uint8Array(0) : value.slice();
      })
    };
  }

  static fromState(snapshot: RatchetSnapshot, primitives: FullRatchetPrimitives): DoubleRatchetSession {
    if (snapshot.rootKey.length !== 32) {
      throw new ProtocolError('snapshot root key must be 32 bytes');
    }
    const session: DoubleRatchetSession = new DoubleRatchetSession(
      snapshot.sessionId,
      primitives,
      snapshot.rootKey.slice(),
      {
        privateKey: snapshot.selfPrivateKey.slice(),
        publicKey: snapshot.selfPublicKey.slice()
      },
      snapshot.remotePublicKey === null ? null : snapshot.remotePublicKey.slice()
    );
    session.sendChain = snapshot.sendChain === null ? null : snapshot.sendChain.slice();
    session.receiveChain = snapshot.receiveChain === null ? null : snapshot.receiveChain.slice();
    session.sendCounter = snapshot.sendCounter;
    session.receiveCounter = snapshot.receiveCounter;
    session.previousSendCount = snapshot.previousSendCount;
    for (let i = 0; i < snapshot.skippedKeys.length; i++) {
      session.skipped.set(snapshot.skippedKeys[i], snapshot.skippedValues[i].slice());
    }
    return session;
  }

  readonly sessionId: number;
  private readonly primitives: FullRatchetPrimitives;
  private rootKey: Uint8Array;
  private selfKeyPair: DhKeyPair;
  private remotePublicKey: Uint8Array | null;
  private sendChain: Uint8Array | null = null;
  private receiveChain: Uint8Array | null = null;
  private sendCounter: number = 0;
  private receiveCounter: number = 0;
  private previousSendCount: number = 0;
  private skipped: Map<string, Uint8Array> = new Map<string, Uint8Array>();

  private constructor(
    sessionId: number,
    primitives: FullRatchetPrimitives,
    rootKey: Uint8Array,
    selfKeyPair: DhKeyPair,
    remotePublicKey: Uint8Array | null
  ) {
    this.sessionId = sessionId;
    this.primitives = primitives;
    this.rootKey = rootKey;
    this.selfKeyPair = selfKeyPair;
    this.remotePublicKey = remotePublicKey;
  }

  /**
   * Initiator: already knows the peer's ratchet key (it arrived with the
   * prekey bundle), so the first sending chain is derived immediately.
   */
  static initiator(
    sessionId: number,
    sharedSecret: Uint8Array,
    remotePublicKey: Uint8Array,
    primitives: FullRatchetPrimitives
  ): DoubleRatchetSession {
    if (sharedSecret.length !== 32) {
      throw new ProtocolError('shared secret must be 32 bytes');
    }
    if (remotePublicKey.length !== RATCHET_KEY_BYTES) {
      throw new ProtocolError('ratchet public key must be 32 bytes');
    }
    const rootKey: Uint8Array = primitives.hkdfSha256(
      sharedSecret,
      sessionSalt(sessionId),
      asciiBytes(INFO_ROOT),
      32
    );
    const selfKeyPair: DhKeyPair = primitives.dh.generateKeyPair();
    const session: DoubleRatchetSession = new DoubleRatchetSession(
      sessionId,
      primitives,
      rootKey,
      selfKeyPair,
      remotePublicKey.slice()
    );
    const stepped: { rootKey: Uint8Array; chainKey: Uint8Array } = kdfRoot(
      rootKey,
      primitives.dh.dh(selfKeyPair.privateKey, remotePublicKey),
      primitives
    );
    session.rootKey = stepped.rootKey;
    session.sendChain = stepped.chainKey;
    return session;
  }

  /** Responder: derives everything from the first header it receives. */
  static responder(
    sessionId: number,
    sharedSecret: Uint8Array,
    keyPair: DhKeyPair,
    primitives: FullRatchetPrimitives
  ): DoubleRatchetSession {
    if (sharedSecret.length !== 32) {
      throw new ProtocolError('shared secret must be 32 bytes');
    }
    if (keyPair.privateKey.length !== RATCHET_KEY_BYTES || keyPair.publicKey.length !== RATCHET_KEY_BYTES) {
      throw new ProtocolError('ratchet key pair must be 32 bytes per half');
    }
    const rootKey: Uint8Array = primitives.hkdfSha256(
      sharedSecret,
      sessionSalt(sessionId),
      asciiBytes(INFO_ROOT),
      32
    );
    return new DoubleRatchetSession(sessionId, primitives, rootKey, keyPair, null);
  }

  get currentPublicKey(): Uint8Array {
    return this.selfKeyPair.publicKey;
  }

  get sendingCounter(): number {
    return this.sendCounter;
  }

  get receivingCounter(): number {
    return this.receiveCounter;
  }

  get storedKeyCount(): number {
    return this.skipped.size;
  }

  /** True once a peer ratchet key has been seen; before that, nothing can be sent. */
  get canSend(): boolean {
    return this.sendChain !== null;
  }

  /**
   * Seals one message.
   *
   * The header carries the ratchet key that produced this chain, so the peer
   * can tell "same chain, counter N" from "you rotated your key".
   */
  encrypt(plaintext: Uint8Array): RatchetMessage {
    const chain: Uint8Array | null = this.sendChain;
    if (chain === null) {
      throw new ProtocolError('no sending chain yet: the peer has not ratcheted');
    }
    const counter: number = this.sendCounter;
    const messageKey: Uint8Array = this.primitives.hmacSha256(chain, new Uint8Array([CHAIN_MESSAGE_KEY]));
    const nextChainKey: Uint8Array = this.primitives.hmacSha256(chain, new Uint8Array([CHAIN_NEXT_KEY]));

    this.sendChain = nextChainKey;
    this.sendCounter = counter + 1;

    const header: RatchetHeader = {
      version: RATCHET_VERSION,
      sessionId: this.sessionId,
      publicKey: this.selfKeyPair.publicKey,
      previousChainLength: this.previousSendCount,
      counter
    };
    const ciphertext: Uint8Array = this.primitives.seal(
      messageKey,
      ratchetNonce(this.sessionId, counter),
      plaintext,
      ratchetAad(header)
    );
    return { header, ciphertext };
  }

  /**
   * Opens one message, ratcheting first when the header carries a new key.
   *
   * Order matters: skipped keys for the *outgoing* chain are stored before the
   * ratchet so a message that was in flight while the peer rotated its key can
   * still be decrypted afterwards.
   */
  decrypt(header: RatchetHeader, ciphertext: Uint8Array): Uint8Array {
    if (header.version !== RATCHET_VERSION) {
      throw new ProtocolError(`unsupported ratchet header version ${header.version}`);
    }
    if (header.sessionId !== this.sessionId) {
      throw new ProtocolError('ratchet header belongs to another session');
    }

    const remote: Uint8Array | null = this.remotePublicKey;
    if (remote === null || !sameBytes(remote, header.publicKey)) {
      this.ratchetTo(header);
    }

    const chainTag: string = hexOf(header.publicKey);
    const storedKey: string = `${chainTag}:${header.counter}`;
    const aad: Uint8Array = ratchetAad(header);

    const saved: Uint8Array | undefined = this.skipped.get(storedKey);
    if (saved !== undefined) {
      const plaintext: Uint8Array = this.openWith(saved, header, ciphertext, aad);
      this.skipped.delete(storedKey);
      return plaintext;
    }

    if (header.counter < this.receiveCounter) {
      throw new ProtocolError(`ratchet message ${header.counter} is a replay or too old`);
    }
    if (header.counter - this.receiveCounter > RATCHET_MAX_SKIP) {
      throw new ProtocolError(`ratchet message ${header.counter} is too far ahead`);
    }

    const messageKey: Uint8Array = this.advanceReceivingChain(header.counter, chainTag);
    const plaintext: Uint8Array = this.openWith(messageKey, header, ciphertext, aad);
    this.receiveCounter = header.counter + 1;
    return plaintext;
  }

  /**
   * Authenticates one message.
   *
   * Any failure — wrong key, tampered header, truncated tag — becomes a
   * `ProtocolError`. The platform AEAD raises its own error type, and letting
   * that leak would make the two clients behave differently on the same
   * corrupt input.
   */
  private openWith(
    messageKey: Uint8Array,
    header: RatchetHeader,
    ciphertext: Uint8Array,
    aad: Uint8Array
  ): Uint8Array {
    try {
      return this.primitives.open(messageKey, ratchetNonce(this.sessionId, header.counter), ciphertext, aad);
    } catch (error) {
      throw new ProtocolError(
        `ratchet message ${header.counter} failed to authenticate (${String(error)})`
      );
    }
  }

  /**
   * DH ratchet step. Replaces both chains; this is where post-compromise
   * security comes from, and why the old root key stops being useful to
   * anyone who stole it.
   */
  private ratchetTo(header: RatchetHeader): void {
    this.skipRemaining(header.previousChainLength);
    this.previousSendCount = this.sendCounter;
    this.sendCounter = 0;
    this.receiveCounter = 0;

    const incoming: Uint8Array = header.publicKey;
    if (incoming.length !== RATCHET_KEY_BYTES) {
      throw new ProtocolError('ratchet public key must be 32 bytes');
    }

    // 1. Receiving chain: our current key pair against the peer's new key.
    const receiveStep: { rootKey: Uint8Array; chainKey: Uint8Array } = kdfRoot(
      this.rootKey,
      this.primitives.dh.dh(this.selfKeyPair.privateKey, incoming),
      this.primitives
    );
    this.rootKey = receiveStep.rootKey;
    this.receiveChain = receiveStep.chainKey;

    // 2. Fresh key pair, then the sending chain against the same peer key.
    this.selfKeyPair = this.primitives.dh.generateKeyPair();
    const sendStep: { rootKey: Uint8Array; chainKey: Uint8Array } = kdfRoot(
      this.rootKey,
      this.primitives.dh.dh(this.selfKeyPair.privateKey, incoming),
      this.primitives
    );
    this.rootKey = sendStep.rootKey;
    this.sendChain = sendStep.chainKey;
    this.remotePublicKey = incoming.slice();
  }

  /** Stores every key of the current chain that the peer already skipped. */
  private skipRemaining(untilCounter: number): void {
    if (this.receiveChain === null || this.remotePublicKey === null) {
      return;
    }
    const tag: string = hexOf(this.remotePublicKey);
    while (this.receiveCounter < untilCounter) {
      if (this.skipped.size >= RATCHET_MAX_STORED_KEYS) {
        throw new ProtocolError('skipped key store is full');
      }
      const messageKey: Uint8Array = this.primitives.hmacSha256(
        this.receiveChain,
        new Uint8Array([CHAIN_MESSAGE_KEY])
      );
      this.skipped.set(`${tag}:${this.receiveCounter}`, messageKey);
      this.receiveChain = this.primitives.hmacSha256(
        this.receiveChain,
        new Uint8Array([CHAIN_NEXT_KEY])
      );
      this.receiveCounter += 1;
    }
  }

  /** Walks the receiving chain to `target`, storing the keys it passes. */
  private advanceReceivingChain(target: number, chainTag: string): Uint8Array {
    let chain: Uint8Array | null = this.receiveChain;
    if (chain === null) {
      throw new ProtocolError('no receiving chain: ratchet step missing');
    }
    let counter: number = this.receiveCounter;
    let messageKey: Uint8Array | null = null;

    while (counter <= target) {
      const derived: Uint8Array = this.primitives.hmacSha256(chain, new Uint8Array([CHAIN_MESSAGE_KEY]));
      const next: Uint8Array = this.primitives.hmacSha256(chain, new Uint8Array([CHAIN_NEXT_KEY]));
      if (counter === target) {
        messageKey = derived;
      } else {
        if (this.skipped.size >= RATCHET_MAX_STORED_KEYS) {
          throw new ProtocolError('skipped key store is full');
        }
        this.skipped.set(`${chainTag}:${counter}`, derived);
      }
      chain = next;
      counter += 1;
    }

    this.receiveChain = chain;
    if (messageKey === null) {
      throw new ProtocolError('internal ratchet error: no message key produced');
    }
    return messageKey;
  }
}

export { concat as concatRatchetBytes };
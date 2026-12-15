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

import {
  BytesReader,
  BytesWriter,
  ProtocolError,
  RatchetPrimitives,
  SecretChatSession,
  SecretEnvelope,
  SecretRole,
  decodeUtf8,
  encodeUtf8,
  readSecretEnvelope,
  writeSecretEnvelope
} from '@harmonygram/core';

/** Lifecycle of one secret chat. */
export type SecretState = 'off' | 'ready' | 'closed';

export type SecretListener = (viewModel: SecretChatViewModel) => void;

/** Result of sealing one outgoing message. */
export interface SealedMessage {
  readonly envelope: Uint8Array;
  readonly counter: number;
}

const FINGERPRINT_INFO: string = 'hgtp1-secret-fingerprint-v1';
const FINGERPRINT_BYTES: number = 16;
const MAX_PLAINTEXT_BYTES: number = 32 * 1024;

function asciiBytes(text: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code > 0x7f) {
      throw new ProtocolError('fingerprint info must be ascii');
    }
    out[i] = code;
  }
  return out;
}

function hexOf(bytes: Uint8Array): string {
  const digits: string = '0123456789abcdef';
  let text: string = '';
  for (let i = 0; i < bytes.length; i++) {
    const value: number = bytes[i];
    text += digits.charAt((value >>> 4) & 0x0f);
    text += digits.charAt(value & 0x0f);
  }
  return text;
}

/** Groups a hex string in fours so a human can compare it out loud. */
function grouped(hex: string): string {
  const groups: string[] = [];
  for (let i = 0; i < hex.length; i += 4) {
    groups.push(hex.slice(i, i + 4));
  }
  return groups.join(' ');
}

/**
 * Secret chat state on top of the shared chain ratchet.
 *
 * This owns the parts a screen needs and nothing else: when a session exists,
 * how to turn text into an envelope and back, a fingerprint the two users can
 * read to each other, and counters for the UI.
 *
 * The handshake is deliberately *not* here. Establishing the X25519 shared
 * secret (and the salt binding both public keys) belongs to the key-exchange
 * layer, which the caller drives; this class refuses to guess a secret on the
 * user's behalf, because a silently self-generated secret would give a
 * convincing green lock over a conversation with nobody.
 */
export class SecretChatViewModel {
  readonly chatId: number;
  private readonly primitives: RatchetPrimitives;
  private session: SecretChatSession | null = null;
  private sharedSecret: Uint8Array | null = null;
  private state: SecretState = 'off';
  private sent: number = 0;
  private received: number = 0;
  private lastErrorText: string = '';
  private listeners: SecretListener[] = [];

  constructor(chatId: number, primitives: RatchetPrimitives) {
    this.chatId = chatId;
    this.primitives = primitives;
  }

  get currentState(): SecretState {
    return this.state;
  }

  /** True when messages are end-to-end encrypted rather than server-visible. */
  get active(): boolean {
    return this.state === 'ready';
  }

  get sentCount(): number {
    return this.sent;
  }

  get receivedCount(): number {
    return this.received;
  }

  get lastError(): string {
    return this.lastErrorText;
  }

  observe(listener: SecretListener): void {
    this.listeners.push(listener);
  }

  dispose(): void {
    this.listeners = [];
    this.session = null;
    this.sharedSecret = null;
    this.state = 'off';
  }

  /**
   * Starts a session from an already agreed X25519 secret.
   *
   * `salt` must be the same on both sides — in practice the hash of both public
   * keys in canonical order, which is what stops one side's DH output from
   * being reflected back into the other direction.
   */
  begin(sessionId: number, sharedSecret: Uint8Array, salt: Uint8Array, role: SecretRole): void {
    if (sharedSecret.length !== 32) {
      throw new ProtocolError('shared secret must be 32 bytes');
    }
    this.session = SecretChatSession.fromSharedSecret(
      sessionId,
      sharedSecret,
      salt,
      role,
      this.primitives
    );
    this.sharedSecret = sharedSecret.slice();
    this.state = 'ready';
    this.sent = 0;
    this.received = 0;
    this.lastErrorText = '';
    this.notify();
  }

  /** Ends the session; the chain keys are dropped, not archived. */
  close(): void {
    if (this.state === 'off') {
      return;
    }
    this.session = null;
    this.sharedSecret = null;
    this.state = 'closed';
    this.notify();
  }

  /**
   * Short human-comparable digest of the agreed secret.
   *
   * Both users read it aloud in the call before trusting the session. Eight
   * groups of four hex digits is the usual compromise between "comparable by
   * voice" and "not brute-forceable in the time it takes to say it".
   */
  fingerprint(): string {
    const secret: Uint8Array | null = this.sharedSecret;
    if (secret === null) {
      return '';
    }
    const digest: Uint8Array = this.primitives.hmacSha256(secret, asciiBytes(FINGERPRINT_INFO));
    return grouped(hexOf(digest.slice(0, FINGERPRINT_BYTES)));
  }

  /** Seals one outgoing message into a wire-ready envelope. */
  sealText(text: string): SealedMessage {
    const session: SecretChatSession | null = this.session;
    if (session === null || this.state !== 'ready') {
      throw new ProtocolError('secret chat is not established');
    }
    const plaintext: Uint8Array = encodeUtf8(text);
    if (plaintext.length === 0 || plaintext.length > MAX_PLAINTEXT_BYTES) {
      throw new ProtocolError('secret message is empty or too large');
    }
    const envelope: SecretEnvelope = session.encrypt(plaintext);
    const writer: BytesWriter = new BytesWriter();
    writeSecretEnvelope(writer, envelope);
    this.sent += 1;
    this.lastErrorText = '';
    this.notify();
    return { envelope: writer.toUint8Array(), counter: envelope.counter };
  }

  /**
   * Opens an incoming envelope and returns its text.
   *
   * A failure does not corrupt the session state: the error is reported to the
   * caller *and* remembered on the view model, because a rejected replay is a
   * security event the user should be able to see rather than a silent drop.
   */
  openBytes(bytes: Uint8Array): string {
    const session: SecretChatSession | null = this.session;
    if (session === null || this.state !== 'ready') {
      throw new ProtocolError('secret chat is not established');
    }
    try {
      const envelope: SecretEnvelope = readSecretEnvelope(new BytesReader(bytes));
      const plaintext: Uint8Array = session.decrypt(envelope);
      const text: string = decodeUtf8(plaintext);
      this.received += 1;
      this.lastErrorText = '';
      this.notify();
      return text;
    } catch (error) {
      this.lastErrorText = error instanceof Error ? error.message : 'decrypt failed';
      this.notify();
      throw error;
    }
  }

  private notify(): void {
    for (const listener of this.listeners) {
      listener(this);
    }
  }
}
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { ProtocolError } from '@harmonygram/core';
import { nodePrimitives } from '../../../commons/core/test/support/node-primitives';
import { SealedMessage, SecretChatViewModel } from '../src/main/ets/SecretChatViewModel';

const SECRET: Uint8Array = new Uint8Array(32).fill(7);
const SALT: Uint8Array = new Uint8Array(32).fill(9);
const SESSION: number = 0xa1b2c3d4;

function pair(): { initiator: SecretChatViewModel; responder: SecretChatViewModel } {
  const initiator: SecretChatViewModel = new SecretChatViewModel(1, nodePrimitives);
  const responder: SecretChatViewModel = new SecretChatViewModel(1, nodePrimitives);
  initiator.begin(SESSION, SECRET, SALT, 'initiator');
  responder.begin(SESSION, SECRET, SALT, 'responder');
  return { initiator, responder };
}

describe('SecretChatViewModel', () => {
  it('starts off and refuses to seal before a session exists', () => {
    const model: SecretChatViewModel = new SecretChatViewModel(1, nodePrimitives);
    expect(model.currentState).toBe('off');
    expect(model.active).toBe(false);
    expect(model.fingerprint()).toBe('');
    expect(() => model.sealText('hi')).toThrow(ProtocolError);
  });

  it('establishes in both directions and reports the same fingerprint', () => {
    const { initiator, responder } = pair();
    expect(initiator.active).toBe(true);
    const fingerprint: string = initiator.fingerprint();
    expect(fingerprint).toMatch(/^[0-9a-f]{4}( [0-9a-f]{4}){7}$/);
    expect(responder.fingerprint()).toBe(fingerprint);
  });

  it('round-trips utf-8 text through the envelope', () => {
    const { initiator, responder } = pair();
    const sealed: SealedMessage = initiator.sealText('晚点一起看发布会 🎉');
    expect(sealed.counter).toBe(0);
    expect(responder.openBytes(sealed.envelope)).toBe('晚点一起看发布会 🎉');
    expect(initiator.sentCount).toBe(1);
    expect(responder.receivedCount).toBe(1);
  });

  it('keeps the two directions independent so counters do not collide', () => {
    const { initiator, responder } = pair();
    const forward: SealedMessage = initiator.sealText('ping');
    const backward: SealedMessage = responder.sealText('pong');
    expect(forward.counter).toBe(0);
    expect(backward.counter).toBe(0);
    expect(responder.openBytes(forward.envelope)).toBe('ping');
    expect(initiator.openBytes(backward.envelope)).toBe('pong');
  });

  it('rejects a replayed envelope and remembers the failure', () => {
    const { initiator, responder } = pair();
    const sealed: SealedMessage = initiator.sealText('once');
    expect(responder.openBytes(sealed.envelope)).toBe('once');
    expect(() => responder.openBytes(sealed.envelope)).toThrow(ProtocolError);
    expect(responder.lastError).toMatch(/replay|too old/);
    expect(responder.receivedCount).toBe(1);
  });

  it('rejects an envelope sealed under another session id', () => {
    const initiator: SecretChatViewModel = new SecretChatViewModel(1, nodePrimitives);
    const other: SecretChatViewModel = new SecretChatViewModel(1, nodePrimitives);
    initiator.begin(SESSION, SECRET, SALT, 'initiator');
    other.begin(SESSION, SECRET, SALT, 'responder');
    const sealed: SealedMessage = initiator.sealText('hi');

    const stranger: SecretChatViewModel = new SecretChatViewModel(1, nodePrimitives);
    stranger.begin(SESSION + 1, SECRET, SALT, 'responder');
    expect(() => stranger.openBytes(sealed.envelope)).toThrow(/another session/);
  });

  it('rejects empty and oversized plaintext', () => {
    const { initiator } = pair();
    expect(() => initiator.sealText('')).toThrow(/empty/);
    expect(() => initiator.sealText('x'.repeat(32 * 1024 + 1))).toThrow(/too large/);
    expect(initiator.sentCount).toBe(0);
  });

  it('closes the session and drops the keys', () => {
    const { initiator } = pair();
    initiator.close();
    expect(initiator.currentState).toBe('closed');
    expect(initiator.active).toBe(false);
    expect(initiator.fingerprint()).toBe('');
    expect(() => initiator.sealText('late')).toThrow(/not established/);
    initiator.close();
    expect(initiator.currentState).toBe('closed');
  });

  it('notifies observers on begin, seal, open and close', () => {
    const initiator: SecretChatViewModel = new SecretChatViewModel(1, nodePrimitives);
    const responder: SecretChatViewModel = new SecretChatViewModel(1, nodePrimitives);
    let calls: number = 0;
    initiator.observe(() => {
      calls += 1;
    });
    initiator.begin(SESSION, SECRET, SALT, 'initiator');
    responder.begin(SESSION, SECRET, SALT, 'responder');
    const sealed: SealedMessage = initiator.sealText('a');
    responder.openBytes(sealed.envelope);
    initiator.close();
    expect(calls).toBe(3);
  });
});
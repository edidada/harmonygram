/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import {
  Update,
  applyUpdate,
  emptyState,
  messagesOf,
  reduce,
  totalUnread
} from '../src/main/ets/protocol/UpdateReducer';
import { ChatMessage, ChatState, MsgId } from '../src/main/ets/protocol/Types';

const CHAT: number = 42;

function id(second: number, tick: number): MsgId {
  return { hi: second, lo: tick * 4 };
}

function message(msgId: MsgId, text: string, outgoing: boolean = false): ChatMessage {
  return {
    msgId: msgId,
    chatId: CHAT,
    senderId: outgoing ? 1 : 2,
    date: msgId.hi,
    text: text,
    outgoing: outgoing,
    deleted: false
  };
}

function withMessages(messages: ReadonlyArray<ChatMessage>): ChatState {
  let state: ChatState = emptyState();
  for (const item of messages) {
    state = applyUpdate(state, { kind: 'newMessage', message: item, chatTitle: 'Alice' });
  }
  return state;
}

describe('applyUpdate / newMessage', () => {
  it('creates a chat summary for the first message and counts it as unread', () => {
    const state: ChatState = withMessages([message(id(100, 0), 'hello')]);
    expect(state.chats).toHaveLength(1);
    expect(state.chats[0].chatId).toBe(CHAT);
    expect(state.chats[0].title).toBe('Alice');
    expect(state.chats[0].unreadCount).toBe(1);
    expect(state.chats[0].lastPreview).toBe('hello');
    expect(state.chats[0].lastDate).toBe(100);
  });

  it('does not raise the unread badge for outgoing messages', () => {
    const state: ChatState = withMessages([message(id(100, 0), 'sent', true)]);
    expect(state.chats[0].unreadCount).toBe(0);
  });

  it('stores messages in msgId order regardless of arrival order', () => {
    const state: ChatState = withMessages([
      message(id(102, 1), 'third'),
      message(id(100, 0), 'first'),
      message(id(101, 2), 'second')
    ]);
    const texts: string[] = messagesOf(state, CHAT).map((item: ChatMessage) => item.text);
    expect(texts).toEqual(['first', 'second', 'third']);
  });

  it('keeps the newest message as the chat preview even when older ones arrive late', () => {
    let state: ChatState = withMessages([message(id(102, 1), 'newest')]);
    state = applyUpdate(state, { kind: 'newMessage', message: message(id(100, 0), 'older') });
    expect(state.chats[0].lastPreview).toBe('newest');
    expect(state.chats[0].lastDate).toBe(102);
    expect(state.chats[0].unreadCount).toBe(2);
  });

  it('ignores a replayed message id', () => {
    const first: ChatState = withMessages([message(id(100, 0), 'hello')]);
    const second: ChatState = applyUpdate(first, {
      kind: 'newMessage',
      message: message(id(100, 0), 'hello')
    });
    expect(second).toBe(first);
    expect(messagesOf(second, CHAT)).toHaveLength(1);
  });

  it('truncates an over-long preview', () => {
    const long: string = 'x'.repeat(300);
    const state: ChatState = withMessages([message(id(100, 0), long)]);
    expect(state.chats[0].lastPreview.length).toBe(121);
    expect(state.chats[0].lastPreview.endsWith('…')).toBe(true);
  });
});

describe('applyUpdate / editMessage', () => {
  it('updates text and preview of the latest message', () => {
    let state: ChatState = withMessages([message(id(100, 0), 'typo')]);
    state = applyUpdate(state, {
      kind: 'editMessage',
      chatId: CHAT,
      msgId: id(100, 0),
      text: 'fixed',
      editedAt: 170
    });
    expect(messagesOf(state, CHAT)[0].text).toBe('fixed');
    expect(messagesOf(state, CHAT)[0].editedAt).toBe(170);
    expect(state.chats[0].lastPreview).toBe('fixed');
  });

  it('is a no-op for an unknown chat', () => {
    const state: ChatState = emptyState();
    expect(
      applyUpdate(state, { kind: 'editMessage', chatId: 7, msgId: id(1, 0), text: 'x', editedAt: 1 })
    ).toBe(state);
  });
});

describe('applyUpdate / deleteMessages', () => {
  it('turns the message into a tombstone without shifting the index', () => {
    let state: ChatState = withMessages([message(id(100, 0), 'one'), message(id(101, 0), 'two')]);
    state = applyUpdate(state, { kind: 'deleteMessages', chatId: CHAT, msgIds: [id(100, 0)] });
    const list: ReadonlyArray<ChatMessage> = messagesOf(state, CHAT);
    expect(list).toHaveLength(2);
    expect(list[0].deleted).toBe(true);
    expect(list[0].text).toBe('');
    expect(list[1].deleted).toBe(false);
  });

  it('re-renders the preview as deleted when the last message is removed', () => {
    let state: ChatState = withMessages([message(id(100, 0), 'bye')]);
    state = applyUpdate(state, { kind: 'deleteMessages', chatId: CHAT, msgIds: [id(100, 0)] });
    expect(state.chats[0].lastPreview).toBe('[deleted]');
  });
});

describe('applyUpdate / readHistory', () => {
  it('recounts unread messages above the read marker', () => {
    let state: ChatState = withMessages([
      message(id(100, 0), 'a'),
      message(id(101, 0), 'b'),
      message(id(102, 0), 'c')
    ]);
    expect(state.chats[0].unreadCount).toBe(3);
    state = applyUpdate(state, { kind: 'readHistory', chatId: CHAT, maxId: id(101, 0) });
    expect(state.chats[0].unreadCount).toBe(1);
  });

  it('ignores outgoing and deleted messages when recounting', () => {
    let state: ChatState = withMessages([
      message(id(100, 0), 'in'),
      message(id(101, 0), 'out', true),
      message(id(102, 0), 'gone')
    ]);
    state = applyUpdate(state, { kind: 'deleteMessages', chatId: CHAT, msgIds: [id(102, 0)] });
    state = applyUpdate(state, { kind: 'readHistory', chatId: CHAT, maxId: id(99, 0) });
    expect(state.chats[0].unreadCount).toBe(1);
  });

  it('is a no-op when the computed badge is unchanged', () => {
    let state: ChatState = withMessages([message(id(100, 0), 'a')]);
    state = applyUpdate(state, { kind: 'readHistory', chatId: CHAT, maxId: id(50, 0) });
    const again: ChatState = applyUpdate(state, { kind: 'readHistory', chatId: CHAT, maxId: id(50, 0) });
    expect(again).toBe(state);
  });
});

describe('applyUpdate / chatMeta and ordering', () => {
  it('pins a chat to the top of the list', () => {
    let state: ChatState = emptyState();
    state = applyUpdate(state, {
      kind: 'newMessage',
      message: message(id(200, 0), 'newer'),
      chatTitle: 'Bob'
    });
    let other: ChatMessage = message(id(100, 0), 'older');
    other = { ...other, chatId: 7 };
    state = applyUpdate(state, { kind: 'newMessage', message: other, chatTitle: 'Carol' });
    expect(state.chats.map((chat) => chat.chatId)).toEqual([42, 7]);
    state = applyUpdate(state, { kind: 'chatMeta', chatId: 7, pinned: true });
    expect(state.chats.map((chat) => chat.chatId)).toEqual([7, 42]);
  });

  it('applies partial metadata updates', () => {
    let state: ChatState = withMessages([message(id(100, 0), 'hi')]);
    state = applyUpdate(state, { kind: 'chatMeta', chatId: CHAT, muted: true, online: true });
    expect(state.chats[0].muted).toBe(true);
    expect(state.chats[0].online).toBe(true);
    expect(state.chats[0].title).toBe('Alice');
  });

  it('ignores metadata for an unknown chat', () => {
    const state: ChatState = emptyState();
    expect(applyUpdate(state, { kind: 'chatMeta', chatId: 1, muted: true })).toBe(state);
  });
});

describe('reduce and totalUnread', () => {
  it('folds a batch in arrival order', () => {
    const updates: Update[] = [
      { kind: 'newMessage', message: message(id(100, 0), 'a'), chatTitle: 'Alice' },
      { kind: 'newMessage', message: message(id(101, 0), 'b') },
      { kind: 'readHistory', chatId: CHAT, maxId: id(101, 0) }
    ];
    const state: ChatState = reduce(emptyState(), updates);
    expect(state.chats[0].unreadCount).toBe(0);
    expect(state.chats[0].lastPreview).toBe('b');
    expect(totalUnread(state)).toBe(0);
  });

  it('sums unread badges across chats', () => {
    let state: ChatState = withMessages([message(id(100, 0), 'a')]);
    state = applyUpdate(state, {
      kind: 'newMessage',
      message: { ...message(id(100, 0), 'b'), chatId: 7 },
      chatTitle: 'Carol'
    });
    expect(totalUnread(state)).toBe(2);
  });
});
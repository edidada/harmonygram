/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { ChatMessage, ChatState, MsgId, emptyState } from '@harmonygram/core';
import { ChatListViewModel, ChatRow } from '../src/main/ets/ChatListViewModel';

function id(second: number): MsgId {
  return { hi: second, lo: 0 };
}

function message(chatId: number, second: number, text: string): ChatMessage {
  return {
    msgId: id(second),
    chatId: chatId,
    senderId: 9,
    date: second,
    text: text,
    outgoing: false,
    deleted: false
  };
}

function seed(): ChatListViewModel {
  const viewModel: ChatListViewModel = new ChatListViewModel();
  viewModel.applyAll([
    { kind: 'newMessage', message: message(2, 200, '晚上吃什么'), chatTitle: 'Alice' },
    { kind: 'newMessage', message: message(3, 150, 'build is green'), chatTitle: 'Bob' },
    { kind: 'newMessage', message: message(2, 210, '火锅'), chatTitle: 'Alice' }
  ]);
  return viewModel;
}

describe('ChatListViewModel', () => {
  it('orders rows by recency and keeps the newest preview', () => {
    const rows: ChatRow[] = seed().rows();
    expect(rows.map((row: ChatRow) => row.chatId)).toEqual([2, 3]);
    expect(rows[0].preview).toBe('火锅');
    expect(rows[0].unreadCount).toBe(2);
  });

  it('sums the unread badge across chats', () => {
    expect(seed().totalUnread).toBe(3);
  });

  it('filters by title and preview, case-insensitively', () => {
    const viewModel: ChatListViewModel = seed();
    viewModel.setQuery('BUILD');
    expect(viewModel.rows().map((row: ChatRow) => row.chatId)).toEqual([3]);
    viewModel.setQuery('火锅');
    expect(viewModel.rows().map((row: ChatRow) => row.chatId)).toEqual([2]);
    viewModel.setQuery('');
    expect(viewModel.rows()).toHaveLength(2);
  });

  it('clears the unread badge when a chat is read', () => {
    const viewModel: ChatListViewModel = seed();
    viewModel.markRead(2, id(210));
    const rows: ChatRow[] = viewModel.rows();
    expect(rows[0].unreadCount).toBe(0);
    expect(viewModel.totalUnread).toBe(1);
  });

  it('pinned chats float above newer ones', () => {
    const viewModel: ChatListViewModel = seed();
    viewModel.apply({ kind: 'chatMeta', chatId: 3, pinned: true });
    expect(viewModel.rows().map((row: ChatRow) => row.chatId)).toEqual([3, 2]);
  });

  it('notifies observers exactly once per mutation', () => {
    const viewModel: ChatListViewModel = new ChatListViewModel();
    let calls: number = 0;
    viewModel.observe(() => {
      calls++;
    });
    viewModel.setQuery('a');
    viewModel.apply({ kind: 'newMessage', message: message(5, 10, 'hi'), chatTitle: 'Carol' });
    expect(calls).toBe(2);
  });

  it('stops notifying after dispose', () => {
    const viewModel: ChatListViewModel = new ChatListViewModel();
    let calls: number = 0;
    viewModel.observe(() => {
      calls++;
    });
    viewModel.dispose();
    viewModel.setQuery('x');
    expect(calls).toBe(0);
  });

  it('accepts a full snapshot replacement', () => {
    const viewModel: ChatListViewModel = new ChatListViewModel();
    const state: ChatState = emptyState();
    viewModel.replace(state);
    expect(viewModel.rows()).toEqual([]);
    expect(viewModel.rawState.chats).toEqual([]);
  });
});
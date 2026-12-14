/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import {
  ChatState,
  ChatSummary,
  MsgId,
  Update,
  applyUpdate,
  emptyState,
  totalUnread
} from '@harmonygram/core';

/** Flattened row rendered by the chat list. */
export interface ChatRow {
  readonly chatId: number;
  readonly title: string;
  readonly preview: string;
  readonly lastDate: number;
  readonly unreadCount: number;
  readonly pinned: boolean;
  readonly muted: boolean;
  readonly online: boolean;
}

export type ChatListListener = (viewModel: ChatListViewModel) => void;

/**
 * Chat list projection.
 *
 * The ViewModel owns no ArkUI state: it turns the immutable {@link ChatState}
 * into rows, applies search filtering, and notifies the page. That keeps every
 * ordering and filtering rule unit-testable without a device.
 */
export class ChatListViewModel {
  private state: ChatState = emptyState();
  private query: string = '';
  private listeners: ChatListListener[] = [];

  get totalUnread(): number {
    return totalUnread(this.state);
  }

  get searchQuery(): string {
    return this.query;
  }

  get rawState(): ChatState {
    return this.state;
  }

  observe(listener: ChatListListener): void {
    this.listeners.push(listener);
  }

  dispose(): void {
    this.listeners = [];
  }

  setQuery(query: string): void {
    this.query = query.trim().toLowerCase();
    this.notify();
  }

  /** Feeds one server update through the shared reducer. */
  apply(update: Update): void {
    this.state = applyUpdate(this.state, update);
    this.notify();
  }

  /** Feeds a batch in arrival order; one notification for the whole batch. */
  applyAll(updates: ReadonlyArray<Update>): void {
    let next: ChatState = this.state;
    for (const update of updates) {
      next = applyUpdate(next, update);
    }
    this.state = next;
    this.notify();
  }

  /** Replaces the whole snapshot, e.g. after `getDifference` on cold start. */
  replace(state: ChatState): void {
    this.state = state;
    this.notify();
  }

  markRead(chatId: number, maxId: MsgId): void {
    this.apply({ kind: 'readHistory', chatId: chatId, maxId: maxId });
  }

  rows(): ChatRow[] {
    const result: ChatRow[] = [];
    for (const chat of this.state.chats) {
      if (!this.matches(chat)) {
        continue;
      }
      result.push({
        chatId: chat.chatId,
        title: chat.title,
        preview: chat.lastPreview,
        lastDate: chat.lastDate,
        unreadCount: chat.unreadCount,
        pinned: chat.pinned,
        muted: chat.muted,
        online: chat.online
      });
    }
    return result;
  }

  private matches(chat: ChatSummary): boolean {
    if (this.query.length === 0) {
      return true;
    }
    return (
      chat.title.toLowerCase().includes(this.query) ||
      chat.lastPreview.toLowerCase().includes(this.query)
    );
  }

  private notify(): void {
    for (const listener of this.listeners) {
      listener(this);
    }
  }
}
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import {
  ChatMessage,
  MessageMedia,
  MsgId,
  MsgIdGenerator,
  compareMsgId,
  describeMedia,
  validateMedia
} from '@harmonygram/core';

export type SendState = 'pending' | 'sent' | 'failed';

export interface ChatItem {
  readonly message: ChatMessage;
  readonly state: SendState;
}

/** Delivery channel for outgoing messages (RPC in production, fake in tests). */
export interface SendChannel {
  deliver(message: ChatMessage): Promise<void>;
}

export type ChatListener = (viewModel: ChatViewModel) => void;

function keyOf(id: MsgId): string {
  return `${id.hi}:${id.lo}`;
}

const MAX_COMPOSER_LENGTH: number = 4096;

/**
 * Conversation state for one chat.
 *
 * Sending is optimistic but never silent: the message appears immediately as
 * `pending`, flips to `sent` on acknowledgement, and to `failed` — retryable —
 * on rejection. The message id is minted before the network call, so a retry
 * reuses it and the server can deduplicate.
 */
export class ChatViewModel {
  readonly chatId: number;
  private readonly ids: MsgIdGenerator;
  private readonly channel: SendChannel;
  private readonly now: () => number;
  private items: ChatItem[] = [];
  private listeners: ChatListener[] = [];

  constructor(chatId: number, ids: MsgIdGenerator, channel: SendChannel, now: () => number) {
    this.chatId = chatId;
    this.ids = ids;
    this.channel = channel;
    this.now = now;
  }

  get messages(): ReadonlyArray<ChatItem> {
    return this.items;
  }

  get failedCount(): number {
    let count: number = 0;
    for (const item of this.items) {
      if (item.state === 'failed') {
        count++;
      }
    }
    return count;
  }

  observe(listener: ChatListener): void {
    this.listeners.push(listener);
  }

  dispose(): void {
    this.listeners = [];
  }

  /** Seeds the page from the local cache, oldest first. */
  hydrate(messages: ReadonlyArray<ChatMessage>): void {
    const items: ChatItem[] = messages.map((message: ChatMessage): ChatItem => {
      return {
        message: message,
        state: message.outgoing ? 'sent' : 'sent'
      };
    });
    items.sort((left: ChatItem, right: ChatItem): number =>
      compareMsgId(left.message.msgId, right.message.msgId)
    );
    this.items = items;
    this.notify();
  }

  /** Appends an incoming message; duplicates are dropped by id. */
  receive(message: ChatMessage): void {
    if (this.indexOf(message.msgId) >= 0) {
      return;
    }
    this.items = this.insertSorted({ message: message, state: 'sent' });
    this.notify();
  }

  /** Applies a server edit or delete to the local copy. */
  patch(msgId: MsgId, mutate: (message: ChatMessage) => ChatMessage): void {
    const index: number = this.indexOf(msgId);
    if (index < 0) {
      return;
    }
    const current: ChatItem = this.items[index];
    const next: ChatItem = { message: mutate(current.message), state: current.state };
    const copy: ChatItem[] = this.items.slice();
    copy[index] = next;
    this.items = copy;
    this.notify();
  }

  /** Sends text. Returns the accepted item, or `null` when the input is empty. */
  async send(text: string): Promise<ChatItem | null> {
    const trimmed: string = text.trim();
    if (trimmed.length === 0 || trimmed.length > MAX_COMPOSER_LENGTH) {
      return null;
    }
    const message: ChatMessage = {
      msgId: this.ids.next(),
      chatId: this.chatId,
      senderId: 0,
      date: Math.floor(this.now() / 1000),
      text: trimmed,
      outgoing: true,
      deleted: false
    };
    const pending: ChatItem = { message: message, state: 'pending' };
    this.items = this.insertSorted(pending);
    this.notify();
    await this.deliver(pending);
    return this.itemOf(message.msgId);
  }

  /**
   * Sends an attachment.
   *
   * The descriptor is validated before the message exists, so a malformed
   * attachment fails here instead of poisoning the reducer or the local
   * database later. The text field is filled with the same one-line preview the
   * chat list shows, which keeps list rendering, search and screen readers
   * working even on a client that cannot display the media itself.
   */
  async sendMedia(media: MessageMedia): Promise<ChatItem | null> {
    validateMedia(media);
    const message: ChatMessage = {
      msgId: this.ids.next(),
      chatId: this.chatId,
      senderId: 0,
      date: Math.floor(this.now() / 1000),
      text: describeMedia(media),
      outgoing: true,
      deleted: false,
      media: media
    };
    const pending: ChatItem = { message: message, state: 'pending' };
    this.items = this.insertSorted(pending);
    this.notify();
    await this.deliver(pending);
    return this.itemOf(message.msgId);
  }

  /** Re-sends a failed message with its original id. */
  async retry(msgId: MsgId): Promise<boolean> {
    const item: ChatItem | null = this.itemOf(msgId);
    if (item === null || item.state !== 'failed') {
      return false;
    }
    const pending: ChatItem = { message: item.message, state: 'pending' };
    this.replace(pending);
    this.notify();
    await this.deliver(pending);
    const after: ChatItem | null = this.itemOf(msgId);
    return after !== null && after.state === 'sent';
  }

  private async deliver(item: ChatItem): Promise<void> {
    try {
      await this.channel.deliver(item.message);
      this.replace({ message: item.message, state: 'sent' });
    } catch (error) {
      this.replace({ message: item.message, state: 'failed' });
    }
    this.notify();
  }

  private replace(item: ChatItem): void {
    const index: number = this.indexOf(item.message.msgId);
    if (index < 0) {
      this.items = this.insertSorted(item);
      return;
    }
    const copy: ChatItem[] = this.items.slice();
    copy[index] = item;
    this.items = copy;
  }

  private insertSorted(item: ChatItem): ChatItem[] {
    const copy: ChatItem[] = this.items.slice();
    let position: number = copy.length;
    for (let i = 0; i < copy.length; i++) {
      if (compareMsgId(copy[i].message.msgId, item.message.msgId) > 0) {
        position = i;
        break;
      }
    }
    copy.splice(position, 0, item);
    return copy;
  }

  private indexOf(msgId: MsgId): number {
    for (let i = 0; i < this.items.length; i++) {
      if (keyOf(this.items[i].message.msgId) === keyOf(msgId)) {
        return i;
      }
    }
    return -1;
  }

  private itemOf(msgId: MsgId): ChatItem | null {
    const index: number = this.indexOf(msgId);
    return index < 0 ? null : this.items[index];
  }

  private notify(): void {
    for (const listener of this.listeners) {
      listener(this);
    }
  }
}
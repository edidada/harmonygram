/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { ChatMessage, ChatState, ChatSummary, MsgId } from './Types';
import { compareMsgId } from './MsgId';
import { ProtocolError } from './Bytes';
import { describeMedia } from './Media';

export interface NewMessage {
  readonly kind: 'newMessage';
  readonly message: ChatMessage;
  readonly chatTitle?: string;
}

export interface EditMessage {
  readonly kind: 'editMessage';
  readonly chatId: number;
  readonly msgId: MsgId;
  readonly text: string;
  readonly editedAt: number;
}

export interface DeleteMessages {
  readonly kind: 'deleteMessages';
  readonly chatId: number;
  readonly msgIds: ReadonlyArray<MsgId>;
}

export interface ReadHistory {
  readonly kind: 'readHistory';
  readonly chatId: number;
  /** Highest message id that has been read. */
  readonly maxId: MsgId;
}

export interface ChatMetaChanged {
  readonly kind: 'chatMeta';
  readonly chatId: number;
  readonly title?: string;
  readonly pinned?: boolean;
  readonly muted?: boolean;
  readonly online?: boolean;
}

export type Update = NewMessage | EditMessage | DeleteMessages | ReadHistory | ChatMetaChanged;

export function emptyState(): ChatState {
  return { chats: [], messages: new Map<number, ReadonlyArray<ChatMessage>>() };
}

function at(list: ReadonlyArray<ChatMessage>, index: number): ChatMessage {
  const value: ChatMessage | undefined = list[index];
  if (value === undefined) {
    throw new ProtocolError(`message index ${index} out of bounds`);
  }
  return value;
}

/** Binary insertion keyed by `msgId`; equal ids are rejected by the caller. */
function insertSorted(
  list: ReadonlyArray<ChatMessage>,
  message: ChatMessage
): ReadonlyArray<ChatMessage> {
  let low: number = 0;
  let high: number = list.length;
  while (low < high) {
    const mid: number = (low + high) >>> 1;
    if (compareMsgId(at(list, mid).msgId, message.msgId) < 0) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  const next: ChatMessage[] = [];
  for (let i = 0; i < list.length; i++) {
    if (i === low) {
      next.push(message);
    }
    next.push(at(list, i));
  }
  if (low >= list.length) {
    next.push(message);
  }
  return next;
}

function lastOf(list: ReadonlyArray<ChatMessage>): ChatMessage | undefined {
  if (list.length === 0) {
    return undefined;
  }
  return at(list, list.length - 1);
}

function previewOf(message: ChatMessage | undefined): string {
  if (message === undefined) {
    return '';
  }
  if (message.deleted) {
    return '[deleted]';
  }
  if (message.media !== undefined) {
    const caption: string = message.text;
    const label: string = describeMedia(message.media);
    return caption.length === 0 ? label : `${label} ${caption}`;
  }
  return message.text.length > 120 ? `${message.text.slice(0, 120)}…` : message.text;
}

function sortChats(chats: ReadonlyArray<ChatSummary>): ReadonlyArray<ChatSummary> {
  const copy: ChatSummary[] = chats.slice();
  copy.sort((left: ChatSummary, right: ChatSummary): number => {
    if (left.pinned !== right.pinned) {
      return left.pinned ? -1 : 1;
    }
    if (left.lastDate !== right.lastDate) {
      return right.lastDate - left.lastDate;
    }
    return right.chatId - left.chatId;
  });
  return copy;
}

function withMessages(
  state: ChatState,
  chatId: number,
  list: ReadonlyArray<ChatMessage>
): ReadonlyMap<number, ReadonlyArray<ChatMessage>> {
  const next: Map<number, ReadonlyArray<ChatMessage>> = new Map<number, ReadonlyArray<ChatMessage>>(
    state.messages
  );
  next.set(chatId, list);
  return next;
}

function findChat(state: ChatState, chatId: number): ChatSummary | undefined {
  for (let i = 0; i < state.chats.length; i++) {
    const chat: ChatSummary = state.chats[i];
    if (chat.chatId === chatId) {
      return chat;
    }
  }
  return undefined;
}

function placeChat(state: ChatState, updated: ChatSummary): ReadonlyArray<ChatSummary> {
  const next: ChatSummary[] = [];
  let replaced: boolean = false;
  for (let i = 0; i < state.chats.length; i++) {
    const chat: ChatSummary = state.chats[i];
    if (chat.chatId === updated.chatId) {
      next.push(updated);
      replaced = true;
    } else {
      next.push(chat);
    }
  }
  if (!replaced) {
    next.push(updated);
  }
  return sortChats(next);
}

function messagesFor(state: ChatState, chatId: number): ReadonlyArray<ChatMessage> {
  const list: ReadonlyArray<ChatMessage> | undefined = state.messages.get(chatId);
  if (list === undefined) {
    return [];
  }
  return list;
}

function unreadAfter(list: ReadonlyArray<ChatMessage>, maxId: MsgId): number {
  let count: number = 0;
  for (let i = 0; i < list.length; i++) {
    const message: ChatMessage = at(list, i);
    if (!message.outgoing && !message.deleted && compareMsgId(message.msgId, maxId) > 0) {
      count++;
    }
  }
  return count;
}

/**
 * Applies one server update to the immutable chat state.
 *
 * Rules that the tests pin down:
 * - messages are stored in `msgId` order regardless of arrival order;
 * - replayed message ids are ignored instead of duplicated;
 * - deleted messages stay as tombstones so the sequence index never shifts;
 * - `readHistory` recomputes the unread badge from the stored messages.
 */
export function applyUpdate(state: ChatState, update: Update): ChatState {
  switch (update.kind) {
    case 'newMessage': {
      const message: ChatMessage = update.message;
      const existing: ReadonlyArray<ChatMessage> = messagesFor(state, message.chatId);
      for (let i = 0; i < existing.length; i++) {
        if (compareMsgId(at(existing, i).msgId, message.msgId) === 0) {
          return state;
        }
      }
      const list: ReadonlyArray<ChatMessage> = insertSorted(existing, message);
      const known: ChatSummary | undefined = findChat(state, message.chatId);
      const isLatest: boolean =
        known === undefined || known.lastMessageId === undefined
          ? true
          : compareMsgId(message.msgId, known.lastMessageId) > 0;
      const base: ChatSummary =
        known === undefined
          ? {
              chatId: message.chatId,
              title: update.chatTitle === undefined ? '' : update.chatTitle,
              unreadCount: 0,
              lastDate: message.date,
              lastPreview: '',
              pinned: false,
              muted: false,
              online: false
            }
          : known;
      const unreadDelta: number = !message.outgoing && !message.deleted ? 1 : 0;
      const nextSummary: ChatSummary = {
        chatId: base.chatId,
        title: update.chatTitle === undefined ? base.title : update.chatTitle,
        unreadCount: base.unreadCount + unreadDelta,
        lastDate: isLatest ? message.date : base.lastDate,
        lastMessageId: isLatest ? message.msgId : base.lastMessageId,
        lastPreview: isLatest ? previewOf(message) : base.lastPreview,
        pinned: base.pinned,
        muted: base.muted,
        online: base.online
      };
      return {
        chats: placeChat(state, nextSummary),
        messages: withMessages(state, message.chatId, list)
      };
    }
    case 'editMessage': {
      const existing: ReadonlyArray<ChatMessage> = messagesFor(state, update.chatId);
      if (existing.length === 0) {
        return state;
      }
      const next: ChatMessage[] = [];
      let changed: boolean = false;
      for (let i = 0; i < existing.length; i++) {
        const message: ChatMessage = at(existing, i);
        if (compareMsgId(message.msgId, update.msgId) === 0) {
          next.push({
            msgId: message.msgId,
            chatId: message.chatId,
            senderId: message.senderId,
            date: message.date,
            text: update.text,
            outgoing: message.outgoing,
            editedAt: update.editedAt,
            deleted: message.deleted
          });
          changed = true;
        } else {
          next.push(message);
        }
      }
      if (!changed) {
        return state;
      }
      const chat: ChatSummary | undefined = findChat(state, update.chatId);
      const isLatest: boolean =
        chat !== undefined &&
        chat.lastMessageId !== undefined &&
        compareMsgId(chat.lastMessageId, update.msgId) === 0;
      const nextChats: ReadonlyArray<ChatSummary> =
        chat !== undefined && isLatest
          ? placeChat(state, {
              chatId: chat.chatId,
              title: chat.title,
              unreadCount: chat.unreadCount,
              lastDate: chat.lastDate,
              lastMessageId: chat.lastMessageId,
              lastPreview: previewOf(lastOf(next)),
              pinned: chat.pinned,
              muted: chat.muted,
              online: chat.online
            })
          : state.chats;
      return { chats: nextChats, messages: withMessages(state, update.chatId, next) };
    }
    case 'deleteMessages': {
      const existing: ReadonlyArray<ChatMessage> = messagesFor(state, update.chatId);
      if (existing.length === 0) {
        return state;
      }
      const targets: ReadonlyArray<MsgId> = update.msgIds;
      const next: ChatMessage[] = [];
      for (let i = 0; i < existing.length; i++) {
        const message: ChatMessage = at(existing, i);
        let hit: boolean = false;
        for (let k = 0; k < targets.length; k++) {
          const target: MsgId = targets[k];
          if (compareMsgId(message.msgId, target) === 0) {
            hit = true;
          }
        }
        next.push(
          hit
            ? {
                msgId: message.msgId,
                chatId: message.chatId,
                senderId: message.senderId,
                date: message.date,
                text: '',
                outgoing: message.outgoing,
                editedAt: message.editedAt,
                deleted: true
              }
            : message
        );
      }
      const chat: ChatSummary | undefined = findChat(state, update.chatId);
      const latest: ChatMessage | undefined = lastOf(next);
      const nextChats: ReadonlyArray<ChatSummary> =
        chat === undefined
          ? state.chats
          : placeChat(state, {
              chatId: chat.chatId,
              title: chat.title,
              unreadCount: chat.unreadCount,
              lastDate: chat.lastDate,
              lastMessageId: chat.lastMessageId,
              lastPreview: previewOf(latest),
              pinned: chat.pinned,
              muted: chat.muted,
              online: chat.online
            });
      return { chats: nextChats, messages: withMessages(state, update.chatId, next) };
    }
    case 'readHistory': {
      const chat: ChatSummary | undefined = findChat(state, update.chatId);
      if (chat === undefined) {
        return state;
      }
      const list: ReadonlyArray<ChatMessage> = messagesFor(state, update.chatId);
      const unread: number = unreadAfter(list, update.maxId);
      if (unread === chat.unreadCount) {
        return state;
      }
      return {
        chats: placeChat(state, {
          chatId: chat.chatId,
          title: chat.title,
          unreadCount: unread,
          lastDate: chat.lastDate,
          lastMessageId: chat.lastMessageId,
          lastPreview: chat.lastPreview,
          pinned: chat.pinned,
          muted: chat.muted,
          online: chat.online
        }),
        messages: state.messages
      };
    }
    case 'chatMeta': {
      const chat: ChatSummary | undefined = findChat(state, update.chatId);
      if (chat === undefined) {
        return state;
      }
      return {
        chats: placeChat(state, {
          chatId: chat.chatId,
          title: update.title === undefined ? chat.title : update.title,
          unreadCount: chat.unreadCount,
          lastDate: chat.lastDate,
          lastMessageId: chat.lastMessageId,
          lastPreview: chat.lastPreview,
          pinned: update.pinned === undefined ? chat.pinned : update.pinned,
          muted: update.muted === undefined ? chat.muted : update.muted,
          online: update.online === undefined ? chat.online : update.online
        }),
        messages: state.messages
      };
    }
    default: {
      return state;
    }
  }
}

export function reduce(state: ChatState, updates: ReadonlyArray<Update>): ChatState {
  let current: ChatState = state;
  for (let i = 0; i < updates.length; i++) {
    current = applyUpdate(current, updates[i]);
  }
  return current;
}

export function messagesOf(state: ChatState, chatId: number): ReadonlyArray<ChatMessage> {
  return messagesFor(state, chatId);
}

export function totalUnread(state: ChatState): number {
  let total: number = 0;
  for (let i = 0; i < state.chats.length; i++) {
    total += state.chats[i].unreadCount;
  }
  return total;
}
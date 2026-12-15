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
 * Domain types shared by every layer of HarmonyGram.
 *
 * This file is framework-agnostic on purpose: it is compiled both by the
 * HarmonyOS toolchain (hvigor) and by the Node.js test harness in CI, so it
 * must never import `@ohos.*` APIs.
 */

import { MessageMedia } from './Media';

/**
 * 64-bit message identifier carried as two unsigned 32-bit halves.
 *
 * `bigint` is avoided deliberately: it keeps the wire codec, the database
 * binding and the reducer portable across the ArkTS runtime and Node.js
 * without depending on the engine's BigInt support matrix.
 */
export interface MsgId {
  readonly hi: number;
  readonly lo: number;
}

/** Server side record of a chat as rendered in the chat list. */
export interface ChatSummary {
  readonly chatId: number;
  readonly title: string;
  readonly unreadCount: number;
  readonly lastDate: number;
  readonly lastMessageId?: MsgId;
  readonly lastPreview: string;
  readonly pinned: boolean;
  readonly muted: boolean;
  readonly online: boolean;
}

/** A single message inside a chat. */
export interface ChatMessage {
  readonly msgId: MsgId;
  readonly chatId: number;
  readonly senderId: number;
  readonly date: number;
  readonly text: string;
  readonly outgoing: boolean;
  readonly editedAt?: number;
  readonly deleted: boolean;
  /** Attachment descriptor when the message carries media instead of text. */
  readonly media?: MessageMedia;
}

/** Full client side conversation index. Immutable by contract. */
export interface ChatState {
  readonly chats: ReadonlyArray<ChatSummary>;
  readonly messages: ReadonlyMap<number, ReadonlyArray<ChatMessage>>;
}

/** Result of a monotonic local-state reconciliation (see {@link PtsTracker}). */
export interface LocalState {
  readonly pts: number;
  readonly qts: number;
  readonly seq: number;
  readonly date: number;
}
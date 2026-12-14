/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { relationalStore } from '@kit.ArkData';
import { ChatMessage, MsgId, Logger } from '@harmonygram/core';
import { TABLE_MESSAGES } from './Schema';

const TAG: string = 'MessageDao';
const PAGE_SIZE: number = 50;

/** Send state mirrors the UI: 0 pending, 1 sent, 2 none (incoming). */
export const SEND_STATE_PENDING: number = 0;
export const SEND_STATE_SENT: number = 1;
export const SEND_STATE_INCOMING: number = 2;

function toMessage(row: relationalStore.ValuesBucket): ChatMessage {
  const msgId: MsgId = {
    hi: row['msg_id_hi'] as number,
    lo: row['msg_id_lo'] as number
  };
  const editedAt: number = row['edited_at'] as number;
  return {
    msgId: msgId,
    chatId: row['chat_id'] as number,
    senderId: row['sender_id'] as number,
    date: row['date'] as number,
    text: row['body'] as string,
    outgoing: (row['outgoing'] as number) === 1,
    editedAt: editedAt === 0 ? undefined : editedAt,
    deleted: (row['deleted'] as number) === 1
  };
}

/**
 * Message persistence.
 *
 * Windowed reads only: the list page asks for one screen at a time so a chat
 * with 200k messages never materialises fully in memory.
 */
export class MessageDao {
  private readonly store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  async upsert(message: ChatMessage, sendState: number): Promise<void> {
    const values: relationalStore.ValuesBucket = {
      chat_id: message.chatId,
      msg_id_hi: message.msgId.hi,
      msg_id_lo: message.msgId.lo,
      sender_id: message.senderId,
      date: message.date,
      body: message.text,
      outgoing: message.outgoing ? 1 : 0,
      edited_at: message.editedAt === undefined ? 0 : message.editedAt,
      deleted: message.deleted ? 1 : 0,
      send_state: sendState
    };
    await this.store.insert(TABLE_MESSAGES, values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async latest(chatId: number, before: MsgId | null, limit: number = PAGE_SIZE): Promise<ChatMessage[]> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_MESSAGES);
    predicates.equalTo('chat_id', chatId);
    if (before !== null) {
      predicates.and();
      predicates.beginWrap();
      predicates.lessThan('msg_id_hi', before.hi);
      predicates.or();
      predicates.equalTo('msg_id_hi', before.hi);
      predicates.and();
      predicates.lessThan('msg_id_lo', before.lo);
      predicates.endWrap();
    }
    predicates.orderByDesc('msg_id_hi');
    predicates.orderByDesc('msg_id_lo');
    predicates.limitAs(limit);

    const result: relationalStore.ResultSet = await this.store.query(predicates, [
      'chat_id',
      'msg_id_hi',
      'msg_id_lo',
      'sender_id',
      'date',
      'body',
      'outgoing',
      'edited_at',
      'deleted'
    ]);
    const rows: ChatMessage[] = [];
    try {
      while (result.goToNextRow()) {
        rows.push(toMessage(result.getRow()));
      }
    } finally {
      result.close();
    }
    return rows;
  }

  async markDeleted(chatId: number, ids: MsgId[]): Promise<number> {
    let affected: number = 0;
    for (const id of ids) {
      const values: relationalStore.ValuesBucket = { deleted: 1, body: '' };
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_MESSAGES);
      predicates.equalTo('chat_id', chatId);
      predicates.and();
      predicates.equalTo('msg_id_hi', id.hi);
      predicates.and();
      predicates.equalTo('msg_id_lo', id.lo);
      affected += await this.store.update(values, predicates);
    }
    Logger.debug(TAG, `marked ${affected} message(s) deleted in chat ${chatId}`);
    return affected;
  }
}
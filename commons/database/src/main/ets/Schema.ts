/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/**
 * SQLite schema for the local cache.
 *
 * Messages are keyed by `(chat_id, msg_id_hi, msg_id_lo)` so an out-of-order
 * insert is a plain `INSERT OR REPLACE` and the primary key doubles as the
 * pagination index (`ORDER BY msg_id_hi DESC, msg_id_lo DESC`).
 */
export const SCHEMA_VERSION: number = 2;

export const TABLE_MESSAGES: string = 'messages';
export const TABLE_CHATS: string = 'chats';
export const TABLE_SYNC_STATE: string = 'sync_state';

export const CREATE_TABLES: string[] = [
  `CREATE TABLE IF NOT EXISTS ${TABLE_CHATS} (
     chat_id INTEGER PRIMARY KEY NOT NULL,
     title TEXT NOT NULL DEFAULT '',
     unread_count INTEGER NOT NULL DEFAULT 0,
     last_date INTEGER NOT NULL DEFAULT 0,
     last_msg_hi INTEGER NOT NULL DEFAULT 0,
     last_msg_lo INTEGER NOT NULL DEFAULT 0,
     last_preview TEXT NOT NULL DEFAULT '',
     pinned INTEGER NOT NULL DEFAULT 0,
     muted INTEGER NOT NULL DEFAULT 0,
     online INTEGER NOT NULL DEFAULT 0
   )`,
  `CREATE TABLE IF NOT EXISTS ${TABLE_MESSAGES} (
     chat_id INTEGER NOT NULL,
     msg_id_hi INTEGER NOT NULL,
     msg_id_lo INTEGER NOT NULL,
     sender_id INTEGER NOT NULL DEFAULT 0,
     date INTEGER NOT NULL DEFAULT 0,
     body TEXT NOT NULL DEFAULT '',
     outgoing INTEGER NOT NULL DEFAULT 0,
     edited_at INTEGER NOT NULL DEFAULT 0,
     deleted INTEGER NOT NULL DEFAULT 0,
     send_state INTEGER NOT NULL DEFAULT 2,
     PRIMARY KEY (chat_id, msg_id_hi, msg_id_lo)
   )`,
  `CREATE INDEX IF NOT EXISTS idx_messages_chat_date
     ON ${TABLE_MESSAGES} (chat_id, msg_id_hi DESC, msg_id_lo DESC)`,
  `CREATE TABLE IF NOT EXISTS ${TABLE_SYNC_STATE} (
     account_id INTEGER PRIMARY KEY NOT NULL,
     pts INTEGER NOT NULL DEFAULT 0,
     qts INTEGER NOT NULL DEFAULT 0,
     seq INTEGER NOT NULL DEFAULT 0,
     server_date INTEGER NOT NULL DEFAULT 0,
     updated_at INTEGER NOT NULL DEFAULT 0
   )`
];

/** Additive migrations; index `n` upgrades schema version `n` to `n + 1`. */
export const MIGRATIONS: string[][] = [
  // v1 -> v2: attachments. One nullable descriptor per message, flattened into
  // columns rather than a JSON blob so the file service can rewrite a single
  // field (a thumbnail id, say) without parsing every message body.
  [
    `ALTER TABLE ${TABLE_MESSAGES} ADD COLUMN media_kind INTEGER NOT NULL DEFAULT 0`,
    `ALTER TABLE ${TABLE_MESSAGES} ADD COLUMN media_file_id INTEGER NOT NULL DEFAULT 0`,
    `ALTER TABLE ${TABLE_MESSAGES} ADD COLUMN media_size INTEGER NOT NULL DEFAULT 0`,
    `ALTER TABLE ${TABLE_MESSAGES} ADD COLUMN media_mime TEXT NOT NULL DEFAULT ''`,
    `ALTER TABLE ${TABLE_MESSAGES} ADD COLUMN media_width INTEGER NOT NULL DEFAULT 0`,
    `ALTER TABLE ${TABLE_MESSAGES} ADD COLUMN media_height INTEGER NOT NULL DEFAULT 0`,
    `ALTER TABLE ${TABLE_MESSAGES} ADD COLUMN media_duration INTEGER NOT NULL DEFAULT 0`,
    `ALTER TABLE ${TABLE_MESSAGES} ADD COLUMN media_thumb_id INTEGER NOT NULL DEFAULT 0`
  ]
];

export const DROP_ALL: string[] = [
  `DROP TABLE IF EXISTS ${TABLE_MESSAGES}`,
  `DROP TABLE IF EXISTS ${TABLE_CHATS}`,
  `DROP TABLE IF EXISTS ${TABLE_SYNC_STATE}`
];
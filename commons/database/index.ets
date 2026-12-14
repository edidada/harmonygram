/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 *
 * Public surface of @harmonygram/database.
 */

export { DatabaseHelper } from './src/main/ets/DatabaseHelper';
export {
  MessageDao,
  SEND_STATE_INCOMING,
  SEND_STATE_PENDING,
  SEND_STATE_SENT
} from './src/main/ets/MessageDao';
export { CREATE_TABLES, MIGRATIONS, SCHEMA_VERSION } from './src/main/ets/Schema';
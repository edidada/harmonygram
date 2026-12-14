/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 *
 * Public surface of @harmonygram/core.
 */

export {
  ProtocolError,
  BytesWriter,
  BytesReader,
  encodeUtf8,
  decodeUtf8,
  ChatMessage,
  ChatState,
  ChatSummary,
  LocalState,
  MsgId,
  ClockSkewError,
  MSG_ID_CLOCK_WINDOW_SEC,
  MsgIdGenerator,
  compareMsgId,
  isMsgIdAfter,
  ApplyOutcome,
  ApplyReport,
  GapRange,
  PtsTracker,
  UpdatesEnvelope,
  ChatMetaChanged,
  DeleteMessages,
  EditMessage,
  NewMessage,
  ReadHistory,
  Update,
  applyUpdate,
  emptyState,
  messagesOf,
  reduce,
  totalUnread,
  LogLevel,
  LogSink,
  Logger
} from './src/main/ets/protocol';
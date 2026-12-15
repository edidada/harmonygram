/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 *
 * Public surface of @harmonygram/core.
 *
 * Kept in sync with `src/main/ets/protocol/index.ts` by hand: the HarmonyOS
 * toolchain reads this barrel, the Node harness reads `index.ts`, and an export
 * missing here only shows up in a HAP build. It had already drifted once —
 * media, contacts and crypto were reachable from tests but not from the app.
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
  MSG_ID_CLOCK_WINDOW_SEC,
  ClockSkewError,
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

export {
  MEDIA_FLAGS_ALL,
  MEDIA_FLAG_DIMENSIONS,
  MEDIA_FLAG_DURATION,
  MEDIA_FLAG_THUMBNAIL,
  MediaKind,
  MediaOptions,
  MessageMedia,
  describeMedia,
  formatBytes,
  formatDuration,
  makeMedia,
  readMedia,
  validateMedia,
  writeMedia
} from './src/main/ets/protocol';

export {
  Contact,
  ContactHit,
  ContactMatchReason,
  initialsOf,
  isSubsequence,
  normalizeSearchText,
  scoreContact,
  searchContacts
} from './src/main/ets/protocol';

export {
  ChainStep,
  MAX_SKIP,
  RatchetPrimitives,
  SECRET_VERSION,
  SecretChatSession,
  SecretEnvelope,
  SecretRole,
  advanceChain,
  deriveSessionKeys,
  readSecretEnvelope,
  writeSecretEnvelope
} from './src/main/ets/protocol';

export { Sha256, sha256Hex } from './src/main/ets/protocol';

export {
  DoubleRatchetSession,
  DhKeyPair,
  DhPrimitives,
  FullRatchetPrimitives,
  RATCHET_KEY_BYTES,
  RATCHET_MAX_SKIP,
  RATCHET_MAX_STORED_KEYS,
  RATCHET_VERSION,
  RatchetHeader,
  RatchetMessage,
  RatchetSnapshot,
  ratchetAad,
  ratchetNonce,
  readRatchetHeader,
  writeRatchetHeader
} from './src/main/ets/protocol';

export {
  DEFAULT_CHUNK_BYTES,
  DEFAULT_MAX_ATTEMPTS,
  FileChunkSink,
  FileChunkSource,
  FileDownloader,
  FileTransferError,
  FileTransport,
  FileUploader,
  TransferOptions,
  TransferProgress,
  UploadResult,
  hashSource
} from './src/main/ets/protocol';
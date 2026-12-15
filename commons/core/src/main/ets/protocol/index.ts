/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/**
 * Public surface of `@harmonygram/core`.
 *
 * Everything exported here is pure TypeScript: no `@ohos.*` import is allowed
 * in this module (enforced by `scripts/check-arkts-rules.mjs`), which is what
 * makes the logic unit-testable on a plain GitHub-hosted runner.
 */
export {
  ProtocolError,
  BytesWriter,
  BytesReader,
  encodeUtf8,
  decodeUtf8
} from './Bytes';

export { ChatMessage, ChatState, ChatSummary, LocalState, MsgId } from './Types';

export {
  MSG_ID_CLOCK_WINDOW_SEC,
  ClockSkewError,
  MsgIdGenerator,
  compareMsgId,
  isMsgIdAfter
} from './MsgId';

export { ApplyOutcome, ApplyReport, GapRange, PtsTracker, UpdatesEnvelope } from './PtsTracker';

export {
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
  totalUnread
} from './UpdateReducer';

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
} from './Media';

export {
  Contact,
  ContactHit,
  ContactMatchReason,
  initialsOf,
  isSubsequence,
  normalizeSearchText,
  scoreContact,
  searchContacts
} from '../contacts/Contacts';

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
} from '../crypto/ChainRatchet';

export { LogLevel, LogSink, Logger } from '../log/Logger';
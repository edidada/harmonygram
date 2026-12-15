/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 *
 * Public surface of @harmonygram/chat.
 */

export {
  ChatItem,
  ChatListener,
  ChatViewModel,
  SendChannel,
  SendState
} from './src/main/ets/ChatViewModel';
export { MediaUris } from './src/main/ets/MediaUris';
export { MessageComposer } from './src/main/ets/MessageComposer';
export {
  MAX_ATTACHMENT_BYTES,
  PickedFile,
  describeProblem,
  inferKind,
  inferMime,
  toMedia
} from './src/main/ets/AttachmentController';
export { MediaPicker } from './src/main/ets/MediaPicker';
export {
  SealedMessage,
  SecretChatViewModel,
  SecretListener,
  SecretState
} from './src/main/ets/SecretChatViewModel';
export { SecretBanner } from './src/main/ets/SecretBanner';
export { ChatPage } from './src/main/ets/ChatPage';
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { router } from '@kit.ArkUI';
import { ChatItem, ChatPage, ChatViewModel } from '@harmonygram/chat';
import { MsgId } from '@harmonygram/core';
import { AppRuntime } from '../runtime/AppRuntime';

class ChatPageParams {
  chatId: number = 0;
  title: string = '';
}

/** Route host for a single conversation; owns the ViewModel lifecycle. */
@Entry
@Component
struct ChatPageEntry {
  @State title: string = '';
  @State items: ChatItem[] = [];
  @State failedCount: number = 0;

  private model: ChatViewModel | null = null;

  aboutToAppear(): void {
    const params: ChatPageParams = router.getParams() as ChatPageParams;
    const runtime: AppRuntime = AppRuntime.instance();
    const model: ChatViewModel = runtime.createChatModel(params.chatId);
    this.model = model;
    this.title = params.title;
    model.observe((viewModel: ChatViewModel) => {
      this.items = viewModel.messages.slice();
      this.failedCount = viewModel.failedCount;
    });
    model.hydrate(runtime.historyOf(params.chatId));
    this.items = model.messages.slice();
  }

  aboutToDisappear(): void {
    const model: ChatViewModel | null = this.model;
    if (model !== null) {
      model.dispose();
    }
  }

  build() {
    Column() {
      ChatPage({
        title: this.title,
        items: this.items,
        failedCount: this.failedCount,
        onBack: () => {
          router.back();
        },
        onSend: (text: string) => {
          const model: ChatViewModel | null = this.model;
          if (model !== null) {
            model.send(text);
          }
        },
        onRetry: (msgId: MsgId) => {
          const model: ChatViewModel | null = this.model;
          if (model !== null) {
            model.retry(msgId);
          }
        }
      })
    }
    .width('100%')
    .height('100%')
  }
}
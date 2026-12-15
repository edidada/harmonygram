/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { router } from '@kit.ArkUI';
import { ChatItem, ChatPage, ChatViewModel, MediaPicker, MediaUris, PickedFile, SecretChatViewModel, toMedia } from '@harmonygram/chat';
import { MessageMedia, MsgId, Logger } from '@harmonygram/core';
import { AppRuntime } from '../runtime/AppRuntime';

const TAG: string = 'ChatPageEntry';
/** Demo file ids are allocated locally until the file service exists. */
const FIRST_FILE_ID: number = 1000;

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
  @State secretActive: boolean = false;
  @State secretClosed: boolean = false;
  @State secretFingerprint: string = '';
  @State attachOpen: boolean = false;

  private model: ChatViewModel | null = null;
  private secret: SecretChatViewModel | null = null;
  private nextFileId: number = FIRST_FILE_ID;
  private uris: MediaUris = new MediaUris();

  aboutToAppear(): void {
    const params: ChatPageParams = router.getParams() as ChatPageParams;
    const runtime: AppRuntime = AppRuntime.instance();
    const model: ChatViewModel = runtime.createChatModel(params.chatId);
    this.uris = runtime.mediaUris;
    const secret: SecretChatViewModel = runtime.createSecretModel(params.chatId);
    this.model = model;
    this.secret = secret;
    this.title = params.title;
    model.observe((viewModel: ChatViewModel) => {
      this.items = viewModel.messages.slice();
      this.failedCount = viewModel.failedCount;
    });
    secret.observe((viewModel: SecretChatViewModel) => {
      this.secretActive = viewModel.active;
      this.secretClosed = viewModel.currentState === 'closed';
      this.secretFingerprint = viewModel.fingerprint();
    });
    model.hydrate(runtime.historyOf(params.chatId));
    this.items = model.messages.slice();
  }

  aboutToDisappear(): void {
    const model: ChatViewModel | null = this.model;
    if (model !== null) {
      model.dispose();
    }
    const secret: SecretChatViewModel | null = this.secret;
    if (secret !== null) {
      secret.dispose();
    }
  }

  private toggleSecret(): void {
    const secret: SecretChatViewModel | null = this.secret;
    const runtime: AppRuntime = AppRuntime.instance();
    if (secret === null) {
      return;
    }
    if (secret.active) {
      secret.close();
      return;
    }
    // Demo build: no peer, so the session is established locally and labelled
    // as such in the banner. A production build calls the key-exchange service.
    runtime.startDemoSecret(secret);
  }

  private async attach(kind: number): Promise<void> {
    const model: ChatViewModel | null = this.model;
    if (model === null) {
      return;
    }
    this.attachOpen = false;
    const picked: PickedFile | null = kind === 3
      ? await MediaPicker.pickDocument()
      : await MediaPicker.pickImageOrVideo(kind === 2);
    if (picked === null) {
      return;
    }
    let media: MessageMedia | null = null;
    try {
      media = toMedia(picked, this.nextFileId);
    } catch (error) {
      const failure: Error = error as Error;
      Logger.warn(TAG, `attachment rejected: ${failure.message}`);
      return;
    }
    if (media === null) {
      return;
    }
    this.uris.put(media.fileId, picked.uri);
    this.nextFileId += 1;
    await model.sendMedia(media);
  }

  build() {
    Column() {
      ChatPage({
        uri: this.uris,
        title: this.secretActive ? `${this.title} · 加密` : this.title,
        items: this.items,
        failedCount: this.failedCount,
        secretActive: this.secretActive,
        secretClosed: this.secretClosed,
        secretFingerprint: this.secretFingerprint,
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
        },
        onAttachTap: () => {
          this.attachOpen = !this.attachOpen;
        },
        onToggleSecret: () => {
          this.toggleSecret();
        }
      })

      if (this.attachOpen) {
        Row({ space: 24 }) {
          this.attachAction('照片', 1)
          this.attachAction('视频', 2)
          this.attachAction('文件', 3)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 12, bottom: 12 })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  attachAction(label: string, kind: number) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(13)
        .fontColor('#0F1720')
      Text('选择')
        .fontSize(11)
        .fontColor('#5A6672')
    }
    .width(64)
    .height(52)
    .justifyContent(FlexAlign.Center)
    .borderRadius(8)
    .backgroundColor('#F5F6F8')
    .onClick(() => {
      this.attach(kind);
    })
  }
}
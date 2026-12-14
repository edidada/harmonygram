/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { ChatMessage, MsgId, MsgIdGenerator, Update, Logger } from '@harmonygram/core';
import { HttpTransport, RetryPolicy, RpcClient } from '@harmonygram/network';
import { AuthViewModel, PhoneAuthService } from '@harmonygram/auth';
import { ChatListViewModel } from '@harmonygram/chatlist';
import { ChatViewModel, SendChannel } from '@harmonygram/chat';

const TAG: string = 'AppRuntime';
const ENDPOINT: string = 'https://api.harmonygram.example';

/**
 * Composition root.
 *
 * One place wires transports, ViewModels and the demo channel together. The
 * sample build ships an offline echo channel so the app is runnable without a
 * server; swapping in `RpcSendChannel` is a one-line change here.
 */
export class AppRuntime {
  private static shared: AppRuntime | null = null;

  static instance(): AppRuntime {
    const current: AppRuntime | null = AppRuntime.shared;
    if (current !== null) {
      return current;
    }
    const created: AppRuntime = new AppRuntime();
    AppRuntime.shared = created;
    return created;
  }

  readonly msgIds: MsgIdGenerator = new MsgIdGenerator(() => Date.now());
  readonly listModel: ChatListViewModel = new ChatListViewModel();
  readonly authModel: AuthViewModel;
  readonly channel: SendChannel = new EchoSendChannel();

  private readonly transport: HttpTransport = new HttpTransport(ENDPOINT);
  private readonly rpc: RpcClient;
  private readonly history: Map<number, ChatMessage[]> = new Map<number, ChatMessage[]>();
  private seeded: boolean = false;

  private constructor() {
    this.rpc = new RpcClient(this.transport, this.msgIds, new RetryPolicy());
    this.authModel = new AuthViewModel(new PhoneAuthService(this.rpc));
  }

  createChatModel(chatId: number): ChatViewModel {
    return new ChatViewModel(chatId, this.msgIds, this.channel, () => Date.now());
  }

  historyOf(chatId: number): ChatMessage[] {
    const stored: ChatMessage[] | undefined = this.history.get(chatId);
    return stored === undefined ? [] : stored;
  }

  /** Seeds the offline demo conversations exactly once. */
  seedDemoData(): void {
    if (this.seeded) {
      return;
    }
    this.seeded = true;
    const now: number = Math.floor(Date.now() / 1000);
    const updates: Update[] = [
      { kind: 'newMessage', chatTitle: 'Alice', message: this.demoMessage(1, now - 5400, '下班了吗？', false) },
      { kind: 'newMessage', message: this.demoMessage(1, now - 5380, '刚到家，路上有点堵', true) },
      { kind: 'newMessage', message: this.demoMessage(1, now - 120, '明天一起看新版本发布会吧', false) },
      { kind: 'newMessage', chatTitle: 'HarmonyGram 团队', message: this.demoMessage(2, now - 8600, 'CI 全绿，0.1.0 可以打 tag 了', false) },
      { kind: 'newMessage', message: this.demoMessage(2, now - 8500, '收到，我把构建产物传到 release 页', true) },
      { kind: 'newMessage', chatTitle: 'Bob', message: this.demoMessage(3, now - 172800, '文件已经发你邮箱了', false) },
      { kind: 'chatMeta', chatId: 2, pinned: true, muted: true }
    ];
    this.listModel.applyAll(updates);
    Logger.info(TAG, `seeded ${updates.length} demo updates`);
  }

  private demoMessage(chatId: number, date: number, text: string, outgoing: boolean): ChatMessage {
    const msgId: MsgId = { hi: date, lo: 0 };
    const message: ChatMessage = {
      msgId: msgId,
      chatId: chatId,
      senderId: outgoing ? 0 : chatId + 100,
      date: date,
      text: text,
      outgoing: outgoing,
      deleted: false
    };
    const bucket: ChatMessage[] | undefined = this.history.get(chatId);
    if (bucket === undefined) {
      this.history.set(chatId, [message]);
    } else {
      bucket.push(message);
    }
    return message;
  }
}

/** Offline stand-in for the send RPC: acks after a short delay. */
class EchoSendChannel implements SendChannel {
  async deliver(message: ChatMessage): Promise<void> {
    await new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, 350);
    });
    Logger.debug('EchoSendChannel', `acked message ${message.msgId.hi}:${message.msgId.lo}`);
  }
}
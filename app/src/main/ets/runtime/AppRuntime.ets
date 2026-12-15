/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import {
  ChatMessage,
  Contact,
  MediaKind,
  MessageMedia,
  MsgId,
  MsgIdGenerator,
  Update,
  Logger,
  makeMedia
} from '@harmonygram/core';
import { HttpTransport, RetryPolicy, RpcClient } from '@harmonygram/network';
import { OhosRatchetPrimitives, randomBytes } from '@harmonygram/crypto';
import { AuthViewModel, PhoneAuthService } from '@harmonygram/auth';
import { ChatListViewModel } from '@harmonygram/chatlist';
import { ChatViewModel, MediaUris, SecretChatViewModel, SendChannel } from '@harmonygram/chat';
import { ContactsViewModel } from '@harmonygram/contacts';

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
  readonly contactsModel: ContactsViewModel = new ContactsViewModel(AppRuntime.demoDirectory());
  /** Local copies of attachments picked on this device, keyed by fileId. */
  readonly mediaUris: MediaUris = new MediaUris();
  private readonly ratchet: OhosRatchetPrimitives = new OhosRatchetPrimitives();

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

  /** Secret-chat state for one conversation; the page owns the toggle. */
  createSecretModel(chatId: number): SecretChatViewModel {
    return new SecretChatViewModel(chatId, this.ratchet);
  }

  /**
   * Starts a local session so the encryption path can be exercised without a
   * server or a second device.
   *
   * This is explicitly a demo: both chain keys come from one locally generated
   * secret, so there is no peer and no authentication. The real handshake —
   * X25519 key exchange over an out-of-band channel, salt binding both public
   * keys, fingerprint comparison — is `docs/PROTOCOL.md` § Secret chats and is
   * wired in `commons/crypto`. Shipping the demo path while pretending
   * otherwise would be the worst possible outcome, so the UI labels it.
   */
  startDemoSecret(model: SecretChatViewModel): void {
    const sessionId: number = ((model.chatId << 16) ^ (Date.now() & 0xffff)) >>> 0;
    model.begin(sessionId, randomBytes(32), randomBytes(32), 'initiator');
    Logger.warn('AppRuntime', `secret session ${sessionId} started in demo mode (no peer)`);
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
      {
        kind: 'newMessage',
        message: this.demoMessage(3, now - 172700, '截图在这', false, makeMedia(
          MediaKind.Photo,
          1001,
          184_320,
          'image/jpeg',
          { width: 1280, height: 720, thumbFileId: 1002 }
        ))
      },
      { kind: 'chatMeta', chatId: 2, pinned: true, muted: true }
    ];
    this.listModel.applyAll(updates);
    Logger.info(TAG, `seeded ${updates.length} demo updates`);
  }

  private demoMessage(
    chatId: number,
    date: number,
    text: string,
    outgoing: boolean,
    media?: MessageMedia
  ): ChatMessage {
    const msgId: MsgId = { hi: date, lo: 0 };
    const message: ChatMessage = {
      msgId: msgId,
      chatId: chatId,
      senderId: outgoing ? 0 : chatId + 100,
      date: date,
      text: text,
      outgoing: outgoing,
      deleted: false,
      media: media
    };
    const bucket: ChatMessage[] | undefined = this.history.get(chatId);
    if (bucket === undefined) {
      this.history.set(chatId, [message]);
    } else {
      bucket.push(message);
    }
    return message;
  }

  /**
   * Sample directory for the offline build.
   *
   * Real deployments replace this with the server's contact list; the ranking
   * (and therefore the order on screen) is identical either way, because it
   * lives in `@harmonygram/core`.
   */
  private static demoDirectory(): Contact[] {
    return [
      { userId: 101, displayName: 'Alice', username: 'alice', phone: '+8613800000101', lastSeen: 0 },
      { userId: 102, displayName: 'Bob', username: 'bob_dev', phone: '+8613800000102' },
      { userId: 103, displayName: '张伟', username: 'zhangwei', phone: '13900000103' },
      { userId: 104, displayName: 'Carol Wu', username: 'carol' },
      { userId: 105, displayName: 'Alicia Keys', username: 'aliciak' },
      { userId: 106, displayName: 'Dave', username: 'dave_x', phone: '+8613800000106' }
    ];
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
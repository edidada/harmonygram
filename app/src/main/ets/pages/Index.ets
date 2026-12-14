/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { router } from '@kit.ArkUI';
import { AuthStage, LoginPage } from '@harmonygram/auth';
import { ChatListPage, ChatRow } from '@harmonygram/chatlist';
import { AppRuntime } from '../runtime/AppRuntime';

/** App shell: onboarding until a session exists, then the chat list. */
@Entry
@Component
struct Index {
  @State authed: boolean = false;
  @State rows: ChatRow[] = [];
  @State totalUnread: number = 0;
  @State query: string = '';
  @State authStage: AuthStage = 'idle';
  @State authMessage: string = '';
  @State phone: string = '';

  private readonly runtime: AppRuntime = AppRuntime.instance();

  aboutToAppear(): void {
    this.runtime.listModel.observe((model) => {
      this.rows = model.rows();
      this.totalUnread = model.totalUnread;
    });
    this.runtime.authModel.observe((model) => {
      this.authStage = model.currentStage;
      this.authMessage = model.statusMessage;
      if (model.currentStage === 'authenticated') {
        this.authed = true;
        this.runtime.seedDemoData();
      }
    });
    this.rows = this.runtime.listModel.rows();
  }

  build() {
    Column() {
      if (this.authed) {
        ChatListPage({
          rows: this.rows,
          totalUnread: this.totalUnread,
          query: this.query,
          onSearch: (query: string) => {
            this.query = query;
            this.runtime.listModel.setQuery(query);
          },
          onOpenChat: (chatId: number, title: string) => {
            router.pushUrl({
              url: 'pages/ChatPage',
              params: { chatId: chatId, title: title }
            });
          }
        })
      } else {
        LoginPage({
          stage: this.authStage,
          message: this.authMessage,
          phone: this.phone,
          onPhoneChange: (phone: string) => {
            this.phone = phone;
          },
          onRequestCode: () => {
            this.runtime.authModel.requestCode(this.phone);
          },
          onSubmit: (code: string) => {
            this.runtime.authModel.submitCode(this.phone, code);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
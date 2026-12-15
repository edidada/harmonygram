/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { router } from '@kit.ArkUI';
import { AuthStage, LoginPage } from '@harmonygram/auth';
import { ChatListPage, ChatRow } from '@harmonygram/chatlist';
import { ContactSection, ContactsPage, ContactsViewModel } from '@harmonygram/contacts';
import { ContactHit } from '@harmonygram/core';
import { Theme } from '@harmonygram/ui';
import { AppRuntime } from '../runtime/AppRuntime';

/** App shell: onboarding until a session exists, then chats and contacts. */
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
  @State tab: number = 0;
  @State contactHits: ContactHit[] = [];
  @State contactSections: ContactSection[] = [];
  @State contactQuery: string = '';
  @State selectionMode: boolean = false;
  @State selectedIds: number[] = [];
  @State onlineIds: number[] = [101, 103];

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
    const contacts: ContactsViewModel = this.runtime.contactsModel;
    contacts.observe((model: ContactsViewModel) => {
      this.contactHits = model.hits.slice();
      this.contactSections = model.sections();
      this.contactQuery = model.searchQuery;
      this.selectedIds = model.selectedIds.slice();
    });
    this.rows = this.runtime.listModel.rows();
    this.contactHits = contacts.hits.slice();
    this.contactSections = contacts.sections();
  }

  private openChat(chatId: number, title: string): void {
    router.pushUrl({
      url: 'pages/ChatPage',
      params: { chatId: chatId, title: title }
    });
  }

  private titleOf(userId: number): string {
    for (const hit of this.contactHits) {
      if (hit.contact.userId === userId) {
        return hit.contact.displayName;
      }
    }
    return `用户 ${userId}`;
  }

  build() {
    Column() {
      if (this.authed) {
        Tabs({ barPosition: BarPosition.End, index: this.tab }) {
          TabContent() {
            ChatListPage({
              rows: this.rows,
              totalUnread: this.totalUnread,
              query: this.query,
              onSearch: (query: string) => {
                this.query = query;
                this.runtime.listModel.setQuery(query);
              },
              onOpenChat: (chatId: number, title: string) => {
                this.openChat(chatId, title);
              }
            })
          }
          .tabBar('聊天')

          TabContent() {
            ContactsPage({
              hits: this.contactHits,
              sections: this.contactSections,
              query: this.contactQuery,
              selectionMode: this.selectionMode,
              selectedIds: this.selectedIds,
              online: this.onlineIds,
              onQuery: (query: string) => {
                this.runtime.contactsModel.search(query);
              },
              onOpenContact: (userId: number) => {
                // In this build a contact's user id is also its 1:1 chat id.
                this.openChat(userId, this.titleOf(userId));
              },
              onToggleSelect: (userId: number) => {
                this.runtime.contactsModel.toggleSelection(userId);
              },
              onNewChat: () => {
                this.selectionMode = !this.selectionMode;
                if (!this.selectionMode) {
                  this.runtime.contactsModel.clearSelection();
                }
              }
            })
          }
          .tabBar('联系人')
        }
        .onChange((index: number) => {
          this.tab = index;
        })
        .barHeight(52)
        .layoutWeight(1)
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
    .backgroundColor(Theme.background)
  }
}
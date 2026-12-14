/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { ChatListItem, Theme, formatListTime } from '@harmonygram/ui';
import { ChatRow } from './ChatListViewModel';

/**
 * Chat list screen.
 *
 * Stateless by design: the owning page passes rows down and receives intent
 * callbacks back. Search debouncing and state live in ChatListViewModel.
 */
@Component
export struct ChatListPage {
  @Prop rows: ChatRow[] = [];
  @Prop totalUnread: number = 0;
  @Prop query: string = '';

  onSearch: (query: string) => void = () => {};
  onOpenChat: (chatId: number, title: string) => void = () => {};

  build() {
    Column() {
      Row({ space: Theme.spaceSm }) {
        Text('HarmonyGram')
          .fontSize(Theme.fontHeadline)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.textPrimary)
          .layoutWeight(1)
        if (this.totalUnread > 0) {
          Text(`${this.totalUnread} 条未读`)
            .fontSize(Theme.fontCaption)
            .fontColor(Theme.brand)
        }
      }
      .width('100%')
      .padding({ left: Theme.spaceLg, right: Theme.spaceLg, top: Theme.spaceMd, bottom: Theme.spaceSm })

      Search({ value: this.query, placeholder: '搜索会话' })
        .height(40)
        .margin({ left: Theme.spaceLg, right: Theme.spaceLg })
        .backgroundColor(Theme.surface)
        .onChange((value: string) => {
          this.onSearch(value);
        })

      if (this.rows.length === 0) {
        Column({ space: Theme.spaceSm }) {
          Text(this.query.length > 0 ? '没有匹配的会话' : '还没有会话')
            .fontSize(Theme.fontBody)
            .fontColor(Theme.textSecondary)
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(
            this.rows,
            (row: ChatRow) => {
              ListItem() {
                ChatListItem({
                  title: row.title,
                  preview: row.preview,
                  time: formatListTime(row.lastDate, Math.floor(Date.now() / 1000)),
                  unread: row.unreadCount,
                  pinned: row.pinned,
                  muted: row.muted,
                  online: row.online,
                  seed: row.chatId,
                  onOpen: () => {
                    this.onOpenChat(row.chatId, row.title);
                  }
                })
              }
            },
            (row: ChatRow) => `${row.chatId}-${row.lastDate}-${row.unreadCount}`
          )
        }
        .layoutWeight(1)
        .divider({ strokeWidth: 1, color: Theme.divider, startMargin: 76, endMargin: 0 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.background)
  }
}
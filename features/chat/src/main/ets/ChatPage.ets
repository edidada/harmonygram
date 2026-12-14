/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { MsgId } from '@harmonygram/core';
import { MessageBubble, Theme, formatBubbleTime } from '@harmonygram/ui';
import { ChatItem } from './ChatViewModel';
import { MessageComposer } from './MessageComposer';

/**
 * Conversation screen.
 *
 * Stateless: the owning page holds {@link ChatViewModel} and re-renders this
 * component with a new item array.
 */
@Component
export struct ChatPage {
  @Prop title: string = '';
  @Prop items: ChatItem[] = [];
  @Prop failedCount: number = 0;
  @Prop sending: boolean = false;

  onBack: () => void = () => {};
  onSend: (text: string) => void = () => {};
  onRetry: (msgId: MsgId) => void = () => {};

  build() {
    Column() {
      Row({ space: Theme.spaceSm }) {
        Text('‹')
          .fontSize(28)
          .fontColor(Theme.brand)
          .padding({ left: Theme.spaceMd, right: Theme.spaceSm })
          .onClick(() => {
            this.onBack();
          })
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(Theme.fontTitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.textPrimary)
          if (this.failedCount > 0) {
            Text(`${this.failedCount} 条消息未送达，点击气泡可重试`)
              .fontSize(Theme.fontCaption)
              .fontColor(Theme.danger)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .height(52)
      .backgroundColor(Theme.background)
      .border({ width: { bottom: 1 }, color: Theme.divider })

      List({ space: 2 }) {
        ForEach(
          this.items,
          (item: ChatItem) => {
            ListItem() {
              MessageBubble({
                text: item.message.text,
                time: formatBubbleTime(item.message.date),
                outgoing: item.message.outgoing,
                edited: item.message.editedAt !== undefined,
                deleted: item.message.deleted,
                pending: item.state === 'pending',
                failed: item.state === 'failed'
              })
            }
            .onClick(() => {
              if (item.state === 'failed') {
                this.onRetry(item.message.msgId);
              }
            })
          },
          (item: ChatItem) => `${item.message.msgId.hi}:${item.message.msgId.lo}:${item.state}`
        )
      }
      .layoutWeight(1)
      .padding({ top: Theme.spaceSm, bottom: Theme.spaceSm })
      .backgroundColor(Theme.background)

      MessageComposer({
        sending: this.sending,
        onSend: (text: string) => {
          this.onSend(text);
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.background)
  }
}
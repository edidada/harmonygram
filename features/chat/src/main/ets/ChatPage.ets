/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import {
  ChatMessage,
  MediaKind,
  MessageMedia,
  MsgId,
  describeMedia,
  formatBytes,
  formatDuration
} from '@harmonygram/core';
import { MessageBubble, Theme, formatBubbleTime } from '@harmonygram/ui';
import { ChatItem } from './ChatViewModel';
import { MediaUris } from './MediaUris';
import { MessageComposer } from './MessageComposer';
import { SecretBanner } from './SecretBanner';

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
  @Prop secretActive: boolean = false;
  @Prop secretClosed: boolean = false;
  @Prop secretFingerprint: string = '';

  /** Local attachment copies; the page that owns the model fills this in. */
  uri: MediaUris = new MediaUris();

  onBack: () => void = () => {};
  onSend: (text: string) => void = () => {};
  onRetry: (msgId: MsgId) => void = () => {};
  onAttachTap: () => void = () => {};
  onToggleSecret: () => void = () => {};

  /** Subtitle under a media placeholder; never invents a value it does not have. */
  private mediaLineOf(message: ChatMessage): string {
    const media: MessageMedia | undefined = message.media;
    if (media === undefined) {
      return '';
    }
    const parts: string[] = [];
    if (media.width !== undefined && media.height !== undefined) {
      parts.push(`${media.width}×${media.height}`);
    }
    if (media.durationMs !== undefined) {
      parts.push(formatDuration(media.durationMs));
    }
    parts.push(formatBytes(media.size));
    if (media.kind === MediaKind.Document) {
      parts.push(media.mime);
    }
    if (media.thumbFileId !== undefined) {
      parts.push('含缩略图');
    }
    return parts.join(' · ');
  }

  /** Caption under the media box; the auto-generated preview is not repeated. */
  private captionOf(message: ChatMessage): string {
    const media: MessageMedia | undefined = message.media;
    if (media === undefined) {
      return message.text;
    }
    return message.text === describeMedia(media) ? '' : message.text;
  }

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

      SecretBanner({
        active: this.secretActive,
        closed: this.secretClosed,
        fingerprint: this.secretFingerprint,
        onToggle: () => {
          this.onToggleSecret();
        }
      })

      List({ space: 2 }) {
        ForEach(
          this.items,
          (item: ChatItem) => {
            ListItem() {
              MessageBubble({
                text: this.captionOf(item.message),
                time: formatBubbleTime(item.message.date),
                outgoing: item.message.outgoing,
                edited: item.message.editedAt !== undefined,
                deleted: item.message.deleted,
                pending: item.state === 'pending',
                failed: item.state === 'failed',
                mediaKind: item.message.media === undefined ? 0 : item.message.media.kind,
                mediaLine: this.mediaLineOf(item.message),
                mediaUri: this.uri.uriOf(item.message.media === undefined ? undefined : item.message.media.fileId)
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
        },
        onAttachTap: () => {
          this.onAttachTap();
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.background)
  }
}
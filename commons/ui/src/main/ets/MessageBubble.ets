/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { Theme } from './Theme';

/**
 * One message bubble.
 *
 * Receives primitives rather than a domain object so the component stays a pure
 * function of its inputs and re-renders only when a visible field changes.
 */
@Component
export struct MessageBubble {
  @Prop text: string = '';
  @Prop time: string = '';
  @Prop outgoing: boolean = false;
  @Prop edited: boolean = false;
  @Prop deleted: boolean = false;
  @Prop pending: boolean = false;
  @Prop failed: boolean = false;
  /** `MessageMedia.kind` wire value: 0 none, 1 photo, 2 document, 3 voice, 4 video. */
  @Prop mediaKind: number = 0;
  /** Pre-formatted media subtitle, e.g. `1280×720 · 2.4 MB` or `0:09`. */
  @Prop mediaLine: string = '';
  /**
   * Local file uri for a photo or the poster frame of a video, when one has
   * been downloaded (or picked) on this device. Empty means "not here yet":
   * the bubble then shows the labelled box, never a broken image.
   */
  @Prop mediaUri: string = '';

  private hasThumbnail(): boolean {
    return this.mediaUri.length > 0 && (this.mediaKind === 1 || this.mediaKind === 4);
  }

  private mediaLabel(): string {
    switch (this.mediaKind) {
      case 1:
        return '照片';
      case 2:
        return '文件';
      case 3:
        return '语音';
      case 4:
        return '视频';
      default:
        return '';
    }
  }

  private isWideMedia(): boolean {
    return this.mediaKind === 1 || this.mediaKind === 4;
  }

  build() {
    Row() {
      if (this.outgoing) {
        Blank()
      }
      Column({ space: Theme.spaceXs }) {
        if (this.mediaKind > 0 && !this.deleted) {
          Column({ space: 2 }) {
            if (this.hasThumbnail()) {
              // The local copy of the file is on disk, so the bubble shows the
              // picture itself instead of a labelled box.
              Image(this.mediaUri)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Cover)
                .borderRadius(6)
            } else {
              Text(this.mediaKind === 3 ? `▶ ${this.mediaLabel()}` : this.mediaLabel())
                .fontSize(this.mediaKind === 3 ? Theme.fontBody : Theme.fontCaption)
                .fontColor(this.outgoing ? '#EAF1FF' : Theme.textSecondary)
            }
            if (this.mediaLine.length > 0 && !this.hasThumbnail()) {
              Text(this.mediaLine)
                .fontSize(Theme.fontCaption)
                .fontColor(this.outgoing ? '#C9DBFF' : Theme.textSecondary)
            }
          }
          .width(this.isWideMedia() ? 168 : '100%')
          .height(this.isWideMedia() ? 126 : 40)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .clip(true)
          .backgroundColor(this.outgoing ? '#4A90F8' : Theme.surface)
          .borderRadius(Theme.radiusMd)
        }

        if (this.mediaKind === 0 || this.text.length > 0) {
          Text(this.deleted ? '这条消息已被删除' : this.text)
            .fontSize(Theme.fontBody)
            .fontColor(this.deleted ? Theme.textSecondary : this.outgoing ? Theme.textOnBrand : Theme.textPrimary)
            .fontStyle(this.deleted ? FontStyle.Italic : FontStyle.Normal)
            .lineHeight(21)
            .textAlign(TextAlign.Start)
            .width('100%')
        }

        Row({ space: Theme.spaceXs }) {
          if (this.edited && !this.deleted) {
            Text('已编辑')
              .fontSize(Theme.fontCaption)
              .fontColor(this.outgoing ? '#D6E4FF' : Theme.textSecondary)
          }
          Text(this.time)
            .fontSize(Theme.fontCaption)
            .fontColor(this.outgoing ? '#D6E4FF' : Theme.textSecondary)
          if (this.outgoing) {
            Text(this.pending ? '…' : this.failed ? '未送达' : '已送达')
              .fontSize(Theme.fontCaption)
              .fontColor(this.failed ? '#FFD5D5' : this.outgoing ? '#D6E4FF' : Theme.textSecondary)
          }
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: Theme.spaceMd,
        right: Theme.spaceMd,
        top: Theme.spaceSm,
        bottom: Theme.spaceSm
      })
      .constraintSize({ maxWidth: '78%' })
      .backgroundColor(this.outgoing ? Theme.bubbleOutgoing : Theme.bubbleIncoming)
      .borderRadius({
        topLeft: Theme.radiusLg,
        topRight: Theme.radiusLg,
        bottomLeft: this.outgoing ? Theme.radiusLg : Theme.radiusSm,
        bottomRight: this.outgoing ? Theme.radiusSm : Theme.radiusLg
      })
      .borderWidth(this.failed ? 1 : 0)
      .borderColor(this.failed ? Theme.danger : Color.Transparent)

      if (!this.outgoing) {
        Blank()
      }
    }
    .width('100%')
    .padding({ left: Theme.spaceMd, right: Theme.spaceMd, top: 2, bottom: 2 })
  }
}
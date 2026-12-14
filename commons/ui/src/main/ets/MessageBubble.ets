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

  build() {
    Row() {
      if (this.outgoing) {
        Blank()
      }
      Column({ space: Theme.spaceXs }) {
        Text(this.deleted ? '这条消息已被删除' : this.text)
          .fontSize(Theme.fontBody)
          .fontColor(this.deleted ? Theme.textSecondary : this.outgoing ? Theme.textOnBrand : Theme.textPrimary)
          .fontStyle(this.deleted ? FontStyle.Italic : FontStyle.Normal)
          .lineHeight(21)
          .textAlign(TextAlign.Start)
          .width('100%')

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
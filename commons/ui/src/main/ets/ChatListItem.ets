/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { Theme } from './Theme';
import { Avatar } from './Avatar';
import { formatBadge } from './format/TimeFormat';

/** One row of the chat list: avatar, title, preview, timestamp and badge. */
@Component
export struct ChatListItem {
  @Prop title: string = '';
  @Prop preview: string = '';
  @Prop time: string = '';
  @Prop unread: number = 0;
  @Prop pinned: boolean = false;
  @Prop muted: boolean = false;
  @Prop online: boolean = false;
  @Prop seed: number = 0;
  onOpen: () => void = () => {};

  build() {
    Row({ space: Theme.spaceMd }) {
      Avatar({ title: this.title, seed: this.seed, diameter: 48, online: this.online })

      Column({ space: Theme.spaceXs }) {
        Row({ space: Theme.spaceSm }) {
          Text(this.title)
            .fontSize(Theme.fontTitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.time)
            .fontSize(Theme.fontCaption)
            .fontColor(Theme.textSecondary)
        }
        .width('100%')

        Row({ space: Theme.spaceSm }) {
          Text(this.preview)
            .fontSize(Theme.fontBody)
            .fontColor(this.muted ? Theme.textSecondary : Theme.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.muted) {
            Text('静音')
              .fontSize(Theme.fontCaption)
              .fontColor(Theme.textSecondary)
          }
          if (formatBadge(this.unread).length > 0) {
            Text(formatBadge(this.unread))
              .fontSize(Theme.fontCaption)
              .fontColor(Theme.textOnBrand)
              .textAlign(TextAlign.Center)
              .constraintSize({ minWidth: 20 })
              .height(20)
              .padding({ left: 6, right: 6 })
              .borderRadius(10)
              .backgroundColor(this.muted ? Theme.textSecondary : Theme.brand)
          }
        }
        .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: Theme.spaceLg, right: Theme.spaceLg, top: Theme.spaceMd, bottom: Theme.spaceMd })
    .backgroundColor(this.pinned ? Theme.brandSoft : Theme.background)
    .onClick(() => {
      this.onOpen();
    })
  }
}
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { Theme } from '@harmonygram/ui';

/**
 * Lock strip under the conversation header.
 *
 * Three states, three different colours: off (nothing is encrypted), ready
 * (green, with the fingerprint both users should compare), closed (the session
 * ended and the keys are gone). Collapsing these into one icon is the mistake
 * that lets a user keep typing into a dead session.
 */
@Component
export struct SecretBanner {
  @Prop active: boolean = false;
  @Prop closed: boolean = false;
  @Prop fingerprint: string = '';

  onToggle: () => void = () => {};

  build() {
    Row({ space: Theme.spaceSm }) {
      Text(this.active ? '锁' : this.closed ? '断' : '开')
        .fontSize(Theme.fontCaption)
        .fontColor(Theme.textOnBrand)
        .textAlign(TextAlign.Center)
        .width(18)
        .height(18)
        .borderRadius(9)
        .backgroundColor(this.active ? Theme.success : this.closed ? Theme.danger : Theme.textSecondary)

      Column({ space: 2 }) {
        Text(this.active ? '端到端加密已开启' : this.closed ? '加密会话已结束' : '当前为普通会话')
          .fontSize(Theme.fontBody)
          .fontColor(Theme.textPrimary)
        Text(
          this.active
            ? `核对指纹 ${this.fingerprint}`
            : this.closed
              ? '密钥已丢弃，重新开启需重新协商'
              : '点右侧开关与对方建立加密会话'
        )
          .fontSize(Theme.fontCaption)
          .fontColor(Theme.textSecondary)
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.active })
        .onChange((isOn: boolean) => {
          if (isOn !== this.active) {
            this.onToggle();
          }
        })
    }
    .width('100%')
    .padding({ left: Theme.spaceMd, right: Theme.spaceMd, top: Theme.spaceSm, bottom: Theme.spaceSm })
    .backgroundColor(this.active ? '#EAF7F1' : Theme.surface)
  }
}
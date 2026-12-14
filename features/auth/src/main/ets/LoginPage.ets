/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { Theme } from '@harmonygram/ui';
import { AuthStage } from './AuthApi';

/**
 * Onboarding screen.
 *
 * Presentation only: the page above owns {@link AuthViewModel} and feeds the
 * stage/message props down, which keeps ArkUI state in one place.
 */
@Component
export struct LoginPage {
  @Prop stage: AuthStage = 'idle';
  @Prop message: string = '';
  @Prop phone: string = '';

  onPhoneChange: (phone: string) => void = () => {};
  onRequestCode: () => void = () => {};
  onSubmit: (code: string) => void = () => {};

  @State code: string = '';

  build() {
    Column({ space: Theme.spaceLg }) {
      Text('HarmonyGram')
        .fontSize(Theme.fontHeadline)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.textPrimary)
      Text('使用手机号登录，登录后自动建立端到端加密会话。')
        .fontSize(Theme.fontBody)
        .fontColor(Theme.textSecondary)

      TextInput({ text: this.phone, placeholder: '手机号' })
        .type(InputType.PhoneNumber)
        .height(48)
        .maxLength(16)
        .borderRadius(Theme.radiusMd)
        .backgroundColor(Theme.surface)
        .onChange((value: string) => {
          this.onPhoneChange(value);
        })

      Row({ space: Theme.spaceSm }) {
        TextInput({ text: this.code, placeholder: '5 位验证码' })
          .type(InputType.Number)
          .height(48)
          .maxLength(5)
          .layoutWeight(1)
          .borderRadius(Theme.radiusMd)
          .backgroundColor(Theme.surface)
          .onChange((value: string) => {
            this.code = value;
          })

        Button(this.stage === 'sendingCode' ? '发送中' : '获取验证码')
          .height(48)
          .fontSize(Theme.fontBody)
          .backgroundColor(Theme.surface)
          .fontColor(Theme.brand)
          .enabled(this.stage !== 'sendingCode' && this.stage !== 'verifying')
          .onClick(() => {
            this.onRequestCode();
          })
      }
      .width('100%')

      Button(this.stage === 'verifying' ? '验证中…' : '登录')
        .width('100%')
        .height(48)
        .fontSize(Theme.fontTitle)
        .backgroundColor(Theme.brand)
        .enabled(this.stage !== 'verifying' && this.stage !== 'sendingCode')
        .onClick(() => {
          this.onSubmit(this.code);
        })

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(Theme.fontBody)
          .fontColor(this.stage === 'failed' ? Theme.danger : Theme.textSecondary)
      }

      Blank()
    }
    .width('100%')
    .height('100%')
    .padding(Theme.spaceXl)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(Theme.background)
  }
}
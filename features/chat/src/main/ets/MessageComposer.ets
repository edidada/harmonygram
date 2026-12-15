/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { Theme } from '@harmonygram/ui';

/** Bottom composer: draft state, length guard and a send action. */
@Component
export struct MessageComposer {
  @State draft: string = '';
  @Prop sending: boolean = false;
  onSend: (text: string) => void = () => {};
  /** Opens the attachment sheet; the page owns the picker and validation. */
  onAttachTap: () => void = () => {};

  build() {
    Row({ space: Theme.spaceSm }) {
      Button('+')
        .width(40)
        .height(40)
        .fontSize(20)
        .backgroundColor(Theme.surface)
        .fontColor(Theme.brand)
        .enabled(!this.sending)
        .onClick(() => {
          this.onAttachTap();
        })

      TextInput({ text: this.draft, placeholder: '输入消息' })
        .layoutWeight(1)
        .height(40)
        .maxLength(4096)
        .backgroundColor(Theme.surface)
        .borderRadius(Theme.radiusLg)
        .enterKeyType(EnterKeyType.Send)
        .onChange((value: string) => {
          this.draft = value;
        })
        .onSubmit(() => {
          this.submit();
        })

      Button('发送')
        .height(40)
        .fontSize(Theme.fontBody)
        .backgroundColor(this.draft.trim().length === 0 ? Theme.surface : Theme.brand)
        .fontColor(this.draft.trim().length === 0 ? Theme.textSecondary : Theme.textOnBrand)
        .enabled(this.draft.trim().length > 0 && !this.sending)
        .onClick(() => {
          this.submit();
        })
    }
    .width('100%')
    .padding({ left: Theme.spaceMd, right: Theme.spaceMd, top: Theme.spaceSm, bottom: Theme.spaceSm })
    .backgroundColor(Theme.background)
    .border({ width: { top: 1 }, color: Theme.divider })
  }

  private submit(): void {
    const text: string = this.draft.trim();
    if (text.length === 0) {
      return;
    }
    this.draft = '';
    this.onSend(text);
  }
}
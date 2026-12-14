/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { Theme, avatarColorFor } from './Theme';
import { initialsOf } from './format/TimeFormat';

/** Circular initials avatar with an optional presence dot. */
@Component
export struct Avatar {
  @Prop title: string = '';
  @Prop seed: number = 0;
  @Prop size: number = 44;
  @Prop online: boolean = false;

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Text(initialsOf(this.title))
        .fontSize(this.size * 0.36)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.textOnBrand)
        .textAlign(TextAlign.Center)
        .width(this.size)
        .height(this.size)
        .borderRadius(this.size / 2)
        .backgroundColor(avatarColorFor(this.seed))

      if (this.online) {
        Circle()
          .width(this.size * 0.26)
          .height(this.size * 0.26)
          .fill(Theme.success)
          .stroke(Theme.background)
          .strokeWidth(2)
      }
    }
    .width(this.size)
    .height(this.size)
  }
}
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
  @Prop diameter: number = 44;
  @Prop online: boolean = false;

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Text(initialsOf(this.title))
        .fontSize(this.diameter * 0.36)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.textOnBrand)
        .textAlign(TextAlign.Center)
        .width(this.diameter)
        .height(this.diameter)
        .borderRadius(this.diameter / 2)
        .backgroundColor(avatarColorFor(this.seed))

      if (this.online) {
        Circle()
          .width(this.diameter * 0.26)
          .height(this.diameter * 0.26)
          .fill(Theme.success)
          .stroke(Theme.background)
          .strokeWidth(2)
      }
    }
    .width(this.diameter)
    .height(this.diameter)
  }
}
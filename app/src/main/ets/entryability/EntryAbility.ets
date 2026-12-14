/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Logger, LogLevel } from '@harmonygram/core';

const DOMAIN: number = 0x0000;
const TAG: string = 'HarmonyGram';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    Logger.install((level: LogLevel, tag: string, message: string) => {
      if (level === 'debug') {
        hilog.debug(DOMAIN, tag, '%{public}s', message);
      } else if (level === 'info') {
        hilog.info(DOMAIN, tag, '%{public}s', message);
      } else if (level === 'warn') {
        hilog.warn(DOMAIN, tag, '%{public}s', message);
      } else {
        hilog.error(DOMAIN, tag, '%{public}s', message);
      }
    }, 'debug');
    Logger.info(TAG, 'ability created');
  }

  onDestroy(): void {
    Logger.info(TAG, 'ability destroyed');
    Logger.uninstall();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (error) => {
      if (error.code) {
        Logger.error(TAG, `failed to load content: ${error.code}`);
        return;
      }
      Logger.info(TAG, 'content loaded');
    });
  }

  onWindowStageDestroy(): void {
    Logger.info(TAG, 'window stage destroyed');
  }

  onForeground(): void {
    Logger.info(TAG, 'foreground');
  }

  onBackground(): void {
    Logger.info(TAG, 'background');
  }
}
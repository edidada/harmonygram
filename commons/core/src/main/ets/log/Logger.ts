/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/**
 * Logging facade.
 *
 * The core module is not allowed to import `@ohos.hilog` (it must stay runnable
 * under plain Node.js for the CI test suite), so the platform sink is injected
 * once during ability startup via {@link Logger.install}.
 */
export type LogLevel = 'debug' | 'info' | 'warn' | 'error';

export type LogSink = (level: LogLevel, tag: string, message: string) => void;

export class Logger {
  private static sink: LogSink | null = null;
  private static minimum: LogLevel = 'info';

  static install(sink: LogSink, minimum: LogLevel = 'info'): void {
    Logger.sink = sink;
    Logger.minimum = minimum;
  }

  static uninstall(): void {
    Logger.sink = null;
  }

  static debug(tag: string, message: string): void {
    Logger.write('debug', tag, message);
  }

  static info(tag: string, message: string): void {
    Logger.write('info', tag, message);
  }

  static warn(tag: string, message: string): void {
    Logger.write('warn', tag, message);
  }

  static error(tag: string, message: string): void {
    Logger.write('error', tag, message);
  }

  private static write(level: LogLevel, tag: string, message: string): void {
    const sink: LogSink | null = Logger.sink;
    if (sink === null) {
      return;
    }
    if (Logger.rank(level) < Logger.rank(Logger.minimum)) {
      return;
    }
    sink(level, tag, message);
  }

  private static rank(level: LogLevel): number {
    if (level === 'debug') {
      return 10;
    }
    if (level === 'info') {
      return 20;
    }
    if (level === 'warn') {
      return 30;
    }
    return 40;
  }
}
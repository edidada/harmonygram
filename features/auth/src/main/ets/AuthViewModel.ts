/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { AuthApi, AuthStage, SessionInfo, isValidCode, isValidPhone } from './AuthApi';

export type AuthListener = (viewModel: AuthViewModel) => void;

/**
 * Onboarding state machine.
 *
 * All transitions are explicit and every failure lands in `failed` with a
 * user-readable message: the page never has to guess whether a spinner should
 * still be visible.
 */
export class AuthViewModel {
  private readonly api: AuthApi;
  private stage: AuthStage = 'idle';
  private message: string = '';
  private session: SessionInfo | null = null;
  private listeners: AuthListener[] = [];

  constructor(api: AuthApi) {
    this.api = api;
  }

  get currentStage(): AuthStage {
    return this.stage;
  }

  get statusMessage(): string {
    return this.message;
  }

  get currentSession(): SessionInfo | null {
    return this.session;
  }

  get isBusy(): boolean {
    return this.stage === 'sendingCode' || this.stage === 'verifying';
  }

  observe(listener: AuthListener): void {
    this.listeners.push(listener);
  }

  dispose(): void {
    this.listeners = [];
  }

  async requestCode(phone: string): Promise<void> {
    if (!isValidPhone(phone)) {
      this.fail('请输入有效的手机号');
      return;
    }
    if (this.isBusy) {
      return;
    }
    this.transition('sendingCode', '正在发送验证码');
    try {
      await this.api.sendCode(phone.trim());
      this.transition('codeSent', '验证码已发送');
    } catch (error) {
      this.fail(`验证码发送失败：${messageOf(error)}`);
    }
  }

  async submitCode(phone: string, code: string): Promise<SessionInfo | null> {
    if (!isValidPhone(phone)) {
      this.fail('请输入有效的手机号');
      return null;
    }
    if (!isValidCode(code)) {
      this.fail('请输入 5 位数字验证码');
      return null;
    }
    if (this.isBusy) {
      return null;
    }
    this.transition('verifying', '正在验证');
    try {
      const session: SessionInfo = await this.api.verifyCode(phone.trim(), code.trim());
      this.session = session;
      this.transition('authenticated', '登录成功');
      return session;
    } catch (error) {
      this.fail(`验证失败：${messageOf(error)}`);
      return null;
    }
  }

  reset(): void {
    this.session = null;
    this.transition('idle', '');
  }

  private transition(stage: AuthStage, message: string): void {
    this.stage = stage;
    this.message = message;
    this.notify();
  }

  private fail(message: string): void {
    this.transition('failed', message);
  }

  private notify(): void {
    for (const listener of this.listeners) {
      listener(this);
    }
  }
}

function messageOf(error: unknown): string {
  if (error instanceof Error) {
    return error.message;
  }
  return String(error);
}
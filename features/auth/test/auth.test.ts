/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { AuthViewModel } from '../src/main/ets/AuthViewModel';
import { AuthApi, SessionInfo, isValidCode, isValidPhone } from '../src/main/ets/AuthApi';

class FakeAuthApi implements AuthApi {
  sentTo: string[] = [];
  failSend: boolean = false;
  failVerify: boolean = false;

  async sendCode(phone: string): Promise<void> {
    this.sentTo.push(phone);
    if (this.failSend) {
      throw new Error('rate limited');
    }
  }

  async verifyCode(phone: string, code: string): Promise<SessionInfo> {
    if (this.failVerify) {
      throw new Error('code expired');
    }
    return { userId: phone.length + code.length, token: 'session-token' };
  }
}

describe('auth validators', () => {
  it('accepts local and international numbers', () => {
    expect(isValidPhone('13800138000')).toBe(true);
    expect(isValidPhone('+8613800138000')).toBe(true);
  });

  it('rejects malformed numbers', () => {
    expect(isValidPhone('123')).toBe(false);
    expect(isValidPhone('1380013800012345678')).toBe(false);
    expect(isValidPhone('1380013800a')).toBe(false);
  });

  it('requires exactly five digits for the code', () => {
    expect(isValidCode('12345')).toBe(true);
    expect(isValidCode('1234')).toBe(false);
    expect(isValidCode('123456')).toBe(false);
    expect(isValidCode('1234a')).toBe(false);
  });
});

describe('AuthViewModel', () => {
  it('moves idle -> sendingCode -> codeSent', async () => {
    const api: FakeAuthApi = new FakeAuthApi();
    const viewModel: AuthViewModel = new AuthViewModel(api);
    const stages: string[] = [];
    viewModel.observe((vm: AuthViewModel) => stages.push(vm.currentStage));

    await viewModel.requestCode('13800138000');

    expect(stages).toEqual(['sendingCode', 'codeSent']);
    expect(api.sentTo).toEqual(['13800138000']);
    expect(viewModel.statusMessage).toBe('验证码已发送');
  });

  it('never calls the API for an invalid phone', async () => {
    const api: FakeAuthApi = new FakeAuthApi();
    const viewModel: AuthViewModel = new AuthViewModel(api);
    await viewModel.requestCode('42');
    expect(api.sentTo).toEqual([]);
    expect(viewModel.currentStage).toBe('failed');
    expect(viewModel.statusMessage).toBe('请输入有效的手机号');
  });

  it('surfaces a send failure with the transport message', async () => {
    const api: FakeAuthApi = new FakeAuthApi();
    api.failSend = true;
    const viewModel: AuthViewModel = new AuthViewModel(api);
    await viewModel.requestCode('13800138000');
    expect(viewModel.currentStage).toBe('failed');
    expect(viewModel.statusMessage).toContain('rate limited');
  });

  it('stores the session on success', async () => {
    const api: FakeAuthApi = new FakeAuthApi();
    const viewModel: AuthViewModel = new AuthViewModel(api);
    const session: SessionInfo | null = await viewModel.submitCode('13800138000', '12345');
    expect(session).not.toBeNull();
    expect(viewModel.currentStage).toBe('authenticated');
    expect(viewModel.currentSession?.token).toBe('session-token');
  });

  it('rejects a short code before hitting the API', async () => {
    const api: FakeAuthApi = new FakeAuthApi();
    const viewModel: AuthViewModel = new AuthViewModel(api);
    const session: SessionInfo | null = await viewModel.submitCode('13800138000', '12');
    expect(session).toBeNull();
    expect(viewModel.statusMessage).toBe('请输入 5 位数字验证码');
  });

  it('surfaces a verification failure', async () => {
    const api: FakeAuthApi = new FakeAuthApi();
    api.failVerify = true;
    const viewModel: AuthViewModel = new AuthViewModel(api);
    const session: SessionInfo | null = await viewModel.submitCode('13800138000', '12345');
    expect(session).toBeNull();
    expect(viewModel.currentStage).toBe('failed');
    expect(viewModel.statusMessage).toContain('code expired');
  });

  it('resets back to idle', async () => {
    const viewModel: AuthViewModel = new AuthViewModel(new FakeAuthApi());
    await viewModel.submitCode('13800138000', '12345');
    viewModel.reset();
    expect(viewModel.currentStage).toBe('idle');
    expect(viewModel.currentSession).toBeNull();
  });
});
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { BytesReader, BytesWriter } from '@harmonygram/core';
import { RpcClient, RpcReply } from '@harmonygram/network';
import { AuthApi, SessionInfo } from './AuthApi';

/** {@link AuthApi} over the binary RPC channel. */
export class PhoneAuthService implements AuthApi {
  private readonly rpc: RpcClient;

  constructor(rpc: RpcClient) {
    this.rpc = rpc;
  }

  async sendCode(phone: string): Promise<void> {
    const payload: Uint8Array = new BytesWriter().string(phone).toUint8Array();
    await this.rpc.invoke({ method: 'auth.sendCode', payload: payload });
  }

  async verifyCode(phone: string, code: string): Promise<SessionInfo> {
    const payload: Uint8Array = new BytesWriter().string(phone).string(code).toUint8Array();
    const reply: RpcReply = await this.rpc.invoke({ method: 'auth.signIn', payload: payload });
    const reader: BytesReader = new BytesReader(reply.payload);
    return {
      userId: reader.i32(),
      token: reader.string()
    };
  }
}
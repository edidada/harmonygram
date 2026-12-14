/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

export interface SessionInfo {
  readonly userId: number;
  readonly token: string;
}

/** Server-side onboarding calls, abstracted so the ViewModel stays testable. */
export interface AuthApi {
  sendCode(phone: string): Promise<void>;
  verifyCode(phone: string, code: string): Promise<SessionInfo>;
}

export type AuthStage =
  | 'idle'
  | 'sendingCode'
  | 'codeSent'
  | 'verifying'
  | 'authenticated'
  | 'failed';

const PHONE_PATTERN: RegExp = /^\+?\d{6,15}$/;
const CODE_LENGTH: number = 5;

export function isValidPhone(phone: string): boolean {
  return PHONE_PATTERN.test(phone.trim());
}

export function isValidCode(code: string): boolean {
  return code.trim().length === CODE_LENGTH && /^\d+$/.test(code.trim());
}
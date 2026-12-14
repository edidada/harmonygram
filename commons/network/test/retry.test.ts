/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { RetryPolicy } from '../src/main/ets/policy/RetryPolicy';
import { TransportError, isRetryableStatus } from '../src/main/ets/Transport';

const half = (): number => 0.5;

describe('RetryPolicy', () => {
  it('grows the delay exponentially from the configured base', () => {
    const policy: RetryPolicy = new RetryPolicy(5, 400, 8000, 0);
    expect(policy.delayFor(1, half)).toBe(400);
    expect(policy.delayFor(2, half)).toBe(800);
    expect(policy.delayFor(3, half)).toBe(1600);
  });

  it('caps the delay at maxDelayMs', () => {
    const policy: RetryPolicy = new RetryPolicy(10, 400, 3000, 0);
    expect(policy.delayFor(8, half)).toBe(3000);
  });

  it('keeps jitter inside the configured band', () => {
    const policy: RetryPolicy = new RetryPolicy(4, 1000, 10000, 0.2);
    expect(policy.delayFor(1, () => 0)).toBe(800);
    expect(policy.delayFor(1, () => 1)).toBe(1200);
    expect(policy.delayFor(1, () => 0.5)).toBe(1000);
  });

  it('never returns a negative delay', () => {
    const policy: RetryPolicy = new RetryPolicy(3, 10, 10, 1);
    expect(policy.delayFor(1, () => 0)).toBe(0);
  });

  it('reports when attempts are exhausted', () => {
    const policy: RetryPolicy = new RetryPolicy(3, 100, 1000, 0);
    expect(policy.hasAttemptsLeft(1)).toBe(true);
    expect(policy.hasAttemptsLeft(2)).toBe(true);
    expect(policy.hasAttemptsLeft(3)).toBe(false);
  });

  it('rejects invalid configuration', () => {
    expect(() => new RetryPolicy(0)).toThrow(/maxAttempts/);
    expect(() => new RetryPolicy(3, 0)).toThrow(/backoff window/);
    expect(() => new RetryPolicy(3, 500, 100)).toThrow(/backoff window/);
    expect(() => new RetryPolicy(3, 100, 1000, 1.5)).toThrow(/jitterRatio/);
  });

  it('rejects a non-positive attempt index', () => {
    expect(() => new RetryPolicy().delayFor(0, half)).toThrow(/attempt/);
  });
});

describe('TransportError', () => {
  it('keeps the retryable flag and status code', () => {
    const error: TransportError = new TransportError('boom', true, 503);
    expect(error.retryable).toBe(true);
    expect(error.statusCode).toBe(503);
    expect(error.name).toBe('TransportError');
  });

  it('classifies only transient HTTP statuses as retryable', () => {
    expect(isRetryableStatus(429)).toBe(true);
    expect(isRetryableStatus(503)).toBe(true);
    expect(isRetryableStatus(408)).toBe(true);
    expect(isRetryableStatus(400)).toBe(false);
    expect(isRetryableStatus(401)).toBe(false);
    expect(isRetryableStatus(200)).toBe(false);
  });
});
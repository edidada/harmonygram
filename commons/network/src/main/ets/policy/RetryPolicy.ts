/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/**
 * Exponential backoff with full-range jitter.
 *
 * Kept dependency-free and clock-free so the policy itself is unit-tested in
 * CI: `delayFor` takes the random source as an argument instead of calling
 * `Math.random()` internally.
 */
export class RetryPolicy {
  readonly maxAttempts: number;
  readonly baseDelayMs: number;
  readonly maxDelayMs: number;
  readonly jitterRatio: number;

  constructor(maxAttempts: number = 3, baseDelayMs: number = 400, maxDelayMs: number = 8000, jitterRatio: number = 0.2) {
    if (maxAttempts < 1) {
      throw new Error('maxAttempts must be >= 1');
    }
    if (baseDelayMs <= 0 || maxDelayMs < baseDelayMs) {
      throw new Error('invalid backoff window');
    }
    if (jitterRatio < 0 || jitterRatio > 1) {
      throw new Error('jitterRatio must be within [0, 1]');
    }
    this.maxAttempts = maxAttempts;
    this.baseDelayMs = baseDelayMs;
    this.maxDelayMs = maxDelayMs;
    this.jitterRatio = jitterRatio;
  }

  /** `attempt` is 1-based: the delay before the first retry is `baseDelayMs`. */
  delayFor(attempt: number, random: () => number): number {
    if (attempt < 1) {
      throw new Error('attempt must be >= 1');
    }
    const exponential: number = this.baseDelayMs * Math.pow(2, attempt - 1);
    const capped: number = Math.min(exponential, this.maxDelayMs);
    const spread: number = capped * this.jitterRatio;
    const offset: number = (random() * 2 - 1) * spread;
    return Math.max(0, Math.round(capped + offset));
  }

  /** True when another attempt is still allowed. */
  hasAttemptsLeft(attempt: number): boolean {
    return attempt < this.maxAttempts;
  }
}
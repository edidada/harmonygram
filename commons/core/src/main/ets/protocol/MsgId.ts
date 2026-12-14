/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { MsgId } from './Types';
import { ProtocolError } from './Bytes';

/** Maximum tolerated difference between the device clock and a peer/peer-server id. */
export const MSG_ID_CLOCK_WINDOW_SEC: number = 300;

/** Client identifiers must be multiples of 4, leaving the low bits free for routing flags. */
const CLIENT_ID_ALIGNMENT: number = 4;

/** Highest counter that still fits the low 32-bit half after alignment. */
const MAX_COUNTER_PER_SECOND: number = Math.floor(0xffffffff / CLIENT_ID_ALIGNMENT);

export class ClockSkewError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ClockSkewError';
  }
}

/** Unsigned 32-bit aware comparison of two halves. */
function cmpU32(a: number, b: number): number {
  const left: number = a >>> 0;
  const right: number = b >>> 0;
  if (left === right) {
    return 0;
  }
  return left < right ? -1 : 1;
}

/** Total order over 64-bit ids: `-1` when `a < b`, `0` when equal, `1` when `a > b`. */
export function compareMsgId(a: MsgId, b: MsgId): number {
  const high: number = cmpU32(a.hi, b.hi);
  if (high !== 0) {
    return high;
  }
  return cmpU32(a.lo, b.lo);
}

export function isMsgIdAfter(candidate: MsgId, pivot: MsgId): boolean {
  return compareMsgId(candidate, pivot) > 0;
}

function secOf(id: MsgId): number {
  return id.hi >>> 0;
}

/**
 * Generates strictly increasing client message ids.
 *
 * Layout (mirrors the design that made Telegram's MTProto msg_id workable):
 * `hi` = seconds since the Unix epoch, `lo` = per-second counter * 4.
 * Ids are therefore monotonic, unique per device, and cheap to index in SQLite.
 */
export class MsgIdGenerator {
  private readonly nowMs: () => number;
  private lastHi: number = 0;
  private counter: number = 0;
  /** Learned `server - local` offset in seconds; keeps ids valid on skewed devices. */
  private offsetSec: number = 0;

  constructor(nowMs: () => number) {
    this.nowMs = nowMs;
  }

  private serverNowSec(): number {
    return Math.floor(this.nowMs() / 1000) + this.offsetSec;
  }

  next(): MsgId {
    const seconds: number = this.serverNowSec();
    if (seconds < this.lastHi) {
      throw new ClockSkewError(
        `clock moved backwards by ${this.lastHi - seconds}s; refusing to mint a non-monotonic id`
      );
    }
    if (seconds === this.lastHi) {
      this.counter++;
    } else {
      this.lastHi = seconds;
      this.counter = 0;
    }
    if (this.counter > MAX_COUNTER_PER_SECOND) {
      throw new ProtocolError('msg_id counter exhausted within one second');
    }
    return { hi: this.lastHi >>> 0, lo: (this.counter * CLIENT_ID_ALIGNMENT) >>> 0 };
  }

  /**
   * Folds an id observed from the network into the generator so that locally
   * minted ids stay above anything already accepted by the server.
   */
  observe(id: MsgId): void {
    const localSec: number = Math.floor(this.nowMs() / 1000);
    const skew: number = Math.abs(secOf(id) - localSec);
    if (skew > MSG_ID_CLOCK_WINDOW_SEC) {
      throw new ClockSkewError(
        `peer msg_id is ${skew}s away from the local clock (limit ${MSG_ID_CLOCK_WINDOW_SEC}s)`
      );
    }
    this.offsetSec = (id.hi >>> 0) - localSec;
    const observedHi: number = id.hi >>> 0;
    if (observedHi > this.lastHi) {
      this.lastHi = observedHi;
      this.counter = Math.floor((id.lo >>> 0) / CLIENT_ID_ALIGNMENT);
      return;
    }
    if (observedHi === this.lastHi) {
      const observedCounter: number = Math.floor((id.lo >>> 0) / CLIENT_ID_ALIGNMENT);
      if (observedCounter > this.counter) {
        this.counter = observedCounter;
      }
    }
  }
}
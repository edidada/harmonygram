/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import {
  ClockSkewError,
  MsgIdGenerator,
  compareMsgId,
  isMsgIdAfter
} from '../src/main/ets/protocol/MsgId';
import { MsgId } from '../src/main/ets/protocol/Types';

const T0: number = 1_800_000_000_000; // fixed epoch for deterministic tests



describe('MsgIdGenerator', () => {
  it('mints ids aligned to 4', () => {
    let clock: number = T0;
    const generator: MsgIdGenerator = new MsgIdGenerator(() => clock);
    for (let i = 0; i < 10; i++) {
      const id: MsgId = generator.next();
      expect(id.lo % 4).toBe(0);
      expect(id.hi).toBe(Math.floor(clock / 1000));
    }
  });

  it('is strictly increasing within the same second and across seconds', () => {
    let clock: number = T0;
    const generator: MsgIdGenerator = new MsgIdGenerator(() => clock);
    let previous: MsgId = generator.next();
    for (let i = 0; i < 500; i++) {
      if (i % 50 === 0) {
        clock += 1000;
      }
      const next: MsgId = generator.next();
      expect(isMsgIdAfter(next, previous)).toBe(true);
      previous = next;
    }
  });

  it('never repeats an id for 5000 calls inside one second', () => {
    const clock: number = T0;
    const generator: MsgIdGenerator = new MsgIdGenerator(() => clock);
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < 5000; i++) {
      const id: MsgId = generator.next();
      seen.add(`${id.hi}:${id.lo}`);
    }
    expect(seen.size).toBe(5000);
  });

  it('throws ClockSkewError when the wall clock moves backwards', () => {
    let clock: number = T0;
    const generator: MsgIdGenerator = new MsgIdGenerator(() => clock);
    generator.next();
    clock -= 5000;
    expect(() => generator.next()).toThrow(ClockSkewError);
  });

  it('keeps local ids above an observed server id', () => {
    const clock: number = T0;
    const generator: MsgIdGenerator = new MsgIdGenerator(() => clock);
    const remote: MsgId = { hi: Math.floor(T0 / 1000) + 10, lo: 999 * 4 };
    generator.observe(remote);
    expect(isMsgIdAfter(generator.next(), remote)).toBe(true);
  });

  it('rejects an observed id outside the clock window', () => {
    const clock: number = T0;
    const generator: MsgIdGenerator = new MsgIdGenerator(() => clock);
    expect(() => generator.observe({ hi: Math.floor(T0 / 1000) + 3600, lo: 0 })).toThrow(
      ClockSkewError
    );
  });
});

describe('compareMsgId', () => {
  it('orders by high half first', () => {
    expect(compareMsgId({ hi: 1, lo: 0xffffffff }, { hi: 2, lo: 0 })).toBe(-1);
  });

  it('compares the low half as unsigned', () => {
    expect(compareMsgId({ hi: 1, lo: 1 }, { hi: 1, lo: 0xffffffff })).toBe(-1);
    expect(compareMsgId({ hi: 1, lo: 0xffffffff }, { hi: 1, lo: 1 })).toBe(1);
  });

  it('treats identical halves as equal', () => {
    expect(compareMsgId({ hi: 7, lo: 8 }, { hi: 7, lo: 8 })).toBe(0);
  });

  it('orders 0xffffffff hi as greater than 0 (unsigned)', () => {
    expect(compareMsgId({ hi: 0xffffffff, lo: 0 }, { hi: 0, lo: 0 })).toBe(1);
  });
});
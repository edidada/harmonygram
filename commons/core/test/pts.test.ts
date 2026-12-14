/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { ApplyReport, PtsTracker, UpdatesEnvelope } from '../src/main/ets/protocol/PtsTracker';

function envelope(seq: number, pts: number, ptsCount: number, qts: number = 0): UpdatesEnvelope {
  return { seq: seq, pts: pts, ptsCount: ptsCount, qts: qts, date: 1_800_000_000 + seq };
}

describe('PtsTracker', () => {
  it('applies an in-order envelope and advances pts and seq', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 0, seq: 5, date: 0 });
    const report: ApplyReport = tracker.apply(envelope(6, 103, 3));
    expect(report.outcome).toBe('applied');
    expect(report.state.pts).toBe(103);
    expect(report.state.seq).toBe(6);
    expect(report.gap).toBeUndefined();
  });

  it('ignores a replayed envelope without touching the state', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 0, seq: 5, date: 0 });
    tracker.apply(envelope(6, 103, 3));
    const replay: ApplyReport = tracker.apply(envelope(6, 103, 3));
    expect(replay.outcome).toBe('duplicate');
    expect(replay.state.pts).toBe(103);
  });

  it('trims overlapping batches instead of double counting', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 0, seq: 5, date: 0 });
    tracker.apply(envelope(6, 103, 3));
    const overlap: ApplyReport = tracker.apply(envelope(7, 104, 5));
    expect(overlap.outcome).toBe('duplicate');
    expect(overlap.state.pts).toBe(103);
  });

  it('reports the exact pts gap that must be re-fetched', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 0, seq: 5, date: 0 });
    const report: ApplyReport = tracker.apply(envelope(6, 110, 3));
    expect(report.outcome).toBe('pts-gap');
    expect(report.gap).toEqual({ from: 101, to: 107 });
    expect(tracker.state.pts).toBe(100);
  });

  it('reports a seq gap when the container order breaks', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 0, seq: 5, date: 0 });
    const report: ApplyReport = tracker.apply(envelope(9, 101, 1));
    expect(report.outcome).toBe('seq-gap');
    expect(report.gap).toEqual({ from: 6, to: 8 });
  });

  it('treats seq 0 and 1 as contentless and keeps the sequence', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 0, seq: 5, date: 0 });
    const report: ApplyReport = tracker.apply(envelope(0, 101, 1));
    expect(report.outcome).toBe('applied');
    expect(report.state.pts).toBe(101);
    expect(report.state.seq).toBe(5);
  });

  it('advances qts for pts-neutral secret updates', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 10, seq: 5, date: 0 });
    const report: ApplyReport = tracker.apply(envelope(1, 100, 0, 12));
    expect(report.outcome).toBe('applied');
    expect(report.state.qts).toBe(12);
    expect(report.state.pts).toBe(100);
  });

  it('keeps the server date monotonic', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 0, seq: 5, date: 2_000_000_000 });
    const report: ApplyReport = tracker.apply({
      seq: 6,
      pts: 101,
      ptsCount: 1,
      qts: 0,
      date: 1_900_000_000
    });
    expect(report.state.date).toBe(2_000_000_000);
  });

  it('rejects a negative initial state', () => {
    expect(() => new PtsTracker({ pts: -1, qts: 0, seq: 0, date: 0 })).toThrow(/non-negative/);
  });

  it('supports a hard reset after getDifference', () => {
    const tracker: PtsTracker = new PtsTracker({ pts: 100, qts: 0, seq: 5, date: 0 });
    tracker.reset({ pts: 500, qts: 0, seq: 42, date: 1_800_000_500 });
    expect(tracker.state.pts).toBe(500);
    expect(tracker.apply(envelope(43, 501, 1)).outcome).toBe('applied');
  });
});
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { LocalState } from './Types';

export type ApplyOutcome = 'applied' | 'duplicate' | 'pts-gap' | 'seq-gap';

/** A reconciliation envelope as produced by `updates.getDifference` / push updates. */
export interface UpdatesEnvelope {
  /** Monotonic update sequence; `0` or `1` marks a contentless update. */
  readonly seq: number;
  /** Server side `pts` after the update batch has been folded in. */
  readonly pts: number;
  /** How many `pts` ticks this batch covers (`updates.pts_count`). */
  readonly ptsCount: number;
  /** Secret-chat sequence; unused by message updates. */
  readonly qts: number;
  /** Server timestamp, used to detect long offline periods. */
  readonly date: number;
}

export interface GapRange {
  readonly from: number;
  readonly to: number;
}

export interface ApplyReport {
  readonly outcome: ApplyOutcome;
  readonly state: LocalState;
  /** Present only when `outcome` is a gap: the inclusive range that must be re-fetched. */
  readonly gap?: GapRange;
}

function contentless(seq: number): boolean {
  return seq === 0 || seq === 1;
}

/**
 * Keeps the local `pts` / `qts` / `seq` triple consistent with the server.
 *
 * The rule set is intentionally boring: apply in order, ignore replays, and
 * surface an explicit {@link GapRange} the moment a hole appears. Silent gap
 * tolerance is how messengers end up with permanently missing messages.
 */
export class PtsTracker {
  private current: LocalState;

  constructor(initial: LocalState) {
    if (initial.pts < 0 || initial.seq < 0 || initial.qts < 0) {
      throw new Error('local state must be non-negative');
    }
    this.current = initial;
  }

  get state(): LocalState {
    return this.current;
  }

  /**
   * Folds one envelope into the local state.
   *
   * Outcomes:
   * - `applied`: the envelope advanced the state.
   * - `duplicate`: already covered (safe to drop, never an error).
   * - `pts-gap`: messages were missed; re-fetch `gap.from .. gap.to`.
   * - `seq-gap`: the update container order broke; re-run `getDifference`.
   */
  apply(envelope: UpdatesEnvelope): ApplyReport {
    const state: LocalState = this.current;

    if (envelope.seq > 0 && !contentless(envelope.seq) && envelope.seq !== state.seq + 1) {
      if (envelope.seq <= state.seq) {
        return { outcome: 'duplicate', state: state };
      }
      return {
        outcome: 'seq-gap',
        state: state,
        gap: { from: state.seq + 1, to: envelope.seq - 1 }
      };
    }

    if (envelope.pts > state.pts) {
      const expected: number = envelope.pts - envelope.ptsCount;
      if (expected > state.pts) {
        return {
          outcome: 'pts-gap',
          state: state,
          gap: { from: state.pts + 1, to: expected }
        };
      }
      if (expected < state.pts) {
        // Overlapping batch: the tail was already folded in elsewhere.
        return { outcome: 'duplicate', state: state };
      }
      const nextSeq: number = contentless(envelope.seq) ? state.seq : envelope.seq;
      this.current = {
        pts: envelope.pts,
        qts: Math.max(state.qts, envelope.qts),
        seq: nextSeq,
        date: Math.max(state.date, envelope.date)
      };
      return { outcome: 'applied', state: this.current };
    }

    if (envelope.pts === state.pts && contentless(envelope.seq) && envelope.qts > state.qts) {
      this.current = {
        pts: state.pts,
        qts: envelope.qts,
        seq: state.seq,
        date: Math.max(state.date, envelope.date)
      };
      return { outcome: 'applied', state: this.current };
    }

    return { outcome: 'duplicate', state: state };
  }

  /** Hard reset after a `getDifference` replay; used by the sync worker only. */
  reset(state: LocalState): void {
    this.current = state;
  }
}
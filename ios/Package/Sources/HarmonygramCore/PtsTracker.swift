/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

public enum ApplyOutcome: String, Sendable {
    case applied
    case duplicate
    case ptsGap = "pts-gap"
    case seqGap = "seq-gap"
}

/// A reconciliation envelope as produced by `updates.getDifference` or a push update.
public struct UpdatesEnvelope: Sendable {
    public let seq: Int
    public let pts: Int
    public let ptsCount: Int
    public let qts: Int
    public let date: Int64

    public init(seq: Int, pts: Int, ptsCount: Int, qts: Int = 0, date: Int64 = 0) {
        self.seq = seq
        self.pts = pts
        self.ptsCount = ptsCount
        self.qts = qts
        self.date = date
    }
}

public struct GapRange: Equatable, Sendable {
    public let from: Int
    public let to: Int

    public init(from: Int, to: Int) {
        self.from = from
        self.to = to
    }
}

public struct ApplyReport: Sendable {
    public let outcome: ApplyOutcome
    public let state: LocalState
    public let gap: GapRange?

    public init(outcome: ApplyOutcome, state: LocalState, gap: GapRange? = nil) {
        self.outcome = outcome
        self.state = state
        self.gap = gap
    }
}

/// Keeps the local `pts` / `qts` / `seq` triple consistent with the server.
///
/// Boring on purpose: apply in order, ignore replays, and surface an explicit
/// gap the moment a hole appears. Silent gap tolerance is how messengers end up
/// permanently missing messages.
public final class PtsTracker {
    private var current: LocalState

    public init(_ initial: LocalState) throws {
        guard initial.pts >= 0, initial.qts >= 0, initial.seq >= 0 else {
            throw ProtocolError("local state must be non-negative")
        }
        self.current = initial
    }

    public var state: LocalState { current }

    public func apply(_ envelope: UpdatesEnvelope) -> ApplyReport {
        let state = current
        let contentless = envelope.seq == 0 || envelope.seq == 1

        if envelope.seq > 0 && !contentless && envelope.seq != state.seq + 1 {
            if envelope.seq <= state.seq {
                return ApplyReport(outcome: .duplicate, state: state)
            }
            return ApplyReport(
                outcome: .seqGap,
                state: state,
                gap: GapRange(from: state.seq + 1, to: envelope.seq - 1)
            )
        }

        if envelope.pts > state.pts {
            let expected = envelope.pts - envelope.ptsCount
            if expected > state.pts {
                return ApplyReport(
                    outcome: .ptsGap,
                    state: state,
                    gap: GapRange(from: state.pts + 1, to: expected)
                )
            }
            if expected < state.pts {
                return ApplyReport(outcome: .duplicate, state: state)
            }
            current = LocalState(
                pts: envelope.pts,
                qts: max(state.qts, envelope.qts),
                seq: contentless ? state.seq : envelope.seq,
                date: max(state.date, envelope.date)
            )
            return ApplyReport(outcome: .applied, state: current)
        }

        if envelope.pts == state.pts && contentless && envelope.qts > state.qts {
            current = LocalState(
                pts: state.pts,
                qts: envelope.qts,
                seq: state.seq,
                date: max(state.date, envelope.date)
            )
            return ApplyReport(outcome: .applied, state: current)
        }

        return ApplyReport(outcome: .duplicate, state: state)
    }

    /// Hard reset after a `getDifference` replay; used by the sync worker only.
    public func reset(_ state: LocalState) {
        current = state
    }
}
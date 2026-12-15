/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

final class PtsTrackerTests: XCTestCase {
    private func tracker(pts: Int = 100, qts: Int = 0, seq: Int = 5, date: Int64 = 0) throws -> PtsTracker {
        try PtsTracker(LocalState(pts: pts, qts: qts, seq: seq, date: date))
    }

    func testInOrderEnvelopeAdvancesState() throws {
        let tracker = try tracker()
        let report = tracker.apply(UpdatesEnvelope(seq: 6, pts: 103, ptsCount: 3, date: 10))
        XCTAssertEqual(report.outcome, .applied)
        XCTAssertEqual(report.state.pts, 103)
        XCTAssertEqual(report.state.seq, 6)
        XCTAssertNil(report.gap)
    }

    func testReplayIsDuplicate() throws {
        let tracker = try tracker()
        _ = tracker.apply(UpdatesEnvelope(seq: 6, pts: 103, ptsCount: 3))
        let replay = tracker.apply(UpdatesEnvelope(seq: 6, pts: 103, ptsCount: 3))
        XCTAssertEqual(replay.outcome, .duplicate)
        XCTAssertEqual(replay.state.pts, 103)
    }

    func testOverlappingBatchIsDuplicate() throws {
        let tracker = try tracker()
        _ = tracker.apply(UpdatesEnvelope(seq: 6, pts: 103, ptsCount: 3))
        let overlap = tracker.apply(UpdatesEnvelope(seq: 7, pts: 104, ptsCount: 5))
        XCTAssertEqual(overlap.outcome, .duplicate)
        XCTAssertEqual(overlap.state.pts, 103)
    }

    func testPtsGapReportsExactRange() throws {
        let tracker = try tracker()
        let report = tracker.apply(UpdatesEnvelope(seq: 6, pts: 110, ptsCount: 3))
        XCTAssertEqual(report.outcome, .ptsGap)
        XCTAssertEqual(report.gap, GapRange(from: 101, to: 107))
        XCTAssertEqual(tracker.state.pts, 100)
    }

    func testSeqGapReportsExactRange() throws {
        let tracker = try tracker()
        let report = tracker.apply(UpdatesEnvelope(seq: 9, pts: 101, ptsCount: 1))
        XCTAssertEqual(report.outcome, .seqGap)
        XCTAssertEqual(report.gap, GapRange(from: 6, to: 8))
    }

    func testContentlessSeqKeepsSequence() throws {
        let tracker = try tracker()
        let report = tracker.apply(UpdatesEnvelope(seq: 0, pts: 101, ptsCount: 1))
        XCTAssertEqual(report.outcome, .applied)
        XCTAssertEqual(report.state.pts, 101)
        XCTAssertEqual(report.state.seq, 5)
    }

    func testSecretUpdateAdvancesQtsOnly() throws {
        let tracker = try tracker(qts: 10)
        let report = tracker.apply(UpdatesEnvelope(seq: 1, pts: 100, ptsCount: 0, qts: 12))
        XCTAssertEqual(report.outcome, .applied)
        XCTAssertEqual(report.state.qts, 12)
        XCTAssertEqual(report.state.pts, 100)
    }

    func testServerDateStaysMonotonic() throws {
        let tracker = try tracker(date: 2_000_000_000)
        let report = tracker.apply(UpdatesEnvelope(seq: 6, pts: 101, ptsCount: 1, date: 1_900_000_000))
        XCTAssertEqual(report.state.date, 2_000_000_000)
    }

    func testNegativeInitialStateThrows() {
        XCTAssertThrowsError(try PtsTracker(LocalState(pts: -1, qts: 0, seq: 0, date: 0)))
    }

    func testResetAfterGetDifference() throws {
        let tracker = try tracker()
        tracker.reset(LocalState(pts: 500, qts: 0, seq: 42, date: 1_800_000_500))
        XCTAssertEqual(tracker.state.pts, 500)
        XCTAssertEqual(tracker.apply(UpdatesEnvelope(seq: 43, pts: 501, ptsCount: 1)).outcome, .applied)
    }
}
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

private final class TestClock {
    var millis: Int64

    init(_ millis: Int64) {
        self.millis = millis
    }
}

final class MsgIdTests: XCTestCase {
    private let base: Int64 = 1_797_323_520_000

    func testIdsAreAlignedToFour() throws {
        let clock = TestClock(base)
        let generator = MsgIdGenerator(nowMs: { clock.millis })
        for _ in 0..<10 {
            let id = try generator.next()
            XCTAssertEqual(id.lo % 4, 0)
            XCTAssertEqual(Int64(id.hi), base / 1000)
        }
    }

    func testIdsAreStrictlyIncreasing() throws {
        let clock = TestClock(base)
        let generator = MsgIdGenerator(nowMs: { clock.millis })
        var previous = try generator.next()
        for index in 0..<200 {
            if index % 25 == 0 {
                clock.millis += 1000
            }
            let next = try generator.next()
            XCTAssertGreaterThan(next, previous)
            previous = next
        }
    }

    func testNoRepeatsWithinOneSecond() throws {
        let clock = TestClock(base)
        let generator = MsgIdGenerator(nowMs: { clock.millis })
        var seen = Set<String>()
        for _ in 0..<2000 {
            seen.insert((try generator.next()).description)
        }
        XCTAssertEqual(seen.count, 2000)
    }

    func testBackwardsClockThrows() throws {
        let clock = TestClock(base)
        let generator = MsgIdGenerator(nowMs: { clock.millis })
        _ = try generator.next()
        clock.millis -= 5000
        XCTAssertThrowsError(try generator.next()) { error in
            XCTAssertTrue(error is ClockSkewError)
        }
    }

    func testObservedIdKeepsLocalIdsAboveIt() throws {
        let clock = TestClock(base)
        let generator = MsgIdGenerator(nowMs: { clock.millis })
        let remote = MsgId(hi: UInt32(base / 1000) + 10, lo: 999 * 4)
        try generator.observe(remote)
        XCTAssertGreaterThan(try generator.next(), remote)
    }

    func testObservedIdOutsideWindowThrows() throws {
        let clock = TestClock(base)
        let generator = MsgIdGenerator(nowMs: { clock.millis })
        let remote = MsgId(hi: UInt32(base / 1000) + 3600, lo: 0)
        XCTAssertThrowsError(try generator.observe(remote))
    }

    func testComparisonOrdersByHighHalfThenLow() {
        XCTAssertLessThan(MsgId(hi: 1, lo: .max), MsgId(hi: 2, lo: 0))
        XCTAssertLessThan(MsgId(hi: 1, lo: 1), MsgId(hi: 1, lo: .max))
        XCTAssertEqual(compareMsgId(MsgId(hi: 7, lo: 8), MsgId(hi: 7, lo: 8)), 0)
    }
}
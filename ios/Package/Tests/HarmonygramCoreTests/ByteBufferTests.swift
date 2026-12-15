/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

final class ByteBufferTests: XCTestCase {
    func testUnsignedAndSignedRoundTrip() throws {
        let bytes = BytesWriter()
            .u32(0)
            .u32(UInt32.max)
            .i32(-1)
            .i32(Int32.min)
            .i32(Int32.max)
            .finish()
        let reader = BytesReader(bytes)
        XCTAssertEqual(try reader.u32(), 0)
        XCTAssertEqual(try reader.u32(), UInt32.max)
        XCTAssertEqual(try reader.i32(), -1)
        XCTAssertEqual(try reader.i32(), Int32.min)
        XCTAssertEqual(try reader.i32(), Int32.max)
        XCTAssertEqual(reader.remaining, 0)
    }

    func testSixtyFourBitHalvesAreLittleEndian() throws {
        let bytes = BytesWriter().u64(hi: 0xdead_beef, lo: 0x0102_0304).finish()
        XCTAssertEqual(bytes, [0x04, 0x03, 0x02, 0x01, 0xef, 0xbe, 0xad, 0xde])
        XCTAssertEqual(try BytesReader(bytes).u64(), MsgId(hi: 0xdead_beef, lo: 0x0102_0304))
    }

    func testVarUintBoundaries() throws {
        let values: [UInt64] = [0, 1, 127, 128, 16_383, 16_384, 2_097_151, 2_097_152, UInt64(1) << 31]
        let writer = BytesWriter()
        for value in values {
            writer.varUint(value)
        }
        let reader = BytesReader(writer.finish())
        for value in values {
            XCTAssertEqual(try reader.varUint(), value)
        }
    }

    func testStringRoundTripIncludingCJKAndEmoji() throws {
        let samples = ["", "hello", "中文消息测试", "Grüße", "emoji 🎉"]
        let writer = BytesWriter()
        for sample in samples {
            writer.string(sample)
        }
        let reader = BytesReader(writer.finish())
        for sample in samples {
            XCTAssertEqual(try reader.string(), sample)
        }
    }

    func testTruncatedFrameThrows() {
        let bytes = BytesWriter().u32(7).finish()
        let reader = BytesReader(Array(bytes.prefix(2)))
        XCTAssertThrowsError(try reader.u32())
    }

    func testBlockLongerThanBufferThrows() {
        let bytes = BytesWriter().varUint(10).raw([1, 2]).finish()
        XCTAssertThrowsError(try BytesReader(bytes).block())
    }

    func testInvalidUTF8IsRejected() {
        let bytes = BytesWriter().varUint(2).raw([0xff, 0xfe]).finish()
        XCTAssertThrowsError(try BytesReader(bytes).string())
    }

    func testHexRoundTrip() {
        let writer = BytesWriter().u32(0x0102_0304).finish()
        XCTAssertEqual(writer.map { String(format: "%02x", $0) }.joined(), "04030201")
        XCTAssertEqual(BytesReader(hex: "04030201").remaining, 4)
    }
}
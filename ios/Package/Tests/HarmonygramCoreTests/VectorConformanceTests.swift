/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

// MARK: - Wire format contract vectors

private struct WireVectors: Decodable {
    let version: Int
    let encodeFrames: [FrameVector]
    let utf8: [Utf8Vector]
    let varUints: [VarUintVector]
    let msgIds: [MsgIdVector]
    let pts: [PtsVector]

    static func load() throws -> WireVectors {
        // ios/Package/Tests/HarmonygramCoreTests/<this file> -> repo root
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("spec/hgtp1-vectors.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(WireVectors.self, from: data)
    }
}

private struct FrameVector: Decodable {
    let name: String
    let msgIdHi: UInt32
    let msgIdLo: UInt32
    let method: String
    let payloadHex: String
    let expectedHex: String
}

private struct Utf8Vector: Decodable {
    let name: String
    let text: String
    let expectedHex: String
}

private struct VarUintVector: Decodable {
    let name: String
    let values: [UInt64]
    let expectedHex: String
}

private struct IdPair: Decodable {
    let hi: UInt32
    let lo: UInt32
}

private struct MsgIdVector: Decodable {
    let name: String
    let nowMs: [Int64]
    let expected: [IdPair]
}

private struct PtsState: Decodable {
    let pts: Int
    let qts: Int
    let seq: Int
    let date: Int64
}

private struct PtsEnvelope: Decodable {
    let seq: Int
    let pts: Int
    let ptsCount: Int
    let qts: Int
    let date: Int64
}

private struct PtsVector: Decodable {
    let name: String
    let initial: PtsState
    let envelopes: [PtsEnvelope]
    let outcomes: [String]
}

/// Byte-for-byte agreement with the ArkTS reference implementation.
///
/// Both clients are checked against the same JSON, so a change to the wire
/// format that only lands on one side breaks this suite instead of shipping a
/// client that cannot talk to the server.
final class VectorConformanceTests: XCTestCase {
    private var vectors: WireVectors!

    override func setUpWithError() throws {
        vectors = try WireVectors.load()
        XCTAssertEqual(vectors.version, 1)
    }

    func testFrameEncodingMatchesReference() {
        XCTAssertFalse(vectors.encodeFrames.isEmpty)
        for vector in vectors.encodeFrames {
            let payload = BytesReader(hex: vector.payloadHex).rest()
            let actual = BytesWriter()
                .msgId(MsgId(hi: vector.msgIdHi, lo: vector.msgIdLo))
                .string(vector.method)
                .block(payload)
                .finish()
            XCTAssertEqual(actual.hexString, vector.expectedHex, "frame \(vector.name)")
        }
    }

    func testUtf8EncodingMatchesReference() {
        for vector in vectors.utf8 {
            XCTAssertEqual(Array(vector.text.utf8).hexString, vector.expectedHex, "utf8 \(vector.name)")
        }
    }

    func testVarUintEncodingMatchesReference() throws {
        for vector in vectors.varUints {
            let writer = BytesWriter()
            for value in vector.values {
                writer.varUint(value)
            }
            XCTAssertEqual(writer.hexString(), vector.expectedHex, "varUint \(vector.name)")
            let reader = BytesReader(writer.finish())
            for value in vector.values {
                XCTAssertEqual(try reader.varUint(), value, "varUint decode \(vector.name)")
            }
        }
    }

    func testMsgIdSequencesMatchReference() throws {
        for vector in vectors.msgIds {
            var cursor = 0
            let generator = MsgIdGenerator(nowMs: { vector.nowMs[min(cursor, vector.nowMs.count - 1)] })
            for expected in vector.expected {
                let id = try generator.next()
                XCTAssertEqual(id.hi, expected.hi, "msgId \(vector.name) hi")
                XCTAssertEqual(id.lo, expected.lo, "msgId \(vector.name) lo")
                cursor += 1
            }
        }
    }

    func testUpdateReconciliationMatchesReference() throws {
        for vector in vectors.pts {
            let tracker = try PtsTracker(
                LocalState(
                    pts: vector.initial.pts,
                    qts: vector.initial.qts,
                    seq: vector.initial.seq,
                    date: vector.initial.date
                )
            )
            XCTAssertEqual(vector.envelopes.count, vector.outcomes.count, "vector \(vector.name) shape")
            for (envelope, expected) in zip(vector.envelopes, vector.outcomes) {
                let report = tracker.apply(
                    UpdatesEnvelope(
                        seq: envelope.seq,
                        pts: envelope.pts,
                        ptsCount: envelope.ptsCount,
                        qts: envelope.qts,
                        date: envelope.date
                    )
                )
                XCTAssertEqual(report.outcome.rawValue, expected, "pts \(vector.name)")
            }
        }
    }
}
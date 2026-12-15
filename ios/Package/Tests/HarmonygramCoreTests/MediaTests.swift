/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

final class MediaTests: XCTestCase {
    private func roundTrip(_ media: MessageMedia) throws -> MessageMedia {
        let writer = BytesWriter()
        try writeMedia(writer, media)
        return try readMedia(BytesReader(writer.finish()))
    }

    func testPhotoRoundTripKeepsEveryField() throws {
        let media = try MessageMedia(
            kind: .photo,
            fileId: 42,
            size: 1_048_576,
            mime: "image/jpeg",
            width: 1080,
            height: 1920,
            thumbFileId: 43
        )
        XCTAssertEqual(try roundTrip(media), media)
    }

    func testDocumentRoundTripOmitsOptionals() throws {
        let media = try MessageMedia(kind: .document, fileId: 7, size: 4096, mime: "application/pdf")
        let decoded = try roundTrip(media)
        XCTAssertEqual(decoded, media)
        XCTAssertNil(decoded.width)
        XCTAssertNil(decoded.durationMs)
        XCTAssertNil(decoded.thumbFileId)
    }

    func testVoiceRoundTripKeepsDuration() throws {
        let media = try MessageMedia(kind: .voice, fileId: 11, size: 65_536, mime: "audio/ogg", durationMs: 12_500)
        XCTAssertEqual(try roundTrip(media).durationMs, 12_500)
    }

    func testHeaderLayout() throws {
        let media = try MessageMedia(
            kind: .photo,
            fileId: 0x0102_0304,
            size: 0x0a,
            mime: "image/png",
            width: 1,
            height: 2
        )
        let writer = BytesWriter()
        try writeMedia(writer, media)
        XCTAssertEqual(
            writer.hexString(),
            "0101" + "04030201" + "0a000000" + "09" + "696d6167652f706e67" + "01000000" + "02000000"
        )
    }

    func testHalfSpecifiedDimensionsAreRejected() {
        XCTAssertThrowsError(
            try MessageMedia(kind: .photo, fileId: 1, size: 1, mime: "image/png", width: 10)
        )
    }

    func testZeroFileIdIsRejected() {
        XCTAssertThrowsError(try MessageMedia(kind: .document, fileId: 0, size: 1, mime: "text/plain"))
    }

    func testEmptyMimeIsRejected() {
        XCTAssertThrowsError(try MessageMedia(kind: .document, fileId: 1, size: 1, mime: ""))
    }

    func testUnknownKindOnTheWireIsRejected() {
        let bytes: [UInt8] = [9, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0x61]
        XCTAssertThrowsError(try readMedia(BytesReader(bytes)))
    }

    func testUnknownFlagOnTheWireIsRejected() throws {
        let writer = BytesWriter()
        try writeMedia(writer, try MessageMedia(kind: .document, fileId: 1, size: 1, mime: "text/plain"))
        var bytes = writer.finish()
        bytes[1] = 0x80
        XCTAssertThrowsError(try readMedia(BytesReader(bytes)))
    }

    func testTruncatedDescriptorIsRejected() throws {
        let writer = BytesWriter()
        try writeMedia(
            writer,
            try MessageMedia(kind: .photo, fileId: 1, size: 1, mime: "image/png", width: 4, height: 5)
        )
        let truncated = Array(writer.finish().prefix(12))
        XCTAssertThrowsError(try readMedia(BytesReader(truncated)))
    }

    func testPresentation() throws {
        XCTAssertEqual(describeMedia(try MessageMedia(kind: .photo, fileId: 1, size: 1, mime: "image/png")), "[照片]")
        XCTAssertEqual(describeMedia(try MessageMedia(kind: .video, fileId: 1, size: 1, mime: "video/mp4")), "[视频]")
        XCTAssertEqual(describeMedia(try MessageMedia(kind: .voice, fileId: 1, size: 1, mime: "audio/ogg")), "[语音]")
        XCTAssertEqual(
            describeMedia(try MessageMedia(kind: .document, fileId: 1, size: 1, mime: "application/pdf")),
            "[文件] application/pdf"
        )
    }

    func testByteFormatting() {
        XCTAssertEqual(formatBytes(0), "0 B")
        XCTAssertEqual(formatBytes(999), "999 B")
        XCTAssertEqual(formatBytes(1024), "1.0 KB")
        XCTAssertEqual(formatBytes(3_670_016), "3.5 MB")
        XCTAssertEqual(formatBytes(3 * 1024 * 1024 * 1024), "3.0 GB")
        XCTAssertEqual(formatBytes(UInt32.max), "4.0 GB")
    }

    func testDurationFormatting() {
        XCTAssertEqual(formatDuration(0), "0:00")
        XCTAssertEqual(formatDuration(9_400), "0:09")
        XCTAssertEqual(formatDuration(65_000), "1:05")
        XCTAssertEqual(formatDuration(600_000), "10:00")
    }
}
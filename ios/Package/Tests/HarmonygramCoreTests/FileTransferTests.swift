/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

/// In-memory bytes, exposed as a source and as a sink.
final class MemoryFile: FileChunkSource, FileChunkSink, @unchecked Sendable {
    private(set) var bytes: [UInt8]
    private(set) var writes: [(offset: Int, length: Int)] = []
    var size: Int { bytes.count }

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    func read(offset: Int, length: Int) async throws -> [UInt8] {
        let end = min(offset + length, bytes.count)
        guard offset < end else { return [] }
        return Array(bytes[offset..<end])
    }

    func write(offset: Int, bytes chunk: [UInt8]) async throws {
        if bytes.count < offset + chunk.count {
            bytes.append(contentsOf: [UInt8](repeating: 0, count: offset + chunk.count - bytes.count))
        }
        bytes.replaceSubrange(offset..<(offset + chunk.count), with: chunk)
        writes.append((offset: offset, length: chunk.count))
    }
}

struct FakeTransportOptions {
    var stallAt: [Int] = []
    var shortReadAt: [Int] = []
    var failAt: [Int] = []
    var digest: String = ""
}

/// A file service that answers like a real one: durable offsets on upload,
/// short reads at EOF, and a `store` the test can inspect.
final class FakeTransport: FileTransport, @unchecked Sendable {
    private(set) var chunks: [(offset: Int, length: Int)] = []
    private(set) var allocated: [(size: Int, sha256Hex: String, mime: String)] = []
    private(set) var store: [UInt8]
    private var stalls: [Int]
    private var shorts: [Int]
    private var failures: [Int]
    private let digest: String

    init(store: [UInt8], options: FakeTransportOptions = FakeTransportOptions()) {
        self.store = store
        self.stalls = options.stallAt
        self.shorts = options.shortReadAt
        self.failures = options.failAt
        self.digest = options.digest
    }

    func allocate(size: Int, sha256Hex: String, mime: String) async throws -> UInt32 {
        allocated.append((size: size, sha256Hex: sha256Hex, mime: mime))
        return 7
    }

    func uploadChunk(fileId: UInt32, offset: Int, bytes: [UInt8]) async throws -> Int {
        XCTAssertEqual(fileId, 7)
        chunks.append((offset: offset, length: bytes.count))
        if let index = stalls.firstIndex(of: offset) {
            stalls.remove(at: index)
            return offset
        }
        if store.count < offset + bytes.count {
            store.append(contentsOf: [UInt8](repeating: 0, count: offset + bytes.count - store.count))
        }
        store.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
        return offset + bytes.count
    }

    func downloadRange(fileId: UInt32, offset: Int, length: Int) async throws -> [UInt8] {
        XCTAssertEqual(fileId, 7)
        if let index = failures.firstIndex(of: offset) {
            failures.remove(at: index)
            throw URLError(.networkConnectionLost)
        }
        if let index = shorts.firstIndex(of: offset) {
            shorts.remove(at: index)
            let half = max(1, length / 2)
            return Array(store[offset..<min(offset + half, store.count)])
        }
        return Array(store[offset..<min(offset + length, store.count)])
    }
}

func payload(_ length: Int) -> [UInt8] {
    (0..<length).map { UInt8(truncatingIfNeeded: $0 * 13 + 5) }
}

final class FileTransferTests: XCTestCase {
    func testHashSourceStreamsInChunks() async throws {
        let bytes = payload(1000)
        let digest = try await hashSource(MemoryFile(bytes), chunkBytes: 64)
        XCTAssertEqual(digest, sha256Hex(bytes))
    }

    func testHashSourceRejectsASourceThatEndsEarly() async {
        let lying = LyingSource()
        do {
            _ = try await hashSource(lying, chunkBytes: 8)
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue("\(error)".contains("ended early"), "\(error)")
        }
    }

    func testUploadSendsChunksAndReportsMonotonicProgress() async throws {
        let bytes = payload(10)
        let transport = FakeTransport(store: [UInt8](repeating: 0, count: 10))
        let recorder = ProgressRecorder()
        let result = try await FileUploader(transport: transport, options: TransferOptions(chunkBytes: 4))
            .upload(MemoryFile(bytes), mime: "application/octet-stream") { recorder.record($0) }

        XCTAssertEqual(result.fileId, 7)
        XCTAssertEqual(result.size, 10)
        XCTAssertEqual(result.sha256Hex, sha256Hex(bytes))
        XCTAssertEqual(transport.chunks.map { $0.offset }, [0, 4, 8])
        XCTAssertEqual(recorder.transferred, [4, 8, 10])
        XCTAssertEqual(transport.store, bytes)
        XCTAssertEqual(transport.allocated.first?.mime, "application/octet-stream")
        XCTAssertEqual(transport.allocated.first?.sha256Hex, sha256Hex(bytes))
    }

    func testUploadRetriesAChunkTheServerDidNotStore() async throws {
        let bytes = payload(8)
        let transport = FakeTransport(store: [UInt8](repeating: 0, count: 8), options: FakeTransportOptions(stallAt: [4]))
        let result = try await FileUploader(transport: transport, options: TransferOptions(chunkBytes: 4))
            .upload(MemoryFile(bytes), mime: "image/jpeg")

        XCTAssertEqual(result.size, 8)
        XCTAssertEqual(transport.store, bytes)
        XCTAssertEqual(transport.chunks.map { $0.offset }, [0, 4, 4])
    }

    func testUploadGivesUpAtTheAttemptCap() async {
        let transport = FakeTransport(
            store: [UInt8](repeating: 0, count: 8),
            options: FakeTransportOptions(stallAt: [0, 0, 0])
        )
        let uploader = FileUploader(transport: transport, options: TransferOptions(chunkBytes: 4, maxAttempts: 2))
        do {
            _ = try await uploader.upload(MemoryFile(payload(8)), mime: "image/jpeg")
            XCTFail("a partial upload must not report success")
        } catch {
            XCTAssertTrue(error is FileTransferError, "\(error)")
            XCTAssertEqual(transport.store, [UInt8](repeating: 0, count: 8))
        }
    }

    func testUploadRejectsEmptyFilesAndImpossibleOffsets() async {
        do {
            _ = try await FileUploader(transport: FakeTransport(store: [])).upload(MemoryFile([]), mime: "x")
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue("\(error)".contains("empty"), "\(error)")
        }

        let dishonest = DishonestTransport()
        do {
            _ = try await FileUploader(transport: dishonest).upload(MemoryFile(payload(4)), mime: "x")
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue("\(error)".contains("impossible offset"), "\(error)")
        }

        do {
            _ = try await FileUploader(transport: ZeroIdTransport()).upload(MemoryFile(payload(4)), mime: "x")
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue("\(error)".contains("invalid file id"), "\(error)")
        }
    }

    func testDownloadWritesWindowsAndChecksTheDigest() async throws {
        let bytes = payload(300)
        let transport = FakeTransport(store: bytes)
        let sink = MemoryFile([UInt8](repeating: 0, count: bytes.count))
        let recorder = ProgressRecorder()

        try await FileDownloader(transport: transport, options: TransferOptions(chunkBytes: 128))
            .download(fileId: 7, size: bytes.count, into: sink, expectedSha256Hex: sha256Hex(bytes)) {
                recorder.record($0)
            }

        XCTAssertEqual(sink.bytes, bytes)
        XCTAssertEqual(recorder.transferred, [128, 256, 300])
    }

    func testDownloadRejectsADigestMismatch() async {
        let bytes = payload(64)
        let transport = FakeTransport(store: bytes)
        let sink = MemoryFile([UInt8](repeating: 0, count: bytes.count))
        do {
            try await FileDownloader(transport: transport, options: TransferOptions(chunkBytes: 16))
                .download(fileId: 7, size: bytes.count, into: sink, expectedSha256Hex: sha256Hex(payload(63)))
            XCTFail("expected a digest mismatch")
        } catch {
            XCTAssertTrue("\(error)".contains("digest mismatch"), "\(error)")
        }
    }

    func testDownloadRetriesShortReadsAndTransportErrors() async throws {
        let bytes = payload(40)
        let transport = FakeTransport(
            store: bytes,
            options: FakeTransportOptions(shortReadAt: [16], failAt: [0])
        )
        let sink = MemoryFile([UInt8](repeating: 0, count: bytes.count))
        try await FileDownloader(transport: transport, options: TransferOptions(chunkBytes: 16))
            .download(fileId: 7, size: bytes.count, into: sink, expectedSha256Hex: sha256Hex(bytes))
        XCTAssertEqual(sink.bytes, bytes)
    }

    func testDownloadRejectsAnEmptyFile() async {
        do {
            try await FileDownloader(transport: FakeTransport(store: []))
                .download(fileId: 7, size: 0, into: MemoryFile([]))
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue("\(error)".contains("empty"), "\(error)")
        }
    }

    func testOptionsAreValidated() async {
        let transport = FakeTransport(store: payload(4))
        do {
            _ = try await FileUploader(transport: transport, options: TransferOptions(chunkBytes: 0))
                .upload(MemoryFile(payload(4)), mime: "x")
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue("\(error)".contains("chunk size"), "\(error)")
        }
        do {
            _ = try await FileUploader(transport: transport, options: TransferOptions(maxAttempts: 0))
                .upload(MemoryFile(payload(4)), mime: "x")
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue("\(error)".contains("max attempts"), "\(error)")
        }
    }

    func testBackoffIsCapped() {
        XCTAssertEqual(backoffMs(attempt: 1), 250)
        XCTAssertEqual(backoffMs(attempt: 2), 500)
        XCTAssertEqual(backoffMs(attempt: 3), 1000)
        XCTAssertEqual(backoffMs(attempt: 10), 8000)
    }
}

/// Collects progress callbacks. A class rather than a captured `var`: the
/// callback is `@Sendable`, and mutating a captured variable from it does not
/// compile under strict concurrency.
final class ProgressRecorder: @unchecked Sendable {
    private(set) var transferred: [Int] = []

    func record(_ progress: TransferProgress) {
        transferred.append(progress.transferred)
    }
}

private struct LyingSource: FileChunkSource {
    var size: Int { 10 }
    func read(offset: Int, length: Int) async throws -> [UInt8] { [] }
}

private struct DishonestTransport: FileTransport {
    func allocate(size: Int, sha256Hex: String, mime: String) async throws -> UInt32 { 7 }
    func uploadChunk(fileId: UInt32, offset: Int, bytes: [UInt8]) async throws -> Int { 999 }
    func downloadRange(fileId: UInt32, offset: Int, length: Int) async throws -> [UInt8] { [] }
}

private struct ZeroIdTransport: FileTransport {
    func allocate(size: Int, sha256Hex: String, mime: String) async throws -> UInt32 { 0 }
    func uploadChunk(fileId: UInt32, offset: Int, bytes: [UInt8]) async throws -> Int { offset + bytes.count }
    func downloadRange(fileId: UInt32, offset: Int, length: Int) async throws -> [UInt8] { [] }
}
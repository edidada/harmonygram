/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// File service client: chunked, resumable upload and download.
///
/// The contract is about *offsets*, not about "sending a chunk". Every upload
/// response returns how many bytes the server has durably stored and the client
/// continues from there, so a transfer survives a killed process, a dropped
/// socket or a network switch without the client ever trusting its own view of
/// progress.
///
/// Transport is injected: `HarmonygramAPI` supplies the HTTP implementation,
/// tests supply an in-memory fake. This file stays free of URLSession.

public protocol FileChunkSource: Sendable {
    var size: Int { get }
    /// Reads up to `length` bytes at `offset`; may return fewer at EOF.
    func read(offset: Int, length: Int) async throws -> [UInt8]
}

public protocol FileChunkSink: Sendable {
    func write(offset: Int, bytes: [UInt8]) async throws
}

public protocol FileTransport: Sendable {
    /// Reserves a file id for a known size and digest. Idempotent per digest.
    func allocate(size: Int, sha256Hex: String, mime: String) async throws -> UInt32
    /// Stores one chunk; resolves with the new durable offset.
    func uploadChunk(fileId: UInt32, offset: Int, bytes: [UInt8]) async throws -> Int
    /// Reads `length` bytes at `offset`; short reads only at EOF.
    func downloadRange(fileId: UInt32, offset: Int, length: Int) async throws -> [UInt8]
}

public struct TransferProgress: Equatable, Sendable {
    public let transferred: Int
    public let total: Int

    public init(transferred: Int, total: Int) {
        self.transferred = transferred
        self.total = total
    }
}

public struct UploadResult: Equatable, Sendable {
    public let fileId: UInt32
    public let size: Int
    public let sha256Hex: String

    public init(fileId: UInt32, size: Int, sha256Hex: String) {
        self.fileId = fileId
        self.size = size
        self.sha256Hex = sha256Hex
    }
}

public struct FileTransferError: Error, CustomStringConvertible, Equatable {
    public let message: String
    /// Whether retrying the same operation could plausibly succeed.
    public let retryable: Bool

    public init(_ message: String, retryable: Bool) {
        self.message = message
        self.retryable = retryable
    }

    public var description: String { "FileTransferError: \(message)" }
}

/// 256 KiB balances per-request overhead against resume granularity.
public let defaultChunkBytes = 256 * 1024
public let defaultMaxAttempts = 4

public struct TransferOptions: Sendable {
    public var chunkBytes: Int
    public var maxAttempts: Int
    /// Injected so tests do not sleep; production passes a real backoff.
    public var sleep: @Sendable (Int) async -> Void

    public init(
        chunkBytes: Int = defaultChunkBytes,
        maxAttempts: Int = defaultMaxAttempts,
        sleep: @escaping @Sendable (Int) async -> Void = { _ in }
    ) {
        self.chunkBytes = chunkBytes
        self.maxAttempts = maxAttempts
        self.sleep = sleep
    }

    func validatedChunkBytes() throws -> Int {
        guard chunkBytes > 0 else {
            throw FileTransferError("chunk size must be positive", retryable: false)
        }
        return chunkBytes
    }

    func validatedMaxAttempts() throws -> Int {
        guard maxAttempts > 0 else {
            throw FileTransferError("max attempts must be positive", retryable: false)
        }
        return maxAttempts
    }
}

func backoffMs(attempt: Int) -> Int {
    var delay = 250
    var index = 1
    while index < attempt {
        delay *= 2
        index += 1
    }
    return min(delay, 8000)
}

/// Hashes a source without holding it in memory.
public func hashSource(_ source: FileChunkSource, chunkBytes: Int = defaultChunkBytes) async throws -> String {
    var hasher = Sha256()
    var offset = 0
    while offset < source.size {
        let length = min(chunkBytes, source.size - offset)
        let chunk = try await source.read(offset: offset, length: length)
        if chunk.isEmpty {
            throw FileTransferError("source ended early at \(offset)/\(source.size)", retryable: false)
        }
        if chunk.count > length {
            throw FileTransferError("source returned more bytes than requested", retryable: false)
        }
        try hasher.update(chunk)
        offset += chunk.count
    }
    guard offset == source.size else {
        throw FileTransferError("source size mismatch: \(offset)/\(source.size)", retryable: false)
    }
    return try hasher.hexDigest()
}

/// Uploads a source, resuming from whatever the server has already stored.
///
/// A chunk that makes no progress (the server answers with an offset that did
/// not advance) is retried up to `maxAttempts`, as is a transport error. Past
/// the cap the error propagates: silently "finishing" a partial upload is how
/// corrupt media reaches other devices.
public struct FileUploader: Sendable {
    private let transport: FileTransport
    private let options: TransferOptions

    public init(transport: FileTransport, options: TransferOptions = TransferOptions()) {
        self.transport = transport
        self.options = options
    }

    public func upload(
        _ source: FileChunkSource,
        mime: String,
        onProgress: (@Sendable (TransferProgress) -> Void)? = nil
    ) async throws -> UploadResult {
        guard source.size > 0 else {
            throw FileTransferError("refusing to upload an empty file", retryable: false)
        }
        let chunkBytes = try options.validatedChunkBytes()
        let maxAttempts = try options.validatedMaxAttempts()

        let digest = try await hashSource(source, chunkBytes: chunkBytes)
        let fileId = try await transport.allocate(size: source.size, sha256Hex: digest, mime: mime)
        guard fileId > 0 else {
            throw FileTransferError("server returned an invalid file id \(fileId)", retryable: false)
        }

        var offset = 0
        var attempt = 1
        while offset < source.size {
            let length = min(chunkBytes, source.size - offset)
            let chunk = try await source.read(offset: offset, length: length)
            if chunk.isEmpty {
                throw FileTransferError("source ended early at \(offset)/\(source.size)", retryable: false)
            }
            do {
                let committed = try await transport.uploadChunk(fileId: fileId, offset: offset, bytes: chunk)
                if committed < offset || committed > offset + chunk.count {
                    throw FileTransferError(
                        "server acknowledged an impossible offset \(committed) for \(offset)+\(chunk.count)",
                        retryable: false
                    )
                }
                if committed == offset {
                    throw FileTransferError("server stored nothing", retryable: true)
                }
                offset = committed
                attempt = 1
                onProgress?(TransferProgress(transferred: offset, total: source.size))
            } catch {
                let failure = (error as? FileTransferError) ?? FileTransferError("upload failed: \(error)", retryable: true)
                if !failure.retryable || attempt >= maxAttempts {
                    throw failure
                }
                attempt += 1
                await options.sleep(backoffMs(attempt: attempt))
            }
        }

        return UploadResult(fileId: fileId, size: source.size, sha256Hex: digest)
    }
}

/// Downloads a file into a sink, window by window.
///
/// `expectedSha256Hex` is optional but strongly recommended: offset arithmetic
/// can be self-consistent while the bytes on the server belong to another
/// revision of the file, and only a digest catches that.
public struct FileDownloader: Sendable {
    private let transport: FileTransport
    private let options: TransferOptions

    public init(transport: FileTransport, options: TransferOptions = TransferOptions()) {
        self.transport = transport
        self.options = options
    }

    public func download(
        fileId: UInt32,
        size: Int,
        into sink: FileChunkSink,
        expectedSha256Hex: String? = nil,
        onProgress: (@Sendable (TransferProgress) -> Void)? = nil
    ) async throws {
        guard size > 0 else {
            throw FileTransferError("refusing to download an empty file", retryable: false)
        }
        let chunkBytes = try options.validatedChunkBytes()
        let maxAttempts = try options.validatedMaxAttempts()
        var hasher = Sha256()

        var offset = 0
        var attempt = 1
        while offset < size {
            let length = min(chunkBytes, size - offset)
            do {
                let chunk = try await transport.downloadRange(fileId: fileId, offset: offset, length: length)
                if chunk.isEmpty {
                    throw FileTransferError("server returned an empty range", retryable: true)
                }
                if chunk.count > length {
                    throw FileTransferError("server returned more bytes than requested", retryable: false)
                }
                try await sink.write(offset: offset, bytes: chunk)
                try hasher.update(chunk)
                offset += chunk.count
                attempt = 1
                onProgress?(TransferProgress(transferred: offset, total: size))
            } catch {
                let failure = (error as? FileTransferError) ?? FileTransferError("download failed: \(error)", retryable: true)
                if !failure.retryable || attempt >= maxAttempts {
                    throw failure
                }
                attempt += 1
                await options.sleep(backoffMs(attempt: attempt))
            }
        }

        guard offset == size else {
            throw FileTransferError("download ended at \(offset)/\(size)", retryable: true)
        }
        if let expected = expectedSha256Hex {
            let actual = try hasher.hexDigest()
            if actual != expected.lowercased() {
                throw FileTransferError("digest mismatch: expected \(expected), received \(actual)", retryable: false)
            }
        }
    }
}
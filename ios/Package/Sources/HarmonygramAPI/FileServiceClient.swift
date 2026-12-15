/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HarmonygramCore

/// HTTP binding for the file service.
///
/// Wire contract (offsets, not "chunks"):
///   POST  /files              size/sha256/mime headers -> decimal file id
///   PUT   /files/{id}?offset=N                         -> decimal durable offset
///   GET   /files/{id}?offset=N&length=M                 -> bytes, short only at EOF
///
/// The server is the authority on progress in both directions, which is what
/// makes `FileUploader` / `FileDownloader` resumable across process death.
public final class FileServiceClient: FileTransport, @unchecked Sendable {
    private let base: URL
    private let timeout: TimeInterval
    private let session: URLSession

    public init(base: URL, timeout: TimeInterval = 60, session: URLSession = .shared) {
        self.base = base
        self.timeout = timeout
        self.session = session
    }

    public func allocate(size: Int, sha256Hex: String, mime: String) async throws -> UInt32 {
        var request = URLRequest(url: base.appendingPathComponent("files"))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("\(size)", forHTTPHeaderField: "X-File-Size")
        request.setValue(sha256Hex, forHTTPHeaderField: "X-File-Sha256")
        request.setValue(mime, forHTTPHeaderField: "X-File-Mime")

        let body = try await perform(request, stage: "allocate")
        let text = String(decoding: body, as: UTF8.self)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        guard let fileId = UInt32(text), fileId > 0 else {
            throw FileTransferError("server returned an invalid file id \(text)", retryable: false)
        }
        return fileId
    }

    public func uploadChunk(fileId: UInt32, offset: Int, bytes: [UInt8]) async throws -> Int {
        var components = URLComponents(url: base.appendingPathComponent("files/\(fileId)"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "offset", value: "\(offset)")]
        guard let url = components?.url else {
            throw FileTransferError("cannot build the upload url", retryable: false)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = timeout
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(bytes)

        let body = try await perform(request, stage: "uploadChunk")
        let text = String(decoding: body, as: UTF8.self)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        guard let committed = Int(text), committed >= 0 else {
            throw FileTransferError("server returned an invalid offset \(text)", retryable: false)
        }
        return committed
    }

    public func downloadRange(fileId: UInt32, offset: Int, length: Int) async throws -> [UInt8] {
        var components = URLComponents(url: base.appendingPathComponent("files/\(fileId)"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "offset", value: "\(offset)"),
            URLQueryItem(name: "length", value: "\(length)")
        ]
        guard let url = components?.url else {
            throw FileTransferError("cannot build the download url", retryable: false)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")

        return try await perform(request, stage: "downloadRange")
    }

    /// Runs one request and maps the outcome onto the retry policy the transfer
    /// layer expects: 5xx/408/429 and transport failures are retryable, 4xx is not.
    private func perform(_ request: URLRequest, stage: String) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(
                        throwing: FileTransferError("\(stage) network failure: \(error.localizedDescription)", retryable: true)
                    )
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    continuation.resume(throwing: FileTransferError("\(stage): non-HTTP response", retryable: true))
                    return
                }
                guard (200..<300).contains(http.statusCode) else {
                    let retryable = http.statusCode >= 500 || http.statusCode == 408 || http.statusCode == 429
                    continuation.resume(
                        throwing: FileTransferError("\(stage) failed with HTTP \(http.statusCode)", retryable: retryable)
                    )
                    return
                }
                continuation.resume(returning: [UInt8](data ?? Data()))
            }
            task.resume()
        }
    }
}
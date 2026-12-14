/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HarmonygramCore

/// Binary HTTP carrier used for unary RPCs.
///
/// Uses the completion-handler API wrapped in a continuation instead of
/// `URLSession.data(for:)`: the async overload is not present on every
/// Foundation implementation, and CI compiles this target on Linux too.
public final class HttpTransport: FrameTransport, @unchecked Sendable {
    private let endpoint: URL
    private let timeout: TimeInterval
    private let session: URLSession

    public init(endpoint: URL, timeout: TimeInterval = 15, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.timeout = timeout
        self.session = session
    }

    public func send(_ payload: [UInt8]) async throws -> [UInt8] {
        var request = URLRequest(url: endpoint.appendingPathComponent("rpc"))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        request.httpBody = Data(payload)

        return try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    // DNS, reset, timeout: worth another attempt.
                    continuation.resume(
                        throwing: TransportError(
                            "network failure: \(error.localizedDescription)",
                            retryable: true
                        )
                    )
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    continuation.resume(throwing: TransportError("non-HTTP response", retryable: true))
                    return
                }
                guard http.statusCode == 200 else {
                    continuation.resume(
                        throwing: TransportError(
                            "rpc failed with HTTP \(http.statusCode)",
                            retryable: isRetryableStatus(http.statusCode),
                            statusCode: http.statusCode
                        )
                    )
                    return
                }
                continuation.resume(returning: [UInt8](data ?? Data()))
            }
            task.resume()
        }
    }

    public func close() {
        // Stateless carrier: each call owns its own request.
    }
}
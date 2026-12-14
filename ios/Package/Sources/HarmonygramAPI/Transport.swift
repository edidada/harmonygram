/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// Carrier failure with an explicit retryability verdict.
public struct TransportError: Error, Sendable, CustomStringConvertible {
    public let message: String
    public let retryable: Bool
    public let statusCode: Int

    public init(_ message: String, retryable: Bool, statusCode: Int = 0) {
        self.message = message
        self.retryable = retryable
        self.statusCode = statusCode
    }

    public var description: String { "TransportError(\(statusCode), retryable: \(retryable)): \(message)" }
}

/// Carrier-agnostic transport contract (HTTP today, WebSocket next).
public protocol FrameTransport: AnyObject, Sendable {
    func send(_ payload: [UInt8]) async throws -> [UInt8]
    func close()
}

/// HTTP statuses worth retrying: rate limits, timeouts and 5xx only.
public func isRetryableStatus(_ statusCode: Int) -> Bool {
    statusCode == 408 || statusCode == 425 || statusCode == 429 || statusCode >= 500
}
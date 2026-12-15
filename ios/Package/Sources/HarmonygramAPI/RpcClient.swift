/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation
import HarmonygramCore

/// Sleeps for the given number of milliseconds. Injected so retry tests run instantly.
public typealias Sleeper = @Sendable (Int) async -> Void

public let defaultSleeper: Sleeper = { milliseconds in
    guard milliseconds > 0 else { return }
    try? await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
}

/// Unary request/response client: frames a call, verifies the echoed msg_id,
/// and retries only what the policy marks as retryable.
public final class RpcClient: @unchecked Sendable {
    private let transport: FrameTransport
    private let ids: MsgIdGenerator
    private let policy: RetryPolicy
    private let sleeper: Sleeper
    private let randomDouble: @Sendable () -> Double

    public init(
        transport: FrameTransport,
        ids: MsgIdGenerator,
        policy: RetryPolicy = RetryPolicy(),
        sleeper: @escaping Sleeper = defaultSleeper,
        randomDouble: @escaping @Sendable () -> Double = { Double.random(in: 0...1) }
    ) {
        self.transport = transport
        self.ids = ids
        self.policy = policy
        self.sleeper = sleeper
        self.randomDouble = randomDouble
    }

    public func invoke(method: String, payload: [UInt8]) async throws -> [UInt8] {
        var attempt = 1
        while true {
            let requestId = try ids.next()
            do {
                let frame = BytesWriter()
                    .msgId(requestId)
                    .string(method)
                    .block(payload)
                    .finish()
                let response = try await transport.send(frame)
                let reader = BytesReader(response)
                let echoed = try reader.u64()
                let replyMethod = try reader.string()
                guard echoed == requestId else {
                    throw TransportError("reply id does not match the request id", retryable: false)
                }
                Logger.debug("RpcClient", "\(replyMethod) ok")
                return try reader.block()
            } catch {
                let failure = (error as? TransportError)
                    ?? TransportError("rpc \(method) failed: \(error.localizedDescription)", retryable: false)
                guard failure.retryable, policy.hasAttemptsLeft(attempt) else {
                    Logger.error("RpcClient", "\(method) failed after \(attempt) attempt(s): \(failure.message)")
                    throw failure
                }
                let backoff = policy.delayMillis(attempt: attempt, random: randomDouble)
                Logger.warn("RpcClient", "\(method) retry \(attempt) in \(backoff)ms: \(failure.message)")
                await sleeper(backoff)
                attempt += 1
            }
        }
    }
}
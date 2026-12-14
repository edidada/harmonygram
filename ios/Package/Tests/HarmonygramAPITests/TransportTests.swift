/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
import HarmonygramAPI
import HarmonygramCore

private final class EchoTransport: FrameTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var remainingFailures: Int
    private let failure: TransportError
    private(set) var calls = 0

    init(failures: Int = 0, failure: TransportError = TransportError("boom", retryable: true)) {
        self.remainingFailures = failures
        self.failure = failure
    }

    func send(_ payload: [UInt8]) async throws -> [UInt8] {
        lock.lock()
        calls += 1
        let shouldFail = remainingFailures > 0
        if shouldFail {
            remainingFailures -= 1
        }
        lock.unlock()
        if shouldFail {
            throw failure
        }
        // Reply: same msg_id, method name, then the payload block.
        let header = BytesReader(payload)
        let id = try header.u64()
        let method = try header.string()
        let body = try header.block()
        return BytesWriter().msgId(id).string(method).block(body).finish()
    }

    func close() {}
}

final class TransportTests: XCTestCase {
    private func makePolicy(attempts: Int = 3) -> RetryPolicy {
        RetryPolicy(maxAttempts: attempts, baseDelayMs: 100, maxDelayMs: 1_000, jitterRatio: 0)
    }

    func testRetryPolicyBacksOffExponentiallyAndCaps() {
        let policy = makePolicy(attempts: 6)
        let delays = (1...5).map { policy.delayMillis(attempt: $0, random: { 0.5 }) }
        XCTAssertEqual(delays, [100, 200, 400, 800, 1_000])
        XCTAssertFalse(policy.hasAttemptsLeft(6))
        XCTAssertTrue(policy.hasAttemptsLeft(1))
    }

    func testRetryPolicyJitterStaysInBand() {
        let policy = RetryPolicy(maxAttempts: 3, baseDelayMs: 1000, maxDelayMs: 1000, jitterRatio: 0.2)
        XCTAssertEqual(policy.delayMillis(attempt: 1, random: { 0 }), 800)
        XCTAssertEqual(policy.delayMillis(attempt: 1, random: { 1 }), 1200)
        XCTAssertEqual(policy.delayMillis(attempt: 1, random: { 0.5 }), 1000)
    }

    func testRetryPolicyClampsInvalidConfiguration() {
        let policy = RetryPolicy(maxAttempts: 0, baseDelayMs: 0, maxDelayMs: 0, jitterRatio: 5)
        XCTAssertEqual(policy.maxAttempts, 1)
        XCTAssertEqual(policy.baseDelayMs, 1)
        XCTAssertEqual(policy.jitterRatio, 1)
        XCTAssertGreaterThan(policy.delayMillis(attempt: 1, random: { 0.5 }), 0)
    }

    func testRetryableStatuses() {
        XCTAssertTrue(isRetryableStatus(408))
        XCTAssertTrue(isRetryableStatus(429))
        XCTAssertTrue(isRetryableStatus(503))
        XCTAssertFalse(isRetryableStatus(400))
        XCTAssertFalse(isRetryableStatus(401))
        XCTAssertFalse(isRetryableStatus(404))
    }

    func testRpcSucceedsWithoutRetry() async throws {
        let transport = EchoTransport()
        let client = RpcClient(
            transport: transport,
            ids: MsgIdGenerator(nowMs: { 1_797_323_520_000 }),
            policy: makePolicy(),
            sleeper: { _ in },
            randomDouble: { 0.5 }
        )
        let reply = try await client.invoke(method: "auth.sendCode", payload: [1, 2, 3])
        XCTAssertEqual(reply, [1, 2, 3])
        XCTAssertEqual(transport.calls, 1)
    }

    func testTransientFailureIsRetried() async throws {
        let transport = EchoTransport(failures: 2)
        let client = RpcClient(
            transport: transport,
            ids: MsgIdGenerator(nowMs: { 1_797_323_520_000 }),
            policy: makePolicy(),
            sleeper: { _ in },
            randomDouble: { 0.5 }
        )
        let reply = try await client.invoke(method: "messages.sendMessage", payload: [9])
        XCTAssertEqual(reply, [9])
        XCTAssertEqual(transport.calls, 3)
    }

    func testPermanentFailureIsNotRetried() async {
        let transport = EchoTransport(
            failures: 5,
            failure: TransportError("bad auth key", retryable: false, statusCode: 401)
        )
        let client = RpcClient(
            transport: transport,
            ids: MsgIdGenerator(nowMs: { 1_797_323_520_000 }),
            policy: makePolicy(),
            sleeper: { _ in },
            randomDouble: { 0.5 }
        )
        do {
            _ = try await client.invoke(method: "auth.signIn", payload: [])
            XCTFail("expected the call to fail")
        } catch let error as TransportError {
            XCTAssertFalse(error.retryable)
            XCTAssertEqual(error.statusCode, 401)
            XCTAssertEqual(transport.calls, 1)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testExhaustedRetriesSurfaceLastFailure() async {
        let transport = EchoTransport(failures: 10)
        let client = RpcClient(
            transport: transport,
            ids: MsgIdGenerator(nowMs: { 1_797_323_520_000 }),
            policy: makePolicy(attempts: 3),
            sleeper: { _ in },
            randomDouble: { 0.5 }
        )
        do {
            _ = try await client.invoke(method: "updates.getState", payload: [])
            XCTFail("expected the call to fail")
        } catch {
            XCTAssertEqual(transport.calls, 3)
        }
    }
}
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// Exponential backoff with jitter.
///
/// Unlike the ArkTS version this initialiser clamps instead of throwing: a
/// misconfigured client should still be able to send a message rather than fail
/// at launch. Invalid values are pulled into range and the tests pin that down.
public struct RetryPolicy: Sendable {
    public let maxAttempts: Int
    public let baseDelayMs: Int
    public let maxDelayMs: Int
    public let jitterRatio: Double

    public init(
        maxAttempts: Int = 3,
        baseDelayMs: Int = 400,
        maxDelayMs: Int = 8000,
        jitterRatio: Double = 0.2
    ) {
        self.maxAttempts = max(1, maxAttempts)
        let base = max(1, baseDelayMs)
        self.baseDelayMs = base
        self.maxDelayMs = max(base, maxDelayMs)
        self.jitterRatio = min(max(jitterRatio, 0), 1)
    }

    /// `attempt` is 1-based: the delay before the first retry is `baseDelayMs`.
    ///
    /// Doubling happens in a loop instead of `pow` so the file needs no platform
    /// math library — the CI compiles and runs this target on Linux.
    public func delayMillis(attempt: Int, random: () -> Double) -> Int {
        let safeAttempt = max(1, attempt)
        let ceiling = Double(maxDelayMs)
        var delay = Double(baseDelayMs)
        var step = 1
        while step < safeAttempt && delay < ceiling {
            delay *= 2
            step += 1
        }
        delay = min(delay, ceiling)
        let spread = delay * jitterRatio
        let offset = (random() * 2 - 1) * spread
        return max(0, Int((delay + offset).rounded()))
    }

    public func hasAttemptsLeft(_ attempt: Int) -> Bool {
        attempt < maxAttempts
    }
}
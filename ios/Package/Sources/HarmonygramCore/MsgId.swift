/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

public struct ClockSkewError: Error, CustomStringConvertible, Equatable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String { "ClockSkewError: \(message)" }
}

/// Generates strictly increasing client message ids.
///
/// Layout matches the ArkTS implementation exactly:
/// `hi` = seconds since the epoch, `lo` = per-second counter * 4.
public final class MsgIdGenerator {
    public static let clockWindowSeconds: Int64 = 300
    private static let alignment: UInt32 = 4
    private static let maxCounterPerSecond: UInt32 = UInt32.max / alignment

    private let nowMs: () -> Int64
    private var lastHi: UInt32 = 0
    private var counter: UInt32 = 0
    private var offsetSeconds: Int64 = 0

    public init(nowMs: @escaping () -> Int64) {
        self.nowMs = nowMs
    }

    public convenience init(now: @escaping () -> Date) {
        self.init(nowMs: { Int64(now().timeIntervalSince1970 * 1000) })
    }

    private func serverNowSeconds() -> Int64 {
        nowMs() / 1000 + offsetSeconds
    }

    public func next() throws -> MsgId {
        let seconds = serverNowSeconds()
        guard seconds >= 0, seconds <= Int64(UInt32.max) else {
            throw ClockSkewError("system clock is outside the 32-bit seconds range")
        }
        if seconds < Int64(lastHi) {
            throw ClockSkewError(
                "clock moved backwards by \(Int64(lastHi) - seconds)s; refusing to mint a non-monotonic id"
            )
        }
        if seconds == Int64(lastHi) {
            counter += 1
        } else {
            lastHi = UInt32(seconds)
            counter = 0
        }
        guard counter <= MsgIdGenerator.maxCounterPerSecond else {
            throw ProtocolError("msg_id counter exhausted within one second")
        }
        return MsgId(hi: lastHi, lo: counter * MsgIdGenerator.alignment)
    }

    /// Folds an id observed from the network into the generator, learning the
    /// server/local clock offset so a drifting device still mints valid ids.
    public func observe(_ id: MsgId) throws {
        let localSeconds = nowMs() / 1000
        let skew = abs(Int64(id.hi) - localSeconds)
        if skew > MsgIdGenerator.clockWindowSeconds {
            throw ClockSkewError(
                "peer msg_id is \(skew)s away from the local clock (limit \(MsgIdGenerator.clockWindowSeconds)s)"
            )
        }
        offsetSeconds = Int64(id.hi) - localSeconds
        if id.hi > lastHi {
            lastHi = id.hi
            counter = id.lo / MsgIdGenerator.alignment
        } else if id.hi == lastHi {
            counter = max(counter, id.lo / MsgIdGenerator.alignment)
        }
    }
}
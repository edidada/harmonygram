/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// 64-bit message identifier carried as two unsigned 32-bit halves.
///
/// `UInt64` would be simpler, but the halves keep this type byte-identical to
/// the ArkTS `{ hi, lo }` representation and to the two INTEGER columns in
/// SQLite, which is what every client persists.
public struct MsgId: Hashable, Codable, Comparable, Sendable {
    public let hi: UInt32
    public let lo: UInt32

    public init(hi: UInt32, lo: UInt32) {
        self.hi = hi
        self.lo = lo
    }

    public static func < (lhs: MsgId, rhs: MsgId) -> Bool {
        if lhs.hi != rhs.hi {
            return lhs.hi < rhs.hi
        }
        return lhs.lo < rhs.lo
    }

    /// Seconds since the Unix epoch encoded in the high half.
    public var seconds: Int64 { Int64(hi) }

    public var description: String { "\(hi):\(lo)" }
}

public func compareMsgId(_ lhs: MsgId, _ rhs: MsgId) -> Int {
    if lhs == rhs { return 0 }
    return lhs < rhs ? -1 : 1
}

public func isMsgIdAfter(_ candidate: MsgId, _ pivot: MsgId) -> Bool {
    candidate > pivot
}
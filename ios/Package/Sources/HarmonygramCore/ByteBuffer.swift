/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// Raised for any malformed or truncated HGTP/1 frame.
public struct ProtocolError: Error, CustomStringConvertible, Equatable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String { "ProtocolError: \(message)" }
}

/// Little-endian, length-prefixed encoder. Mirrors `commons/core/.../Bytes.ts`.
public final class BytesWriter {
    private var storage: [UInt8] = []

    public init() {}

    public var count: Int { storage.count }

    @discardableResult
    public func u8(_ value: UInt8) -> BytesWriter {
        storage.append(value)
        return self
    }

    @discardableResult
    public func u32(_ value: UInt32) -> BytesWriter {
        for index in 0..<4 {
            storage.append(UInt8(truncatingIfNeeded: value >> (8 * index)))
        }
        return self
    }

    @discardableResult
    public func i32(_ value: Int32) -> BytesWriter {
        u32(UInt32(bitPattern: value))
    }

    @discardableResult
    public func u64(hi: UInt32, lo: UInt32) -> BytesWriter {
        u32(lo)
        return u32(hi)
    }

    @discardableResult
    public func msgId(_ id: MsgId) -> BytesWriter {
        u64(hi: id.hi, lo: id.lo)
    }

    /// LEB128 variable length integer.
    @discardableResult
    public func varUint(_ value: UInt64) -> BytesWriter {
        var rest = value
        repeat {
            var byte = UInt8(truncatingIfNeeded: rest & 0x7f)
            rest >>= 7
            if rest > 0 {
                byte |= 0x80
            }
            storage.append(byte)
        } while rest > 0
        return self
    }

    @discardableResult
    public func raw(_ bytes: [UInt8]) -> BytesWriter {
        storage.append(contentsOf: bytes)
        return self
    }

    /// Length-prefixed raw byte block.
    @discardableResult
    public func block(_ bytes: [UInt8]) -> BytesWriter {
        varUint(UInt64(bytes.count))
        return raw(bytes)
    }

    /// Length-prefixed UTF-8 text.
    @discardableResult
    public func string(_ text: String) -> BytesWriter {
        block(Array(text.utf8))
    }

    public func finish() -> [UInt8] { storage }

    public func hexString() -> String {
        storage.map { String(format: "%02x", $0) }.joined()
    }
}

/// Strict reader: every overrun is a `ProtocolError`, never a silent default.
public final class BytesReader {
    private let source: [UInt8]
    private var offset = 0

    public init(_ source: [UInt8]) {
        self.source = source
    }

    public init(hex: String) {
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            let pair = String(hex[index..<next])
            if let byte = UInt8(pair, radix: 16) {
                bytes.append(byte)
            }
            index = next
        }
        self.source = bytes
    }

    public var remaining: Int { source.count - offset }

    public func u8() throws -> UInt8 {
        try require(1)
        let value = source[offset]
        offset += 1
        return value
    }

    public func u32() throws -> UInt32 {
        try require(4)
        var value: UInt32 = 0
        for index in 0..<4 {
            value |= UInt32(source[offset + index]) << (8 * index)
        }
        offset += 4
        return value
    }

    public func i32() throws -> Int32 {
        Int32(bitPattern: try u32())
    }

    public func u64() throws -> MsgId {
        let lo = try u32()
        let hi = try u32()
        return MsgId(hi: hi, lo: lo)
    }

    public func varUint() throws -> UInt64 {
        var result: UInt64 = 0
        var factor: UInt64 = 1
        for _ in 0..<8 {
            let byte = try u8()
            result += UInt64(byte & 0x7f) * factor
            if byte & 0x80 == 0 {
                return result
            }
            factor *= 0x80
        }
        throw ProtocolError("varUint too long")
    }

    /// Everything not consumed yet. Used by wire-format tests.
    public func rest() -> [UInt8] {
        Array(source[offset...])
    }

    public func block() throws -> [UInt8] {
        let size = Int(try varUint())
        try require(size)
        let slice = Array(source[offset..<(offset + size)])
        offset += size
        return slice
    }

    public func string() throws -> String {
        let bytes = try block()
        guard let text = String(bytes: bytes, encoding: .utf8) else {
            throw ProtocolError("invalid UTF-8 in string field")
        }
        return text
    }

    private func require(_ extra: Int) throws {
        guard offset + extra <= source.count else {
            throw ProtocolError(
                "truncated frame: need \(extra) byte(s) at offset \(offset), have \(source.count)"
            )
        }
    }
}
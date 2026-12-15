/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Lowercase hex, the notation the shared vector file and the skipped-key map
/// use. Kept internal so the library never depends on a test-only helper.
func hexLower(_ bytes: [UInt8]) -> String {
    var out = ""
    out.reserveCapacity(bytes.count * 2)
    for byte in bytes {
        out += String(format: "%02x", byte)
    }
    return out
}

/// Incremental SHA-256 (FIPS 180-4).
///
/// The file service needs a digest computed while streaming — a 2 GB video must
/// never be held in memory just to be hashed. This mirrors
/// `commons/core/src/main/ets/crypto/Sha256.ts` byte for byte, and both are
/// pinned by the `sha256` section of `spec/hgtp1-vectors.json`.
public struct Sha256 {
    private var hasher = SHA256()
    private var finalized = false

    public init() {}

    public mutating func update(_ bytes: [UInt8]) throws {
        guard !finalized else {
            throw ProtocolError("sha256 context already finalized")
        }
        hasher.update(data: Data(bytes))
    }

    public mutating func digest() throws -> [UInt8] {
        guard !finalized else {
            throw ProtocolError("sha256 context already finalized")
        }
        finalized = true
        return [UInt8](hasher.finalize())
    }

    public mutating func hexDigest() throws -> String {
        hexLower(try digest())
    }
}

/// One-shot digest, for small buffers and for tests.
public func sha256Hex(_ bytes: [UInt8]) -> String {
    hexLower([UInt8](SHA256.hash(data: Data(bytes))))
}
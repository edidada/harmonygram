/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation
@testable import HarmonygramCore

#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Fixed 32-byte secret for a seed, identical to `secretKey(seed)` in the ArkTS
/// test support so both clients feed X25519 the same bytes.
func scriptedSecretKey(_ seed: Int) -> [UInt8] {
    (0..<32).map { UInt8(truncatingIfNeeded: seed * 31 + $0 * 7) }
}

func scriptedKeyPair(_ secret: [UInt8]) throws -> DhKeyPair {
    let key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(secret))
    return DhKeyPair(
        privateKey: [UInt8](key.rawRepresentation),
        publicKey: [UInt8](key.publicKey.rawRepresentation)
    )
}

func scriptedKeyPair(seed: Int) throws -> DhKeyPair {
    try scriptedKeyPair(scriptedSecretKey(seed))
}

/// DH primitives that hand out a fixed list of key pairs.
///
/// `generateKeyPair` throws once the queue is empty: a test that unexpectedly
/// needs one more ratchet step should fail loudly instead of inventing a key and
/// quietly producing different bytes.
final class ScriptedDh: FullRatchetPrimitives, @unchecked Sendable {
    private let symmetric = CryptoKitPrimitives()
    private let curve = CryptoKitFullPrimitives()
    private let pairs: [DhKeyPair]
    private var cursor = 0

    var remaining: Int { pairs.count - cursor }

    init(seeds: [Int]) {
        pairs = seeds.compactMap { try? scriptedKeyPair(seed: $0) }
    }

    init(pairs: [DhKeyPair]) {
        self.pairs = pairs
    }

    func generateKeyPair() throws -> DhKeyPair {
        guard cursor < pairs.count else {
            throw ProtocolError("scripted DH ran out of key pairs")
        }
        defer { cursor += 1 }
        return pairs[cursor]
    }

    func dh(privateKey: [UInt8], publicKey: [UInt8]) throws -> [UInt8] {
        try curve.dh(privateKey: privateKey, publicKey: publicKey)
    }

    func hmacSHA256(key: [UInt8], data: [UInt8]) -> [UInt8] {
        symmetric.hmacSHA256(key: key, data: data)
    }

    func hkdfSHA256(ikm: [UInt8], salt: [UInt8], info: [UInt8], length: Int) -> [UInt8] {
        symmetric.hkdfSHA256(ikm: ikm, salt: salt, info: info, length: length)
    }

    func seal(key: [UInt8], nonce: [UInt8], plaintext: [UInt8], aad: [UInt8]) throws -> [UInt8] {
        try symmetric.seal(key: key, nonce: nonce, plaintext: plaintext, aad: aad)
    }

    func open(key: [UInt8], nonce: [UInt8], ciphertext: [UInt8], aad: [UInt8]) throws -> [UInt8] {
        try symmetric.open(key: key, nonce: nonce, ciphertext: ciphertext, aad: aad)
    }
}
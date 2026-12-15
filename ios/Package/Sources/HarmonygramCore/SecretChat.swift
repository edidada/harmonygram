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

/// Cryptographic primitives the ratchet needs.
///
/// Injected rather than imported directly so the state machine is testable with
/// a deterministic fake, and so the same algebra can be checked against the
/// ArkTS implementation through the shared vectors.
public protocol RatchetPrimitives: Sendable {
    func hmacSHA256(key: [UInt8], data: [UInt8]) -> [UInt8]
    func hkdfSHA256(ikm: [UInt8], salt: [UInt8], info: [UInt8], length: Int) -> [UInt8]
    func seal(key: [UInt8], nonce: [UInt8], plaintext: [UInt8], aad: [UInt8]) throws -> [UInt8]
    func open(key: [UInt8], nonce: [UInt8], ciphertext: [UInt8], aad: [UInt8]) throws -> [UInt8]
}

/// Production primitives: CryptoKit on Apple platforms, swift-crypto elsewhere.
public struct CryptoKitPrimitives: RatchetPrimitives {
    public init() {}

    public func hmacSHA256(key: [UInt8], data: [UInt8]) -> [UInt8] {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(data), using: SymmetricKey(data: Data(key)))
        return [UInt8](mac)
    }

    public func hkdfSHA256(ikm: [UInt8], salt: [UInt8], info: [UInt8], length: Int) -> [UInt8] {
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(ikm)),
            salt: Data(salt),
            info: Data(info),
            outputByteCount: length
        )
        return derived.withUnsafeBytes { [UInt8]($0) }
    }

    public func seal(key: [UInt8], nonce: [UInt8], plaintext: [UInt8], aad: [UInt8]) throws -> [UInt8] {
        let box = try AES.GCM.seal(
            Data(plaintext),
            using: SymmetricKey(data: Data(key)),
            nonce: try AES.GCM.Nonce(data: Data(nonce)),
            authenticating: Data(aad)
        )
        return [UInt8](box.ciphertext) + [UInt8](box.tag)
    }

    public func open(key: [UInt8], nonce: [UInt8], ciphertext: [UInt8], aad: [UInt8]) throws -> [UInt8] {
        guard ciphertext.count >= 16 else {
            throw ProtocolError("ciphertext shorter than the GCM tag")
        }
        let body = Array(ciphertext.prefix(ciphertext.count - 16))
        let tag = Array(ciphertext.suffix(16))
        let box = try AES.GCM.SealedBox(
            nonce: try AES.GCM.Nonce(data: Data(nonce)),
            ciphertext: Data(body),
            tag: Data(tag)
        )
        let plaintext = try AES.GCM.open(box, using: SymmetricKey(data: Data(key)), authenticating: Data(aad))
        return [UInt8](plaintext)
    }
}

public enum SecretRole: String, Sendable {
    case initiator
    case responder
}

public let secretVersion: UInt8 = 1
/// How far ahead of the expected counter an envelope may arrive.
public let maxSkip = 2000

private let chainMessageKey: UInt8 = 0x01
private let chainNextKey: UInt8 = 0x02

public struct ChainStep: Sendable {
    public let messageKey: [UInt8]
    public let nextChainKey: [UInt8]
}

public struct SessionKeys: Sendable {
    public let initiator: [UInt8]
    public let responder: [UInt8]
}

private func ascii(_ text: String) -> [UInt8] {
    var out: [UInt8] = []
    for scalar in text.unicodeScalars {
        out.append(UInt8(scalar.value))
    }
    return out
}

/// Message key for this step plus the chain key for the next one.
public func advanceChain(_ chainKey: [UInt8], _ primitives: RatchetPrimitives) throws -> ChainStep {
    guard chainKey.count == 32 else {
        throw ProtocolError("chain key must be 32 bytes")
    }
    return ChainStep(
        messageKey: primitives.hmacSHA256(key: chainKey, data: [chainMessageKey]),
        nextChainKey: primitives.hmacSHA256(key: chainKey, data: [chainNextKey])
    )
}

/// Turns an X25519 shared secret into the two directional chain keys.
public func deriveSessionKeys(
    sharedSecret: [UInt8],
    salt: [UInt8],
    _ primitives: RatchetPrimitives
) throws -> SessionKeys {
    guard sharedSecret.count == 32 else {
        throw ProtocolError("shared secret must be 32 bytes")
    }
    let root = primitives.hkdfSHA256(
        ikm: sharedSecret,
        salt: salt,
        info: ascii("hgtp1-secret-root-v1"),
        length: 32
    )
    return SessionKeys(
        initiator: primitives.hkdfSHA256(ikm: root, salt: salt, info: ascii("hgtp1-secret-i2r-v1"), length: 32),
        responder: primitives.hkdfSHA256(ikm: root, salt: salt, info: ascii("hgtp1-secret-r2i-v1"), length: 32)
    )
}

/// Sealed message as it appears on the wire inside a secret chat.
public struct SecretEnvelope: Hashable, Sendable {
    public let version: UInt8
    public let sessionId: UInt32
    public let counter: UInt32
    public let nonce: [UInt8]
    public let ciphertext: [UInt8]

    public init(version: UInt8, sessionId: UInt32, counter: UInt32, nonce: [UInt8], ciphertext: [UInt8]) {
        self.version = version
        self.sessionId = sessionId
        self.counter = counter
        self.nonce = nonce
        self.ciphertext = ciphertext
    }
}

/// 12-byte nonce: session id and counter little endian. Deterministic on purpose —
/// that is what lets both clients be checked against the same vectors.
public func nonceFor(sessionId: UInt32, counter: UInt32) -> [UInt8] {
    var nonce = [UInt8](repeating: 0, count: 12)
    for index in 0..<4 {
        nonce[index] = UInt8(truncatingIfNeeded: sessionId >> (8 * UInt32(index)))
        nonce[4 + index] = UInt8(truncatingIfNeeded: counter >> (8 * UInt32(index)))
    }
    return nonce
}

/// Additional data bound into the tag: version, session id, counter.
public func aadFor(sessionId: UInt32, counter: UInt32) -> [UInt8] {
    var aad: [UInt8] = [secretVersion]
    for index in 0..<4 {
        aad.append(UInt8(truncatingIfNeeded: sessionId >> (8 * UInt32(index))))
    }
    for index in 0..<4 {
        aad.append(UInt8(truncatingIfNeeded: counter >> (8 * UInt32(index))))
    }
    return aad
}

public func writeSecretEnvelope(_ writer: BytesWriter, _ envelope: SecretEnvelope) {
    writer.u8(envelope.version)
        .u32(envelope.sessionId)
        .u32(envelope.counter)
        .block(envelope.nonce)
        .block(envelope.ciphertext)
}

public func readSecretEnvelope(_ reader: BytesReader) throws -> SecretEnvelope {
    let version = try reader.u8()
    guard version == secretVersion else {
        throw ProtocolError("unsupported secret envelope version \(version)")
    }
    let sessionId = try reader.u32()
    let counter = try reader.u32()
    let nonce = try reader.block()
    guard nonce.count == 12 else {
        throw ProtocolError("secret envelope nonce must be 12 bytes")
    }
    let ciphertext = try reader.block()
    guard ciphertext.count >= 16 else {
        throw ProtocolError("secret envelope ciphertext shorter than a GCM tag")
    }
    return SecretEnvelope(version: version, sessionId: sessionId, counter: counter, nonce: nonce, ciphertext: ciphertext)
}

/// One direction-safe ratchet session.
///
/// The initiator seals on `i2r` and opens on `r2i`; the responder mirrors that.
/// A single shared chain would let two simultaneous messages reuse a key, which
/// is exactly how GCM gets broken in the wild.
///
/// Scope, stated plainly: chain ratchet only. No DH ratchet step, so no
/// post-compromise security; skipped keys live in memory; not audited.
public final class SecretChatSession {
    public let sessionId: UInt32
    private let primitives: RatchetPrimitives
    private var sendChain: [UInt8]
    private var receiveChain: [UInt8]
    private var sendCounterValue: UInt32 = 0
    private var receiveCounterValue: UInt32 = 0
    private var skipped: [UInt32: [UInt8]] = [:]

    private init(sessionId: UInt32, primitives: RatchetPrimitives, sendChain: [UInt8], receiveChain: [UInt8]) {
        self.sessionId = sessionId
        self.primitives = primitives
        self.sendChain = sendChain
        self.receiveChain = receiveChain
    }

    public static func fromSharedSecret(
        sessionId: UInt32,
        sharedSecret: [UInt8],
        salt: [UInt8],
        role: SecretRole,
        primitives: RatchetPrimitives = CryptoKitPrimitives()
    ) throws -> SecretChatSession {
        let keys = try deriveSessionKeys(sharedSecret: sharedSecret, salt: salt, primitives)
        return SecretChatSession(
            sessionId: sessionId,
            primitives: primitives,
            sendChain: role == .initiator ? keys.initiator : keys.responder,
            receiveChain: role == .initiator ? keys.responder : keys.initiator
        )
    }

    public var pendingSendCounter: UInt32 { sendCounterValue }
    public var pendingReceiveCounter: UInt32 { receiveCounterValue }
    public var skippedCount: Int { skipped.count }

    /// Seals `plaintext` and advances the sending chain.
    public func encrypt(_ plaintext: [UInt8]) throws -> SecretEnvelope {
        let counter = sendCounterValue
        let step = try advanceChain(sendChain, primitives)
        sendChain = step.nextChainKey
        sendCounterValue = counter + 1

        let nonce = nonceFor(sessionId: sessionId, counter: counter)
        let aad = aadFor(sessionId: sessionId, counter: counter)
        let ciphertext = try primitives.seal(key: step.messageKey, nonce: nonce, plaintext: plaintext, aad: aad)
        return SecretEnvelope(version: secretVersion, sessionId: sessionId, counter: counter, nonce: nonce, ciphertext: ciphertext)
    }

    /// Opens an envelope, tolerating out-of-order delivery within `maxSkip`.
    public func decrypt(_ envelope: SecretEnvelope) throws -> [UInt8] {
        guard envelope.sessionId == sessionId else {
            throw ProtocolError("secret envelope belongs to another session")
        }
        let aad = aadFor(sessionId: sessionId, counter: envelope.counter)

        // Skipped keys are the counters we already walked past, so this check has
        // to come before the range guard — otherwise reordering would look like a
        // replay.
        if let stored = skipped[envelope.counter] {
            let plaintext = try primitives.open(key: stored, nonce: envelope.nonce, ciphertext: envelope.ciphertext, aad: aad)
            skipped.removeValue(forKey: envelope.counter)
            return plaintext
        }

        guard envelope.counter >= receiveCounterValue else {
            throw ProtocolError("secret envelope \(envelope.counter) is a replay or too old")
        }
        guard envelope.counter - receiveCounterValue <= UInt32(maxSkip) else {
            throw ProtocolError("secret envelope \(envelope.counter) is too far ahead")
        }

        var chain = receiveChain
        var counter = receiveCounterValue
        var messageKey: [UInt8]?
        while counter <= envelope.counter {
            let step = try advanceChain(chain, primitives)
            if counter == envelope.counter {
                messageKey = step.messageKey
            } else {
                guard skipped.count < maxSkip else {
                    throw ProtocolError("skipped key store is full")
                }
                skipped[counter] = step.messageKey
            }
            chain = step.nextChainKey
            counter += 1
        }
        receiveChain = chain
        receiveCounterValue = envelope.counter + 1

        guard let key = messageKey else {
            throw ProtocolError("internal ratchet error: no message key produced")
        }
        return try primitives.open(key: key, nonce: envelope.nonce, ciphertext: envelope.ciphertext, aad: aad)
    }
}
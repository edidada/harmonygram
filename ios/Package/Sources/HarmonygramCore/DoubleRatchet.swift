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

/// Double Ratchet (DH + symmetric chains), the Signal construction.
///
/// What the chain-only ratchet in `SecretChat.swift` cannot do, and this one can:
/// **post-compromise security**. Every time a new ratchet public key arrives
/// both sides mix a fresh X25519 output into the root key, so an attacker who
/// learned the whole state at time T cannot read messages after the next ratchet
/// step — their root key is stale and the DH output that would advance it needs
/// a private key they never held.
///
/// Honest scope: no header encryption, no X3DH prekey bundle (the caller
/// supplies the initial shared secret), skipped keys are in memory only, and
/// none of this has been audited. What it does implement is the full DH ratchet
/// with the same skip window and replay rules as the chain-only version, and it
/// is pinned against ArkTS by the `ratchet` section of the shared vectors.

public struct DhKeyPair: Equatable, Sendable {
    public let privateKey: [UInt8]
    public let publicKey: [UInt8]

    public init(privateKey: [UInt8], publicKey: [UInt8]) {
        self.privateKey = privateKey
        self.publicKey = publicKey
    }
}

public protocol DhPrimitives: Sendable {
    func generateKeyPair() throws -> DhKeyPair
    /// X25519(privateKey, publicKey) -> 32-byte shared secret.
    func dh(privateKey: [UInt8], publicKey: [UInt8]) throws -> [UInt8]
}

public protocol FullRatchetPrimitives: RatchetPrimitives, DhPrimitives {}

/// Production primitives: CryptoKit / swift-crypto for both the AEAD and X25519.
public struct CryptoKitFullPrimitives: FullRatchetPrimitives {
    private let symmetric = CryptoKitPrimitives()

    public init() {}

    public func hmacSHA256(key: [UInt8], data: [UInt8]) -> [UInt8] {
        symmetric.hmacSHA256(key: key, data: data)
    }

    public func hkdfSHA256(ikm: [UInt8], salt: [UInt8], info: [UInt8], length: Int) -> [UInt8] {
        symmetric.hkdfSHA256(ikm: ikm, salt: salt, info: info, length: length)
    }

    public func seal(key: [UInt8], nonce: [UInt8], plaintext: [UInt8], aad: [UInt8]) throws -> [UInt8] {
        try symmetric.seal(key: key, nonce: nonce, plaintext: plaintext, aad: aad)
    }

    public func open(key: [UInt8], nonce: [UInt8], ciphertext: [UInt8], aad: [UInt8]) throws -> [UInt8] {
        try symmetric.open(key: key, nonce: nonce, ciphertext: ciphertext, aad: aad)
    }

    public func generateKeyPair() throws -> DhKeyPair {
        let key = Curve25519.KeyAgreement.PrivateKey()
        return DhKeyPair(
            privateKey: [UInt8](key.rawRepresentation),
            publicKey: [UInt8](key.publicKey.rawRepresentation)
        )
    }

    public func dh(privateKey: [UInt8], publicKey: [UInt8]) throws -> [UInt8] {
        guard privateKey.count == ratchetKeyBytes else {
            throw ProtocolError("X25519 private key must be 32 bytes")
        }
        guard publicKey.count == ratchetKeyBytes else {
            throw ProtocolError("X25519 public key must be 32 bytes")
        }
        let local = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(privateKey))
        let remote = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: Data(publicKey))
        let shared = try local.sharedSecretFromKeyAgreement(with: remote)
        return shared.withUnsafeBytes { [UInt8]($0) }
    }
}

public let ratchetVersion: UInt8 = 2
public let ratchetKeyBytes = 32
public let ratchetMaxSkip = 2000
/// Hard cap on stored message keys, independent of the per-chain window.
public let ratchetMaxStoredKeys = 1000

private let ratchetInfoRoot = "hgtp1-double-ratchet-root-v1"
private let ratchetChainMessageKey: UInt8 = 0x01
private let ratchetChainNextKey: UInt8 = 0x02

private func ratchetAscii(_ text: String) -> [UInt8] {
    var out: [UInt8] = []
    for scalar in text.unicodeScalars {
        out.append(UInt8(scalar.value))
    }
    return out
}

private func ratchetSessionSalt(_ sessionId: UInt32) -> [UInt8] {
    var salt = [UInt8](repeating: 0, count: 8)
    for index in 0..<4 {
        salt[index] = UInt8(truncatingIfNeeded: sessionId >> (8 * UInt32(index)))
    }
    return salt
}

/// Twelve-byte deterministic nonce; uniqueness comes from the counter.
public func ratchetNonce(sessionId: UInt32, counter: UInt32) -> [UInt8] {
    var nonce = [UInt8](repeating: 0, count: 12)
    for index in 0..<4 {
        nonce[index] = UInt8(truncatingIfNeeded: sessionId >> (8 * UInt32(index)))
        nonce[4 + index] = UInt8(truncatingIfNeeded: counter >> (8 * UInt32(index)))
    }
    return nonce
}

public struct RatchetHeader: Equatable, Sendable {
    public let version: UInt8
    public let sessionId: UInt32
    /// Sender's current ratchet public key.
    public let publicKey: [UInt8]
    /// How many messages that sender put on the previous chain.
    public let previousChainLength: UInt32
    public let counter: UInt32

    public init(version: UInt8, sessionId: UInt32, publicKey: [UInt8], previousChainLength: UInt32, counter: UInt32) {
        self.version = version
        self.sessionId = sessionId
        self.publicKey = publicKey
        self.previousChainLength = previousChainLength
        self.counter = counter
    }
}

/// AAD binds every header field, so a rewritten header cannot authenticate.
public func ratchetAad(_ header: RatchetHeader) -> [UInt8] {
    let writer = BytesWriter()
    writeRatchetHeader(writer, header)
    return writer.finish()
}

public func writeRatchetHeader(_ writer: BytesWriter, _ header: RatchetHeader) {
    _ = writer
        .u8(header.version)
        .u32(header.sessionId)
        .u32(header.previousChainLength)
        .u32(header.counter)
        .block(header.publicKey)
}

public func readRatchetHeader(_ reader: BytesReader) throws -> RatchetHeader {
    let version = try reader.u8()
    guard version == ratchetVersion else {
        throw ProtocolError("unsupported ratchet header version \(version)")
    }
    let sessionId = try reader.u32()
    let previousChainLength = try reader.u32()
    let counter = try reader.u32()
    let publicKey = try reader.block()
    guard publicKey.count == ratchetKeyBytes else {
        throw ProtocolError("ratchet public key must be \(ratchetKeyBytes) bytes")
    }
    return RatchetHeader(
        version: version,
        sessionId: sessionId,
        publicKey: publicKey,
        previousChainLength: previousChainLength,
        counter: counter
    )
}

public struct RatchetMessage: Equatable, Sendable {
    public let header: RatchetHeader
    /// `ciphertext || tag`, as produced by AES-256-GCM.
    public let ciphertext: [UInt8]

    public init(header: RatchetHeader, ciphertext: [UInt8]) {
        self.header = header
        self.ciphertext = ciphertext
    }
}

/// Persistable session state (see `exportState`).
public struct RatchetSnapshot: Sendable {
    public let sessionId: UInt32
    public let rootKey: [UInt8]
    public let selfPrivateKey: [UInt8]
    public let selfPublicKey: [UInt8]
    public let remotePublicKey: [UInt8]?
    public let sendChain: [UInt8]?
    public let receiveChain: [UInt8]?
    public let sendCounter: UInt32
    public let receiveCounter: UInt32
    public let previousSendCount: UInt32
    public let skippedKeys: [String]
    public let skippedValues: [[UInt8]]

    public init(
        sessionId: UInt32,
        rootKey: [UInt8],
        selfPrivateKey: [UInt8],
        selfPublicKey: [UInt8],
        remotePublicKey: [UInt8]?,
        sendChain: [UInt8]?,
        receiveChain: [UInt8]?,
        sendCounter: UInt32,
        receiveCounter: UInt32,
        previousSendCount: UInt32,
        skippedKeys: [String],
        skippedValues: [[UInt8]]
    ) {
        self.sessionId = sessionId
        self.rootKey = rootKey
        self.selfPrivateKey = selfPrivateKey
        self.selfPublicKey = selfPublicKey
        self.remotePublicKey = remotePublicKey
        self.sendChain = sendChain
        self.receiveChain = receiveChain
        self.sendCounter = sendCounter
        self.receiveCounter = receiveCounter
        self.previousSendCount = previousSendCount
        self.skippedKeys = skippedKeys
        self.skippedValues = skippedValues
    }
}

private struct RatchetStep {
    let rootKey: [UInt8]
    let chainKey: [UInt8]
}

private func kdfRoot(rootKey: [UInt8], dhOutput: [UInt8], _ primitives: FullRatchetPrimitives) throws -> RatchetStep {
    guard rootKey.count == 32, dhOutput.count == 32 else {
        throw ProtocolError("ratchet KDF needs 32-byte inputs")
    }
    let material = primitives.hkdfSHA256(
        ikm: dhOutput,
        salt: rootKey,
        info: ratchetAscii(ratchetInfoRoot),
        length: 64
    )
    guard material.count == 64 else {
        throw ProtocolError("ratchet KDF returned \(material.count) bytes")
    }
    return RatchetStep(rootKey: Array(material[0..<32]), chainKey: Array(material[32..<64]))
}

public final class DoubleRatchetSession {
    public let sessionId: UInt32
    private let primitives: FullRatchetPrimitives
    private var rootKey: [UInt8]
    private var selfKeyPair: DhKeyPair
    private var remotePublicKey: [UInt8]?
    private var sendChain: [UInt8]?
    private var receiveChain: [UInt8]?
    private var sendCounterValue: UInt32 = 0
    private var receiveCounterValue: UInt32 = 0
    private var previousSendCount: UInt32 = 0
    private var skipped: [String: [UInt8]] = [:]

    private init(
        sessionId: UInt32,
        primitives: FullRatchetPrimitives,
        rootKey: [UInt8],
        selfKeyPair: DhKeyPair,
        remotePublicKey: [UInt8]?
    ) {
        self.sessionId = sessionId
        self.primitives = primitives
        self.rootKey = rootKey
        self.selfKeyPair = selfKeyPair
        self.remotePublicKey = remotePublicKey
    }

    /// Initiator: already knows the peer's ratchet key, so the first sending
    /// chain is derived immediately.
    public static func initiator(
        sessionId: UInt32,
        sharedSecret: [UInt8],
        remotePublicKey: [UInt8],
        primitives: FullRatchetPrimitives
    ) throws -> DoubleRatchetSession {
        guard sharedSecret.count == 32 else {
            throw ProtocolError("shared secret must be 32 bytes")
        }
        guard remotePublicKey.count == ratchetKeyBytes else {
            throw ProtocolError("ratchet public key must be 32 bytes")
        }
        let rootKey = primitives.hkdfSHA256(
            ikm: sharedSecret,
            salt: ratchetSessionSalt(sessionId),
            info: ratchetAscii(ratchetInfoRoot),
            length: 32
        )
        let selfKeyPair = try primitives.generateKeyPair()
        let session = DoubleRatchetSession(
            sessionId: sessionId,
            primitives: primitives,
            rootKey: rootKey,
            selfKeyPair: selfKeyPair,
            remotePublicKey: remotePublicKey
        )
        let stepped = try kdfRoot(
            rootKey: rootKey,
            dhOutput: try primitives.dh(privateKey: selfKeyPair.privateKey, publicKey: remotePublicKey),
            primitives
        )
        session.rootKey = stepped.rootKey
        session.sendChain = stepped.chainKey
        return session
    }

    /// Responder: derives everything from the first header it receives.
    public static func responder(
        sessionId: UInt32,
        sharedSecret: [UInt8],
        keyPair: DhKeyPair,
        primitives: FullRatchetPrimitives
    ) throws -> DoubleRatchetSession {
        guard sharedSecret.count == 32 else {
            throw ProtocolError("shared secret must be 32 bytes")
        }
        guard keyPair.privateKey.count == ratchetKeyBytes, keyPair.publicKey.count == ratchetKeyBytes else {
            throw ProtocolError("ratchet key pair must be 32 bytes per half")
        }
        let rootKey = primitives.hkdfSHA256(
            ikm: sharedSecret,
            salt: ratchetSessionSalt(sessionId),
            info: ratchetAscii(ratchetInfoRoot),
            length: 32
        )
        return DoubleRatchetSession(
            sessionId: sessionId,
            primitives: primitives,
            rootKey: rootKey,
            selfKeyPair: keyPair,
            remotePublicKey: nil
        )
    }

    /// Everything needed to resume after a restart.
    ///
    /// Skipped keys are part of the state on purpose: dropping them on restart
    /// would turn every in-flight message into an undecryptable one. They are
    /// also the most sensitive field — a snapshot is as good as the session.
    public func exportState() -> RatchetSnapshot {
        let entries = Array(skipped)
        return RatchetSnapshot(
            sessionId: sessionId,
            rootKey: rootKey,
            selfPrivateKey: selfKeyPair.privateKey,
            selfPublicKey: selfKeyPair.publicKey,
            remotePublicKey: remotePublicKey,
            sendChain: sendChain,
            receiveChain: receiveChain,
            sendCounter: sendCounterValue,
            receiveCounter: receiveCounterValue,
            previousSendCount: previousSendCount,
            skippedKeys: entries.map { $0.key },
            skippedValues: entries.map { $0.value }
        )
    }

    public static func fromState(_ snapshot: RatchetSnapshot, primitives: FullRatchetPrimitives) throws -> DoubleRatchetSession {
        guard snapshot.rootKey.count == 32 else {
            throw ProtocolError("snapshot root key must be 32 bytes")
        }
        guard snapshot.skippedKeys.count == snapshot.skippedValues.count else {
            throw ProtocolError("snapshot skipped keys and values disagree")
        }
        let session = DoubleRatchetSession(
            sessionId: snapshot.sessionId,
            primitives: primitives,
            rootKey: snapshot.rootKey,
            selfKeyPair: DhKeyPair(privateKey: snapshot.selfPrivateKey, publicKey: snapshot.selfPublicKey),
            remotePublicKey: snapshot.remotePublicKey
        )
        session.sendChain = snapshot.sendChain
        session.receiveChain = snapshot.receiveChain
        session.sendCounterValue = snapshot.sendCounter
        session.receiveCounterValue = snapshot.receiveCounter
        session.previousSendCount = snapshot.previousSendCount
        for index in 0..<snapshot.skippedKeys.count {
            session.skipped[snapshot.skippedKeys[index]] = snapshot.skippedValues[index]
        }
        return session
    }

    public var currentPublicKey: [UInt8] { selfKeyPair.publicKey }
    public var sendingCounter: UInt32 { sendCounterValue }
    public var receivingCounter: UInt32 { receiveCounterValue }
    public var storedKeyCount: Int { skipped.count }
    /// True once a peer ratchet key has been seen; before that nothing can be sent.
    public var canSend: Bool { sendChain != nil }

    /// Seals one message.
    ///
    /// The header carries the ratchet key that produced this chain, so the peer
    /// can tell "same chain, counter N" from "you rotated your key".
    public func encrypt(_ plaintext: [UInt8]) throws -> RatchetMessage {
        guard let chain = sendChain else {
            throw ProtocolError("no sending chain yet: the peer has not ratcheted")
        }
        let counter = sendCounterValue
        let messageKey = primitives.hmacSHA256(key: chain, data: [ratchetChainMessageKey])
        let nextChainKey = primitives.hmacSHA256(key: chain, data: [ratchetChainNextKey])
        sendChain = nextChainKey
        sendCounterValue = counter + 1

        let header = RatchetHeader(
            version: ratchetVersion,
            sessionId: sessionId,
            publicKey: selfKeyPair.publicKey,
            previousChainLength: previousSendCount,
            counter: counter
        )
        let ciphertext = try primitives.seal(
            key: messageKey,
            nonce: ratchetNonce(sessionId: sessionId, counter: counter),
            plaintext: plaintext,
            aad: ratchetAad(header)
        )
        return RatchetMessage(header: header, ciphertext: ciphertext)
    }

    /// Opens one message, ratcheting first when the header carries a new key.
    ///
    /// Order matters: keys of the outgoing chain are stored before the ratchet,
    /// so a message that was in flight while the peer rotated its key can still
    /// be decrypted afterwards.
    public func decrypt(header: RatchetHeader, ciphertext: [UInt8]) throws -> [UInt8] {
        guard header.version == ratchetVersion else {
            throw ProtocolError("unsupported ratchet header version \(header.version)")
        }
        guard header.sessionId == sessionId else {
            throw ProtocolError("ratchet header belongs to another session")
        }

        if remotePublicKey != header.publicKey {
            try ratchetTo(header)
        }

        let chainTag = hexLower(header.publicKey)
        let storedKey = "\(chainTag):\(header.counter)"
        let aad = ratchetAad(header)

        if let saved = skipped[storedKey] {
            let plaintext = try openWith(saved, header, ciphertext, aad)
            skipped.removeValue(forKey: storedKey)
            return plaintext
        }

        guard header.counter >= receiveCounterValue else {
            throw ProtocolError("ratchet message \(header.counter) is a replay or too old")
        }
        guard header.counter - receiveCounterValue <= UInt32(ratchetMaxSkip) else {
            throw ProtocolError("ratchet message \(header.counter) is too far ahead")
        }

        let messageKey = try advanceReceivingChain(target: header.counter, chainTag: chainTag)
        let plaintext = try openWith(messageKey, header, ciphertext, aad)
        receiveCounterValue = header.counter + 1
        return plaintext
    }

    /// Authenticates one message.
    ///
    /// Any failure — wrong key, tampered header, truncated tag — becomes a
    /// `ProtocolError`, so both clients report the same thing for the same
    /// corrupt input.
    private func openWith(_ messageKey: [UInt8], _ header: RatchetHeader, _ ciphertext: [UInt8], _ aad: [UInt8]) throws -> [UInt8] {
        do {
            return try primitives.open(
                key: messageKey,
                nonce: ratchetNonce(sessionId: sessionId, counter: header.counter),
                ciphertext: ciphertext,
                aad: aad
            )
        } catch {
            throw ProtocolError("ratchet message \(header.counter) failed to authenticate (\(error))")
        }
    }

    /// DH ratchet step. Replaces both chains; this is where post-compromise
    /// security comes from and why the old root key stops being useful to
    /// anyone who stole it.
    private func ratchetTo(_ header: RatchetHeader) throws {
        try skipRemaining(untilCounter: header.previousChainLength)
        previousSendCount = sendCounterValue
        sendCounterValue = 0
        receiveCounterValue = 0

        let incoming = header.publicKey
        guard incoming.count == ratchetKeyBytes else {
            throw ProtocolError("ratchet public key must be 32 bytes")
        }

        // 1. Receiving chain: our current key pair against the peer's new key.
        let receiveStep = try kdfRoot(
            rootKey: rootKey,
            dhOutput: try primitives.dh(privateKey: selfKeyPair.privateKey, publicKey: incoming),
            primitives
        )
        rootKey = receiveStep.rootKey
        receiveChain = receiveStep.chainKey

        // 2. Fresh key pair, then the sending chain against the same peer key.
        selfKeyPair = try primitives.generateKeyPair()
        let sendStep = try kdfRoot(
            rootKey: rootKey,
            dhOutput: try primitives.dh(privateKey: selfKeyPair.privateKey, publicKey: incoming),
            primitives
        )
        rootKey = sendStep.rootKey
        sendChain = sendStep.chainKey
        remotePublicKey = incoming
    }

    /// Stores every key of the current chain that the peer already skipped.
    private func skipRemaining(untilCounter: UInt32) throws {
        guard let chain = receiveChain, let remote = remotePublicKey else {
            return
        }
        let tag = hexLower(remote)
        var working = chain
        while receiveCounterValue < untilCounter {
            guard skipped.count < ratchetMaxStoredKeys else {
                throw ProtocolError("skipped key store is full")
            }
            skipped["\(tag):\(receiveCounterValue)"] = primitives.hmacSHA256(
                key: working,
                data: [ratchetChainMessageKey]
            )
            working = primitives.hmacSHA256(key: working, data: [ratchetChainNextKey])
            receiveCounterValue += 1
        }
        receiveChain = working
    }

    /// Walks the receiving chain to `target`, storing the keys it passes.
    private func advanceReceivingChain(target: UInt32, chainTag: String) throws -> [UInt8] {
        guard var chain = receiveChain else {
            throw ProtocolError("no receiving chain: ratchet step missing")
        }
        var counter = receiveCounterValue
        var messageKey: [UInt8]?

        while counter <= target {
            let derived = primitives.hmacSHA256(key: chain, data: [ratchetChainMessageKey])
            let next = primitives.hmacSHA256(key: chain, data: [ratchetChainNextKey])
            if counter == target {
                messageKey = derived
            } else {
                guard skipped.count < ratchetMaxStoredKeys else {
                    throw ProtocolError("skipped key store is full")
                }
                skipped["\(chainTag):\(counter)"] = derived
            }
            chain = next
            counter += 1
        }

        receiveChain = chain
        guard let key = messageKey else {
            throw ProtocolError("internal ratchet error: no message key produced")
        }
        return key
    }
}
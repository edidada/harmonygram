/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// MARK: - Vectors for the features added after the wire format landed

private struct FeatureVectors: Decodable {
    let media: [MediaVector]
    let contacts: ContactsVector
    let secret: SecretVector
    let sha256: [Sha256Vector]
    let ratchet: RatchetVector

    static func load() throws -> FeatureVectors {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // HarmonygramCoreTests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // Package
            .deletingLastPathComponent()  // ios
            .deletingLastPathComponent()  // repo root
            .appendingPathComponent("spec/hgtp1-vectors.json")
        return try JSONDecoder().decode(FeatureVectors.self, from: Data(contentsOf: url))
    }
}

private struct MediaVector: Decodable {
    let name: String
    let kind: Int
    let fileId: UInt32
    let size: UInt32
    let mime: String
    let width: UInt32?
    let height: UInt32?
    let durationMs: UInt32?
    let thumbFileId: UInt32?
    let expectedHex: String
}

private struct ContactVector: Decodable {
    let userId: Int64
    let displayName: String
    let username: String
    let phone: String?
}

private struct QueryVector: Decodable {
    let query: String
    let expectedUserIds: [Int64]
}

private struct ContactsVector: Decodable {
    let directory: [ContactVector]
    let queries: [QueryVector]
}

private struct SecretStepVector: Decodable {
    let counter: UInt32
    let messageKeyHex: String
    let nextChainHex: String
    let nonceHex: String
    let aadHex: String
    let plaintextHex: String
    let ciphertextHex: String
}

private struct X25519Vector: Decodable {
    let aliceSecretHex: String
    let alicePublicHex: String
    let bobSecretHex: String
    let bobPublicHex: String
    let sharedHex: String
}

private struct SecretVector: Decodable {
    let sessionId: UInt32
    let sharedSecretHex: String
    let saltHex: String
    let initiatorChainHex: String
    let responderChainHex: String
    let steps: [SecretStepVector]
    let x25519: X25519Vector
}

private func hexBytes(_ hex: String) -> [UInt8] {
    BytesReader(hex: hex).rest()
}

private struct Sha256Vector: Decodable {
    let name: String
    let inputHex: String
    let digestHex: String
}

private struct RatchetStepVector: Decodable {
    let op: String
    let party: String
    let plaintext: String
    let headerHex: String
    let ciphertextHex: String
}

private struct RatchetVector: Decodable {
    let sessionId: UInt32
    let sharedSecretHex: String
    let alicePrivateKeysHex: [String]
    let bobPrivateKeysHex: [String]
    let responderInitialKeyHex: String
    let steps: [RatchetStepVector]
}

/// Media, contact ranking and the secret-chat ratchet, checked against the same
/// JSON the ArkTS implementation produces.
final class FeatureVectorTests: XCTestCase {
    private var vectors: FeatureVectors!

    override func setUpWithError() throws {
        vectors = try FeatureVectors.load()
    }

    // MARK: - Media

    func testMediaDescriptorsMatchReference() throws {
        XCTAssertFalse(vectors.media.isEmpty)
        for vector in vectors.media {
            guard let kind = MediaKind(rawValue: UInt8(vector.kind)) else {
                XCTFail("unknown kind in vector \(vector.name)")
                continue
            }
            let media = try MessageMedia(
                kind: kind,
                fileId: vector.fileId,
                size: vector.size,
                mime: vector.mime,
                width: vector.width,
                height: vector.height,
                durationMs: vector.durationMs,
                thumbFileId: vector.thumbFileId
            )
            let writer = BytesWriter()
            try writeMedia(writer, media)
            XCTAssertEqual(writer.hexString(), vector.expectedHex, "media \(vector.name)")

            let decoded = try readMedia(BytesReader(hex: vector.expectedHex))
            XCTAssertEqual(decoded, media, "media round trip \(vector.name)")
        }
    }

    // MARK: - Contacts

    func testContactSearchMatchesReference() {
        let directory = vectors.contacts.directory.map { entry in
            Contact(
                userId: entry.userId,
                displayName: entry.displayName,
                username: entry.username,
                phone: entry.phone
            )
        }
        XCTAssertFalse(vectors.contacts.queries.isEmpty)
        for query in vectors.contacts.queries {
            let hits = searchContacts(directory, query: query.query)
            XCTAssertEqual(
                hits.map(\.contact.userId),
                query.expectedUserIds,
                "contact query \"\(query.query)\""
            )
        }
    }

    // MARK: - Secret chat

    func testSecretChainsMatchReference() throws {
        let primitives = CryptoKitPrimitives()
        let shared = hexBytes(vectors.secret.sharedSecretHex)
        let salt = hexBytes(vectors.secret.saltHex)
        let keys = try deriveSessionKeys(sharedSecret: shared, salt: salt, primitives)
        XCTAssertEqual(keys.initiator.hexString, vectors.secret.initiatorChainHex)
        XCTAssertEqual(keys.responder.hexString, vectors.secret.responderChainHex)
    }

    func testSecretEnvelopesMatchReference() throws {
        let primitives = CryptoKitPrimitives()
        let shared = hexBytes(vectors.secret.sharedSecretHex)
        let salt = hexBytes(vectors.secret.saltHex)
        let session = try SecretChatSession.fromSharedSecret(
            sessionId: vectors.secret.sessionId,
            sharedSecret: shared,
            salt: salt,
            role: .initiator,
            primitives: primitives
        )

        var chain = hexBytes(vectors.secret.initiatorChainHex)
        for step in vectors.secret.steps {
            let derived = try advanceChain(chain, primitives)
            XCTAssertEqual(derived.messageKey.hexString, step.messageKeyHex, "message key at \(step.counter)")
            XCTAssertEqual(derived.nextChainKey.hexString, step.nextChainHex, "next chain at \(step.counter)")
            chain = derived.nextChainKey

            let envelope = try session.encrypt(hexBytes(step.plaintextHex))
            XCTAssertEqual(envelope.counter, step.counter)
            XCTAssertEqual(envelope.nonce.hexString, step.nonceHex, "nonce at \(step.counter)")
            XCTAssertEqual(
                aadFor(sessionId: envelope.sessionId, counter: envelope.counter).hexString,
                step.aadHex,
                "aad at \(step.counter)"
            )
            XCTAssertEqual(envelope.ciphertext.hexString, step.ciphertextHex, "ciphertext at \(step.counter)")
        }
    }

    func testSecretRoundTripThroughTheWire() throws {
        let salt = hexBytes(vectors.secret.saltHex)
        let shared = hexBytes(vectors.secret.sharedSecretHex)
        let sender = try SecretChatSession.fromSharedSecret(
            sessionId: 5,
            sharedSecret: shared,
            salt: salt,
            role: .initiator
        )
        let receiver = try SecretChatSession.fromSharedSecret(
            sessionId: 5,
            sharedSecret: shared,
            salt: salt,
            role: .responder
        )
        let plaintext = Array("跨语言的秘密消息".utf8)
        let envelope = try sender.encrypt(plaintext)
        XCTAssertEqual(try receiver.decrypt(envelope), plaintext)

        let writer = BytesWriter()
        writeSecretEnvelope(writer, envelope)
        let decoded = try readSecretEnvelope(BytesReader(writer.finish()))
        XCTAssertEqual(decoded, envelope)
    }

    // MARK: - SHA-256

    func testSha256MatchesReference() throws {
        XCTAssertFalse(vectors.sha256.isEmpty)
        for vector in vectors.sha256 {
            let input = hexBytes(vector.inputHex)
            XCTAssertEqual(sha256Hex(input), vector.digestHex, "sha256 \(vector.name)")

            // The streaming path must agree with the one-shot path, including
            // across arbitrary split points.
            var hasher = Sha256()
            try hasher.update(Array(input.prefix(1)))
            try hasher.update(Array(input.dropFirst(1)))
            XCTAssertEqual(try hasher.hexDigest(), vector.digestHex, "sha256 streaming \(vector.name)")
        }
    }

    func testSha256RefusesToBeReused() throws {
        var hasher = Sha256()
        try hasher.update([0x61])
        _ = try hasher.digest()
        XCTAssertThrowsError(try hasher.update([0x62]))
        XCTAssertThrowsError(try hasher.digest())
    }

    // MARK: - Double ratchet

    func testRatchetConversationMatchesReference() throws {
        let vector = vectors.ratchet
        let aliceKeys = vector.alicePrivateKeysHex.map { hexBytes($0) }
        let bobKeys = vector.bobPrivateKeysHex.map { hexBytes($0) }
        let bobInitial = try scriptedKeyPair(hexBytes(vector.responderInitialKeyHex))

        let alice = try DoubleRatchetSession.initiator(
            sessionId: vector.sessionId,
            sharedSecret: hexBytes(vector.sharedSecretHex),
            remotePublicKey: bobInitial.publicKey,
            primitives: ScriptedDh(pairs: aliceKeys.compactMap { try? scriptedKeyPair($0) })
        )
        let bob = try DoubleRatchetSession.responder(
            sessionId: vector.sessionId,
            sharedSecret: hexBytes(vector.sharedSecretHex),
            keyPair: bobInitial,
            primitives: ScriptedDh(pairs: bobKeys.compactMap { try? scriptedKeyPair($0) })
        )

        XCTAssertFalse(vector.steps.isEmpty)
        var inFlight: RatchetMessage?
        for step in vector.steps {
            switch step.op {
            case "encrypt":
                let sender = step.party == "alice" ? alice : bob
                let message = try sender.encrypt(Array(step.plaintext.utf8))
                let writer = BytesWriter()
                writeRatchetHeader(writer, message.header)
                XCTAssertEqual(writer.hexString(), step.headerHex, "header for \(step.plaintext)")
                XCTAssertEqual(message.ciphertext.hexString, step.ciphertextHex, "ciphertext for \(step.plaintext)")
                inFlight = message
            case "decrypt":
                let receiver = step.party == "alice" ? alice : bob
                guard let message = inFlight else {
                    XCTFail("decrypt without a preceding encrypt at \(step.plaintext)")
                    return
                }
                let plaintext = try receiver.decrypt(header: message.header, ciphertext: message.ciphertext)
                XCTAssertEqual(Array(String(decoding: plaintext, as: UTF8.self).utf8), Array(step.plaintext.utf8))
                inFlight = nil
            default:
                XCTFail("unknown op \(step.op)")
            }
        }
        XCTAssertNil(inFlight)
        XCTAssertGreaterThan(alice.receivingCounter, 0)
    }

    // MARK: - X25519

    func testX25519MatchesReference() throws {
        let vector = vectors.secret.x25519
        let alice = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(hexBytes(vector.aliceSecretHex)))
        let bob = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(hexBytes(vector.bobSecretHex)))

        XCTAssertEqual([UInt8](alice.publicKey.rawRepresentation).hexString, vector.alicePublicHex)
        XCTAssertEqual([UInt8](bob.publicKey.rawRepresentation).hexString, vector.bobPublicHex)

        let aliceShared = try alice.sharedSecretFromKeyAgreement(with: bob.publicKey)
        let bobShared = try bob.sharedSecretFromKeyAgreement(with: alice.publicKey)
        XCTAssertEqual(aliceShared.withUnsafeBytes { [UInt8]($0) }.hexString, vector.sharedHex)
        XCTAssertEqual(bobShared.withUnsafeBytes { [UInt8]($0) }.hexString, vector.sharedHex)
    }
}
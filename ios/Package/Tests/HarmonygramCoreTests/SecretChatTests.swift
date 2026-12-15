/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

final class SecretChatTests: XCTestCase {
    private let primitives = CryptoKitPrimitives()

    private func bytes(_ count: Int, seed: Int = 1) -> [UInt8] {
        (0..<count).map { UInt8((seed + $0) & 0xff) }
    }

    private func pair() throws -> (sender: SecretChatSession, receiver: SecretChatSession) {
        let shared = bytes(32, seed: 7)
        let salt = bytes(16, seed: 3)
        return (
            try SecretChatSession.fromSharedSecret(sessionId: 9, sharedSecret: shared, salt: salt, role: .initiator, primitives: primitives),
            try SecretChatSession.fromSharedSecret(sessionId: 9, sharedSecret: shared, salt: salt, role: .responder, primitives: primitives)
        )
    }

    private func text(_ value: String) -> [UInt8] { Array(value.utf8) }

    func testDirectionalChainsDiffer() throws {
        let keys = try deriveSessionKeys(sharedSecret: bytes(32, seed: 7), salt: bytes(16, seed: 3), primitives)
        XCTAssertNotEqual(keys.initiator, keys.responder)
        XCTAssertEqual(keys.initiator.count, 32)
    }

    func testChainAdvanceIsDeterministicAndMovesForward() throws {
        let chain = bytes(32, seed: 5)
        let first = try advanceChain(chain, primitives)
        XCTAssertNotEqual(first.nextChainKey, chain)
        XCTAssertNotEqual(first.messageKey, first.nextChainKey)
        let again = try advanceChain(chain, primitives)
        XCTAssertEqual(first.messageKey, again.messageKey)
        let second = try advanceChain(first.nextChainKey, primitives)
        XCTAssertNotEqual(second.messageKey, first.messageKey)
    }

    func testShortChainKeyIsRejected() {
        XCTAssertThrowsError(try advanceChain(bytes(31), primitives))
    }

    func testNonceAndAadLayout() {
        XCTAssertEqual(nonceFor(sessionId: 1, counter: 2).hexString, "01000000" + "02000000" + "00000000")
        XCTAssertEqual(aadFor(sessionId: 1, counter: 2).hexString, "01" + "01000000" + "02000000")
    }

    func testRoundTripBothDirections() throws {
        let (sender, receiver) = try pair()
        XCTAssertEqual(try receiver.decrypt(sender.encrypt(text("hello 秘密"))), text("hello 秘密"))
        XCTAssertEqual(try sender.decrypt(receiver.encrypt(text("and back"))), text("and back"))
    }

    func testSameCiphertextIsNeverRepeated() throws {
        let (sender, _) = try pair()
        let first = try sender.encrypt(text("same"))
        let second = try sender.encrypt(text("same"))
        XCTAssertNotEqual(first.ciphertext, second.ciphertext)
        XCTAssertEqual(first.counter, 0)
        XCTAssertEqual(second.counter, 1)
    }

    func testOutOfOrderDelivery() throws {
        let (sender, receiver) = try pair()
        let envelopes = try (0..<4).map { try sender.encrypt(text("m\($0)")) }
        XCTAssertEqual(try receiver.decrypt(envelopes[3]), text("m3"))
        XCTAssertEqual(receiver.skippedCount, 3)
        XCTAssertEqual(try receiver.decrypt(envelopes[1]), text("m1"))
        XCTAssertEqual(try receiver.decrypt(envelopes[0]), text("m0"))
        XCTAssertEqual(try receiver.decrypt(envelopes[2]), text("m2"))
        XCTAssertEqual(receiver.skippedCount, 0)
    }

    func testReplayIsRejected() throws {
        let (sender, receiver) = try pair()
        let envelope = try sender.encrypt(text("once"))
        _ = try receiver.decrypt(envelope)
        XCTAssertThrowsError(try receiver.decrypt(envelope))
    }

    func testTamperedCiphertextIsRejected() throws {
        let (sender, receiver) = try pair()
        var envelope = try sender.encrypt(text("integrity"))
        var tampered = envelope.ciphertext
        tampered[0] ^= 0xff
        envelope = SecretEnvelope(
            version: envelope.version,
            sessionId: envelope.sessionId,
            counter: envelope.counter,
            nonce: envelope.nonce,
            ciphertext: tampered
        )
        XCTAssertThrowsError(try receiver.decrypt(envelope))
    }

    func testForeignSessionIsRejected() throws {
        let (sender, receiver) = try pair()
        let envelope = try sender.encrypt(text("cross"))
        let foreign = SecretEnvelope(
            version: envelope.version,
            sessionId: 10,
            counter: envelope.counter,
            nonce: envelope.nonce,
            ciphertext: envelope.ciphertext
        )
        XCTAssertThrowsError(try receiver.decrypt(foreign))
    }

    func testTooFarAheadIsRejected() throws {
        let (sender, receiver) = try pair()
        let envelope = try sender.encrypt(text("far"))
        let ahead = SecretEnvelope(
            version: envelope.version,
            sessionId: envelope.sessionId,
            counter: UInt32(maxSkip) + 5,
            nonce: envelope.nonce,
            ciphertext: envelope.ciphertext
        )
        XCTAssertThrowsError(try receiver.decrypt(ahead))
    }

    func testDifferentSharedSecretCannotDecrypt() throws {
        let salt = bytes(16, seed: 3)
        let sender = try SecretChatSession.fromSharedSecret(sessionId: 9, sharedSecret: bytes(32, seed: 7), salt: salt, role: .initiator, primitives: primitives)
        let stranger = try SecretChatSession.fromSharedSecret(sessionId: 9, sharedSecret: bytes(32, seed: 8), salt: salt, role: .responder, primitives: primitives)
        XCTAssertThrowsError(try stranger.decrypt(sender.encrypt(text("nope"))))
    }

    func testEnvelopeWireRoundTrip() throws {
        let (sender, _) = try pair()
        let envelope = try sender.encrypt(text("wire"))
        let writer = BytesWriter()
        writeSecretEnvelope(writer, envelope)
        XCTAssertEqual(try readSecretEnvelope(BytesReader(writer.finish())), envelope)
    }

    func testEnvelopeVersionAndNonceAreValidated() {
        let badVersion: [UInt8] = [99, 1, 0, 0, 0, 0, 0, 0, 0, 12]
        XCTAssertThrowsError(try readSecretEnvelope(BytesReader(badVersion)))

        let writer = BytesWriter()
        writer.u8(secretVersion).u32(1).u32(0).block([UInt8](repeating: 0, count: 8)).block([UInt8](repeating: 0, count: 16))
        XCTAssertThrowsError(try readSecretEnvelope(BytesReader(writer.finish())))
    }
}
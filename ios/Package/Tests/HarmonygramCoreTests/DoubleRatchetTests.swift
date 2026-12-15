/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

final class DoubleRatchetTests: XCTestCase {
    private let session: UInt32 = 0x1020_3040
    private var shared: [UInt8] { [UInt8](repeating: 0x5a, count: 32) }

    /// Alice starts with key 1 and generates one key per ratchet step (2, 3, 4);
    /// Bob is handed key 11 and generates 12 then 13. Seeds are fixed so the
    /// conversation replays byte for byte, and so the ArkTS vectors line up.
    private func build() throws -> (alice: DoubleRatchetSession, bob: DoubleRatchetSession) {
        let bobInitial = try scriptedKeyPair(seed: 11)
        let alice = try DoubleRatchetSession.initiator(
            sessionId: session,
            sharedSecret: shared,
            remotePublicKey: bobInitial.publicKey,
            primitives: ScriptedDh(seeds: [1, 2, 3, 4])
        )
        let bob = try DoubleRatchetSession.responder(
            sessionId: session,
            sharedSecret: shared,
            keyPair: bobInitial,
            primitives: ScriptedDh(seeds: [12, 13])
        )
        return (alice, bob)
    }

    private func text(_ value: String) -> [UInt8] { Array(value.utf8) }

    func testInitiatorHasASendingChainAndResponderDoesNot() throws {
        let (alice, bob) = try build()
        XCTAssertTrue(alice.canSend)
        XCTAssertFalse(bob.canSend)
        XCTAssertThrowsError(try bob.encrypt(text("nope"))) { error in
            XCTAssertTrue("\(error)".contains("no sending chain"), "\(error)")
        }
    }

    func testRoundTripAcrossTwoRatchetSteps() throws {
        let (alice, bob) = try build()

        let a1 = try alice.encrypt(text("a1"))
        XCTAssertEqual(try bob.decrypt(header: a1.header, ciphertext: a1.ciphertext), text("a1"))
        XCTAssertTrue(bob.canSend)

        let b1 = try bob.encrypt(text("b1"))
        XCTAssertEqual(try alice.decrypt(header: b1.header, ciphertext: b1.ciphertext), text("b1"))

        let a2 = try alice.encrypt(text("a2"))
        XCTAssertEqual(try bob.decrypt(header: a2.header, ciphertext: a2.ciphertext), text("a2"))

        // Alice sent twice, each on its own chain, so her counter reset in between.
        XCTAssertEqual(alice.sendingCounter, 1)
        // Bob rotated his key when a2 arrived and has not sent on the new chain.
        XCTAssertEqual(bob.sendingCounter, 0)
    }

    func testOutOfOrderDeliveryWithinAChain() throws {
        let (alice, bob) = try build()
        let first = try alice.encrypt(text("one"))
        let second = try alice.encrypt(text("two"))

        XCTAssertEqual(try bob.decrypt(header: second.header, ciphertext: second.ciphertext), text("two"))
        XCTAssertEqual(bob.storedKeyCount, 1)
        XCTAssertEqual(try bob.decrypt(header: first.header, ciphertext: first.ciphertext), text("one"))
        XCTAssertEqual(bob.storedKeyCount, 0)
    }

    func testRejectsReplaysAndForeignSessions() throws {
        let (alice, bob) = try build()
        let a1 = try alice.encrypt(text("once"))
        _ = try bob.decrypt(header: a1.header, ciphertext: a1.ciphertext)
        XCTAssertThrowsError(try bob.decrypt(header: a1.header, ciphertext: a1.ciphertext))

        let stranger = try DoubleRatchetSession.responder(
            sessionId: session + 1,
            sharedSecret: shared,
            keyPair: try scriptedKeyPair(seed: 11),
            primitives: ScriptedDh(seeds: [12])
        )
        XCTAssertThrowsError(try stranger.decrypt(header: a1.header, ciphertext: a1.ciphertext)) { error in
            XCTAssertTrue("\(error)".contains("another session"), "\(error)")
        }
    }

    func testHeaderIsBoundIntoTheAad() throws {
        let (alice, bob) = try build()
        let a1 = try alice.encrypt(text("bound"))
        let tampered = RatchetHeader(
            version: a1.header.version,
            sessionId: a1.header.sessionId,
            publicKey: a1.header.publicKey,
            previousChainLength: a1.header.previousChainLength + 1,
            counter: a1.header.counter
        )
        XCTAssertThrowsError(try bob.decrypt(header: tampered, ciphertext: a1.ciphertext))
    }

    /// The property the chain-only ratchet could not offer: a thief who copies
    /// the whole state can follow traffic only until the victim ratchets.
    func testPostCompromiseSecurityAfterTheVictimRatchets() throws {
        let (alice, bob) = try build()

        let a1 = try alice.encrypt(text("before"))
        XCTAssertEqual(try bob.decrypt(header: a1.header, ciphertext: a1.ciphertext), text("before"))
        let stolen = bob.exportState()

        let b1 = try bob.encrypt(text("b1"))
        XCTAssertEqual(try alice.decrypt(header: b1.header, ciphertext: b1.ciphertext), text("b1"))
        let a2 = try alice.encrypt(text("a2"))
        XCTAssertEqual(try bob.decrypt(header: a2.header, ciphertext: a2.ciphertext), text("a2"))

        // Bob's next message uses a ratchet key generated after the theft, so the
        // stolen root key cannot produce it.
        let b2 = try bob.encrypt(text("after"))
        XCTAssertEqual(try alice.decrypt(header: b2.header, ciphertext: b2.ciphertext), text("after"))

        let attacker = try DoubleRatchetSession.fromState(stolen, primitives: ScriptedDh(seeds: [99]))
        XCTAssertThrowsError(try attacker.decrypt(header: b2.header, ciphertext: b2.ciphertext))
    }

    func testSurvivesARestartThroughASnapshot() throws {
        let (alice, bob) = try build()
        let a1 = try alice.encrypt(text("persisted"))
        _ = try bob.decrypt(header: a1.header, ciphertext: a1.ciphertext)

        let restored = try DoubleRatchetSession.fromState(bob.exportState(), primitives: ScriptedDh(seeds: [77]))
        // A restore must reproduce the state exactly, before anything is sent.
        XCTAssertEqual(restored.storedKeyCount, bob.storedKeyCount)
        XCTAssertEqual(restored.sendingCounter, bob.sendingCounter)
        XCTAssertEqual(restored.receivingCounter, bob.receivingCounter)
        XCTAssertEqual(restored.currentPublicKey, bob.currentPublicKey)

        let b1 = try restored.encrypt(text("still here"))
        XCTAssertEqual(try alice.decrypt(header: b1.header, ciphertext: b1.ciphertext), text("still here"))
    }

    func testHeaderCodecRoundTrip() throws {
        let (alice, _) = try build()
        let a1 = try alice.encrypt(text("header"))
        let writer = BytesWriter()
        writeRatchetHeader(writer, a1.header)
        let parsed = try readRatchetHeader(BytesReader(writer.finish()))

        XCTAssertEqual(parsed.version, ratchetVersion)
        XCTAssertEqual(parsed.sessionId, a1.header.sessionId)
        XCTAssertEqual(parsed.counter, a1.header.counter)
        XCTAssertEqual(parsed.previousChainLength, a1.header.previousChainLength)
        XCTAssertEqual(parsed.publicKey, a1.header.publicKey)
        XCTAssertEqual(ratchetAad(parsed), ratchetAad(a1.header))
    }

    func testRejectsBadHeaderVersionAndKeyLength() {
        let badVersion = BytesWriter()
            .u8(ratchetVersion + 1)
            .u32(session)
            .u32(0)
            .u32(0)
            .block([UInt8](repeating: 0, count: 32))
        XCTAssertThrowsError(try readRatchetHeader(BytesReader(badVersion.finish()))) { error in
            XCTAssertTrue("\(error)".contains("version"), "\(error)")
        }

        let shortKey = BytesWriter()
            .u8(ratchetVersion)
            .u32(session)
            .u32(0)
            .u32(0)
            .block([UInt8](repeating: 0, count: 16))
        XCTAssertThrowsError(try readRatchetHeader(BytesReader(shortKey.finish()))) { error in
            XCTAssertTrue("\(error)".contains("32 bytes"), "\(error)")
        }
    }

    func testRejectsTamperedHeaderLengthAndShortInput() {
        let aad = BytesWriter()
            .u8(ratchetVersion)
            .u32(session)
            .u32(0)
            .u32(0)
            .block([UInt8](repeating: 9, count: 8))
        XCTAssertThrowsError(try readRatchetHeader(BytesReader(aad.finish())))
        XCTAssertThrowsError(try readRatchetHeader(BytesReader([ratchetVersion, 0, 0])))
    }

    func testSnapshotFromAnotherShapeIsRejected() throws {
        let (_, bob) = try build()
        let state = bob.exportState()
        XCTAssertThrowsError(
            try DoubleRatchetSession.fromState(
                RatchetSnapshot(
                    sessionId: state.sessionId,
                    rootKey: [0, 1, 2],
                    selfPrivateKey: state.selfPrivateKey,
                    selfPublicKey: state.selfPublicKey,
                    remotePublicKey: state.remotePublicKey,
                    sendChain: state.sendChain,
                    receiveChain: state.receiveChain,
                    sendCounter: state.sendCounter,
                    receiveCounter: state.receiveCounter,
                    previousSendCount: state.previousSendCount,
                    skippedKeys: state.skippedKeys,
                    skippedValues: state.skippedValues
                ),
                primitives: ScriptedDh(seeds: [])
            )
        )
        XCTAssertEqual(state.skippedKeys.count, state.skippedValues.count)
    }
}
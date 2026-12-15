/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

final class ContactIndexTests: XCTestCase {
    private let directory: [Contact] = [
        Contact(userId: 1, displayName: "Alice Wang", username: "alice"),
        Contact(userId: 2, displayName: "Bob", username: "bobby", phone: "+86 138 0013 8000"),
        Contact(userId: 3, displayName: "张伟", username: "zhangwei"),
        Contact(userId: 4, displayName: "Émilie Durand", username: "emilie"),
        Contact(userId: 5, displayName: "Alice Zhang", username: "azhang"),
        Contact(userId: 6, displayName: "Carol", username: "carol_w")
    ]

    private func names(_ query: String, limit: Int = 20) -> [String] {
        searchContacts(directory, query: query, limit: limit).map(\.contact.displayName)
    }

    func testNormalization() {
        XCTAssertEqual(normalizeSearchText("  Émilie   DURAND "), "emilie durand")
        XCTAssertEqual(normalizeSearchText("张  伟"), "张 伟")
        XCTAssertEqual(normalizeSearchText(""), "")
    }

    func testInitials() {
        XCTAssertEqual(initialsOf("Alice Wang"), "aw")
        XCTAssertEqual(initialsOf("张伟"), "张")
        XCTAssertEqual(initialsOf("李 alice"), "李a")
        XCTAssertEqual(initialsOf(""), "")
    }

    func testEmptyQueryReturnsEveryoneSortedByName() {
        XCTAssertEqual(names("   "), ["Alice Wang", "Alice Zhang", "Bob", "Carol", "Émilie Durand", "张伟"])
    }

    func testExactNameWins() {
        let hits = searchContacts(directory, query: "bob")
        XCTAssertEqual(hits.first?.contact.userId, 2)
        XCTAssertEqual(hits.first?.reason, .nameExact)
        XCTAssertEqual(hits.first?.score, 120)
    }

    func testPrefixBeatsSubstring() {
        let hits = searchContacts(directory, query: "ali")
        XCTAssertEqual(hits.prefix(2).map(\.contact.displayName), ["Alice Wang", "Alice Zhang"])
        XCTAssertEqual(hits.first?.reason, .namePrefix)
    }

    func testWordPrefix() {
        let hits = searchContacts(directory, query: "wang")
        XCTAssertEqual(hits.first?.contact.userId, 1)
        XCTAssertEqual(hits.first?.reason, .wordPrefix)
    }

    func testInitialsMatch() {
        let hits = searchContacts(directory, query: "aw")
        XCTAssertEqual(hits.first?.contact.userId, 1)
        XCTAssertEqual(hits.first?.reason, .initials)
        XCTAssertEqual(hits.first?.score, 70)
    }

    func testCJKNamesMatch() {
        let hits = searchContacts(directory, query: "张")
        XCTAssertEqual(hits.first?.contact.userId, 3)
        XCTAssertEqual(hits.first?.reason, .namePrefix)
    }

    func testAccentsAreIgnored() {
        XCTAssertEqual(searchContacts(directory, query: "emilie").first?.contact.userId, 4)
        XCTAssertEqual(searchContacts(directory, query: "Émilie").first?.contact.userId, 4)
        XCTAssertEqual(searchContacts(directory, query: "emilie").first?.score, 115)
    }

    func testUsernameMatch() {
        let hits = searchContacts(directory, query: "carol_w")
        XCTAssertEqual(hits.first?.contact.userId, 6)
        XCTAssertEqual(hits.first?.reason, .usernameExact)
    }

    func testPhoneFragment() {
        let hits = searchContacts(directory, query: "138 0013")
        XCTAssertEqual(hits.first?.contact.userId, 2)
        XCTAssertEqual(hits.first?.reason, .phone)
    }

    func testFuzzyFallback() {
        XCTAssertTrue(searchContacts(directory, query: "alwg").contains { $0.reason == .fuzzy })
    }

    func testOrderIsDeterministic() {
        XCTAssertEqual(names("a"), names("a"))
    }

    func testLimitAndEmptyResult() {
        XCTAssertEqual(searchContacts(directory, query: "a", limit: 2).count, 2)
        XCTAssertGreaterThan(searchContacts(directory, query: "a", limit: 0).count, 2)
        XCTAssertTrue(searchContacts(directory, query: "zzzzz").isEmpty)
    }
}
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// A person known to this account.
public struct Contact: Hashable, Sendable {
    public let userId: Int64
    public let displayName: String
    public let username: String
    public let phone: String?
    public let lastSeen: Int64?

    public init(userId: Int64, displayName: String, username: String, phone: String? = nil, lastSeen: Int64? = nil) {
        self.userId = userId
        self.displayName = displayName
        self.username = username
        self.phone = phone
        self.lastSeen = lastSeen
    }
}

public enum ContactMatchReason: String, Sendable {
    case nameExact = "name-exact"
    case namePrefix = "name-prefix"
    case wordPrefix = "word-prefix"
    case nameSubstring = "name-substring"
    case initials
    case fuzzy
    case usernameExact = "username-exact"
    case usernamePrefix = "username-prefix"
    case usernameSubstring = "username-substring"
    case phone
    case all
}

public struct ContactHit: Sendable {
    public let contact: Contact
    public let score: Int
    public let reason: ContactMatchReason

    public init(contact: Contact, score: Int, reason: ContactMatchReason) {
        self.contact = contact
        self.score = score
        self.reason = reason
    }
}

private let scoreNameExact = 120
private let scoreNamePrefix = 110
private let scoreUsernameExact = 115
private let scoreWordPrefix = 100
private let scoreUsernamePrefix = 95
private let scoreNameSubstring = 80
private let scoreUsernameSubstring = 75
private let scoreInitials = 70
private let scorePhone = 60
private let scoreFuzzy = 50

private let combiningStart: UInt32 = 0x0300
private let combiningEnd: UInt32 = 0x036f

/// Lowercase, accent-stripped form used for every comparison.
///
/// The pipeline is part of the contract with the ArkTS core: canonical
/// decomposition, drop U+0300..U+036F, lower case, trim, collapse whitespace.
public func normalizeSearchText(_ text: String) -> String {
    let decomposed = text.decomposedStringWithCanonicalMapping
    var scalars = String.UnicodeScalarView()
    for scalar in decomposed.unicodeScalars where !(combiningStart...combiningEnd).contains(scalar.value) {
        scalars.append(scalar)
    }
    let stripped = String(scalars).lowercased()
    let parts = stripped.split(whereSeparator: { $0.isWhitespace })
    return parts.joined(separator: " ")
}

private func words(of normalized: String) -> [String] {
    normalized.isEmpty ? [] : normalized.split(separator: " ").map(String.init)
}

/// True when every character of `needle` appears in `haystack`, in order.
public func isSubsequence(_ needle: String, _ haystack: String) -> Bool {
    if needle.isEmpty {
        return true
    }
    var cursor = needle.startIndex
    for character in haystack where cursor < needle.endIndex {
        if character == needle[cursor] {
            cursor = needle.index(after: cursor)
        }
    }
    return cursor == needle.endIndex
}

/// First character of every word, CJK aware: "张伟" -> "张", "Alice Wang" -> "aw".
public func initialsOf(_ name: String) -> String {
    words(of: normalizeSearchText(name)).compactMap { $0.first }.map(String.init).joined()
}

private func digitsOf(_ text: String) -> String {
    text.filter { $0.isASCII && $0.isNumber }
}

private struct Scored {
    let score: Int
    let reason: ContactMatchReason
}

private func best(_ candidates: [Scored]) -> Scored {
    var winner = Scored(score: 0, reason: .all)
    for candidate in candidates where candidate.score > winner.score {
        winner = candidate
    }
    return winner
}

/// Score one contact against an already-normalized query.
public func scoreContact(_ contact: Contact, normalizedQuery: String) -> (score: Int, reason: ContactMatchReason) {
    if normalizedQuery.isEmpty {
        return (0, .all)
    }
    let name = normalizeSearchText(contact.displayName)
    let username = normalizeSearchText(contact.username)
    var candidates: [Scored] = []
    func push(_ hit: Bool, _ score: Int, _ reason: ContactMatchReason) {
        if hit {
            candidates.append(Scored(score: score, reason: reason))
        }
    }

    push(name == normalizedQuery, scoreNameExact, .nameExact)
    push(name.hasPrefix(normalizedQuery), scoreNamePrefix, .namePrefix)
    push(words(of: name).contains { $0.hasPrefix(normalizedQuery) }, scoreWordPrefix, .wordPrefix)
    push(name.contains(normalizedQuery), scoreNameSubstring, .nameSubstring)
    push(initialsOf(contact.displayName).hasPrefix(normalizedQuery), scoreInitials, .initials)
    push(isSubsequence(normalizedQuery, name), scoreFuzzy, .fuzzy)

    push(username == normalizedQuery, scoreUsernameExact, .usernameExact)
    push(username.hasPrefix(normalizedQuery), scoreUsernamePrefix, .usernamePrefix)
    push(username.contains(normalizedQuery), scoreUsernameSubstring, .usernameSubstring)

    if let phone = contact.phone {
        let queryDigits = digitsOf(normalizedQuery)
        push(queryDigits.count >= 3 && digitsOf(phone).contains(queryDigits), scorePhone, .phone)
    }

    let winner = best(candidates)
    return (winner.score, winner.reason)
}

/// Search the directory.
///
/// Ordering: score desc, display name asc, user id asc. The tie-breakers are not
/// cosmetic — without them two equally scored contacts swap places while the user
/// is still typing.
public func searchContacts(_ contacts: [Contact], query: String, limit: Int = 20) -> [ContactHit] {
    let normalized = normalizeSearchText(query)
    var hits: [ContactHit] = []
    for contact in contacts {
        let scored = scoreContact(contact, normalizedQuery: normalized)
        if normalized.isEmpty || scored.score > 0 {
            hits.append(ContactHit(contact: contact, score: scored.score, reason: scored.reason))
        }
    }
    hits.sort { left, right in
        if left.score != right.score {
            return left.score > right.score
        }
        let leftName = normalizeSearchText(left.contact.displayName)
        let rightName = normalizeSearchText(right.contact.displayName)
        if leftName != rightName {
            return leftName < rightName
        }
        return left.contact.userId < right.contact.userId
    }
    guard limit > 0 else { return hits }
    return Array(hits.prefix(limit))
}
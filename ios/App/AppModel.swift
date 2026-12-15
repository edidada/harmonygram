/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation
import Observation
import HarmonygramAPI
import HarmonygramCore

/// One letter bucket in the sectioned directory.
struct ContactSection: Identifiable, Sendable {
    let letter: String
    let hits: [ContactHit]
    var id: String { letter }
}

/// Client session state machine for the UI layer.
///
/// Two backends are wired on purpose:
/// - `.demo` seeds a local scripted feed so the app is usable without a server;
/// - `.live` drives a real `RpcClient` over HGTP/1 once an endpoint is set.
/// The UI never talks to a transport directly, which keeps the views testable
/// and mirrors the Telegram-iOS split between `TelegramCore` and `TelegramUI`.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case signedOut
        case signedIn
    }

    enum Mode: String, CaseIterable, Identifiable {
        case demo
        case live

        var id: String { rawValue }
        var label: String { self == .demo ? "演示数据" : "连接服务器" }
    }

    var phase: Phase = .signedOut
    var mode: Mode = .demo
    var endpoint: String = "https://hg.example.com"
    var phone: String = ""
    var code: String = ""
    var statusLine: String = ""
    var busy = false

    private(set) var chats: [ChatSummary] = []
    private(set) var messages: [Int64: [ChatMessage]] = [:]
    private(set) var tracker: PtsTracker?

    /// Directory shown in the contacts tab; refreshed by `refreshContacts()`.
    private(set) var contacts: [Contact] = []
    /// Current contacts query, normalized by the core before ranking.
    var contactQuery: String = ""

    /// Secret-chat sessions keyed by chat id. Only live sessions are kept; a
    /// closed session is dropped, because holding a dead chain is a liability
    /// with no user-visible benefit.
    private(set) var secretSessions: [Int64: SecretChatSession] = [:]
    /// Fingerprint per chat, captured when the session is established.
    private(set) var secretFingerprints: [Int64: String] = [:]
    private(set) var secretStatus: String = ""
    /// Local-only file ids for attachments picked in the demo build.
    private var nextFileId: UInt32 = 1000

    private var state = ChatState.empty
    private var client: RpcClient?
    private var demoTask: Task<Void, Never>?
    private var demoClock: Int64 = 1_797_323_520

    func bootstrap() async {
        Logger.install(minimum: .debug, sink: SystemLogSink.make())
        if mode == .demo {
            seedDemo()
        }
    }

    // MARK: - Session

    func sendCode() async {
        busy = true
        defer { busy = false }
        switch mode {
        case .demo:
            try? await Task.sleep(nanoseconds: 300_000_000)
            statusLine = "演示模式：验证码填 \(Self.demoCode) 即可"
        case .live:
            do {
                let reply = try await rpc().invoke(method: "auth.sendCode", payload: BytesWriter().string(phone).finish())
                statusLine = "已发送，服务端回执 \(reply.count) 字节"
            } catch {
                statusLine = "发送失败：\(error)"
            }
        }
    }

    func signIn() async {
        busy = true
        defer { busy = false }
        switch mode {
        case .demo:
            guard code == Self.demoCode || code.isEmpty else {
                statusLine = "验证码不对，演示码是 \(Self.demoCode)"
                return
            }
            phase = .signedIn
            statusLine = ""
            startDemoFeed()
        case .live:
            do {
                let payload = BytesWriter().string(phone).string(code).finish()
                _ = try await rpc().invoke(method: "auth.signIn", payload: payload)
                phase = .signedIn
                statusLine = ""
            } catch {
                statusLine = "登录失败：\(error)"
            }
        }
    }

    func signOut() {
        demoTask?.cancel()
        demoTask = nil
        client = nil
        phase = .signedOut
        state = .empty
        chats = []
        messages = [:]
        code = ""
    }

    // MARK: - Data

    func messages(in chatId: Int64) -> [ChatMessage] {
        messages[chatId] ?? []
    }

    func send(text: String, to chatId: Int64) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        demoClock += 1
        let message = ChatMessage(
            msgId: MsgId(hi: UInt32(demoClock), lo: 0),
            chatId: chatId,
            senderId: 1,
            date: demoClock,
            text: trimmed,
            outgoing: true
        )
        apply(.newMessage(message: message, chatTitle: nil))
    }

    func markRead(chatId: Int64) {
        guard let last = messages[chatId]?.last else { return }
        apply(.readHistory(chatId: chatId, maxId: last.msgId))
    }

    // MARK: - Attachments

    /// Sends an attachment. The message carries a preview string so the chat
    /// list, search and VoiceOver keep working without decoding the media.
    func sendMedia(_ media: MessageMedia, to chatId: Int64) {
        do {
            try media.validate()
        } catch {
            secretStatus = "附件不合法：\(error)"
            return
        }
        demoClock += 1
        let message = ChatMessage(
            msgId: MsgId(hi: UInt32(demoClock), lo: 0),
            chatId: chatId,
            senderId: 1,
            date: demoClock,
            text: describeMedia(media),
            outgoing: true,
            media: media
        )
        apply(.newMessage(message: message, chatTitle: nil))
    }

    /// Allocates the next local file id. A production build gets this from the
    /// upload response instead.
    func allocateFileId() -> UInt32 {
        defer { nextFileId += 1 }
        return nextFileId
    }

    /// Builds a photo descriptor from a picked image, so the demo build can
    /// attach something real without a file service.
    func attachPhoto(chatId: Int64, size: Int, width: Int?, height: Int?) {
        guard let byteCount = UInt32(exactly: size), byteCount > 0 else { return }
        let pixelWidth = width.flatMap { UInt32(exactly: $0) }
        let pixelHeight = height.flatMap { UInt32(exactly: $0) }
        guard let media = try? MessageMedia(
            kind: .photo,
            fileId: allocateFileId(),
            size: byteCount,
            mime: "image/jpeg",
            width: pixelWidth,
            height: pixelHeight
        ) else { return }
        sendMedia(media, to: chatId)
    }

    /// Builds a document descriptor. The mime is whatever the file importer
    /// reported; an empty value becomes octet-stream rather than an invalid
    /// descriptor the codec would reject later.
    func attachDocument(chatId: Int64, name: String, bytes: Int, mime: String) {
        guard let byteCount = UInt32(exactly: bytes), byteCount > 0 else { return }
        let resolvedMime = mime.isEmpty ? "application/octet-stream" : mime
        guard let media = try? MessageMedia(
            kind: .document,
            fileId: allocateFileId(),
            size: byteCount,
            mime: resolvedMime
        ) else { return }
        sendMedia(media, to: chatId)
    }

    // MARK: - Contacts

    /// Ranks the directory. The scorer is shared with the ArkTS client, so the
    /// order here and on HarmonyOS is identical for the same query.
    var contactHits: [ContactHit] {
        searchContacts(contacts, query: contactQuery)
    }

    /// Sectioned directory for browsing; empty while a query is active.
    var contactSections: [ContactSection] {
        guard normalizeSearchText(contactQuery).isEmpty else { return [] }
        var buckets: [String: [ContactHit]] = [:]
        for hit in contactHits {
            let letter = Self.letter(of: hit.contact)
            buckets[letter, default: []].append(hit)
        }
        return buckets.keys
            .sorted { left, right in
                if left == "#" { return false }
                if right == "#" { return true }
                return left < right
            }
            .map { ContactSection(letter: $0, hits: buckets[$0] ?? []) }
    }

    private static func letter(of contact: Contact) -> String {
        let normalized = normalizeSearchText(contact.displayName)
        guard let head = normalized.first else { return "#" }
        if head.isASCII, head.isLetter {
            return String(head).uppercased()
        }
        return "#"
    }

    func refreshContacts() {
        guard contacts.isEmpty else { return }
        contacts = [
            Contact(userId: 101, displayName: "Alice", username: "alice", phone: "+8613800000101"),
            Contact(userId: 102, displayName: "Bob", username: "bob_dev", phone: "+8613800000102"),
            Contact(userId: 103, displayName: "张伟", username: "zhangwei", phone: "13900000103"),
            Contact(userId: 104, displayName: "Carol Wu", username: "carol"),
            Contact(userId: 105, displayName: "Alicia Keys", username: "aliciak"),
            Contact(userId: 106, displayName: "Dave", username: "dave_x", phone: "+8613800000106")
        ]
    }

    /// Opens (or closes) a secret session for one chat.
    ///
    /// Demo build: the shared secret is generated locally, so there is no peer
    /// and no authentication — the UI says so instead of pretending. A
    /// production build feeds the X25519 output of the real handshake here.
    func toggleSecret(chatId: Int64) {
        if secretSessions[chatId] != nil {
            secretSessions.removeValue(forKey: chatId)
            secretFingerprints.removeValue(forKey: chatId)
            secretStatus = "加密会话已结束，密钥已丢弃"
            return
        }
        var secret = [UInt8](repeating: 0, count: 32)
        var salt = [UInt8](repeating: 0, count: 32)
        for index in 0..<32 {
            secret[index] = UInt8.random(in: 0...255)
            salt[index] = UInt8.random(in: 0...255)
        }
        let sessionId = UInt32.random(in: 1...UInt32.max)
        do {
            let session = try SecretChatSession.fromSharedSecret(
                sessionId: sessionId,
                sharedSecret: secret,
                salt: salt,
                role: .initiator
            )
            secretSessions[chatId] = session
            let shown = fingerprint(of: secret)
            secretFingerprints[chatId] = shown
            secretStatus = "本地示例会话（未与对端协商），指纹 \(shown)"
        } catch {
            secretStatus = "建立加密会话失败：\(error)"
        }
    }

    /// Eight groups of four hex digits, the same shape the ArkTS client shows.
    func fingerprint(chatId: Int64) -> String {
        secretFingerprints[chatId] ?? ""
    }

    private func fingerprint(of secret: [UInt8]) -> String {
        let primitives = CryptoKitPrimitives()
        let digest = primitives.hmacSHA256(key: secret, data: Array("hgtp1-secret-fingerprint-v1".utf8))
        let hex = digest.prefix(16).map { String(format: "%02x", $0) }.joined()
        var groups: [String] = []
        var index = hex.startIndex
        while index < hex.endIndex, let next = hex.index(index, offsetBy: 4, limitedBy: hex.endIndex) {
            groups.append(String(hex[index..<next]))
            index = next
        }
        return groups.joined(separator: " ")
    }

    /// Seals text for the chat's secret session and returns the wire bytes.
    func seal(_ text: String, chatId: Int64) -> [UInt8]? {
        guard let session = secretSessions[chatId] else { return nil }
        do {
            let envelope = try session.encrypt(Array(text.utf8))
            let writer = BytesWriter()
            writeSecretEnvelope(writer, envelope)
            return writer.finish()
        } catch {
            secretStatus = "加密失败：\(error)"
            return nil
        }
    }

    // MARK: - Internals

    static let demoCode = "00000"

    private func rpc() -> RpcClient {
        if let client { return client }
        guard let url = URL(string: endpoint), url.scheme != nil else {
            preconditionFailure("invalid endpoint \(endpoint)")
        }
        let transport = HttpTransport(endpoint: url)
        let made = RpcClient(transport: transport, ids: MsgIdGenerator(nowMs: { Int64(Date().timeIntervalSince1970 * 1000) }))
        client = made
        return made
    }

    private func apply(_ update: Update) {
        state = ChatStore.apply(update, to: state)
        chats = state.chats
        messages = state.messages
    }

    private func seedDemo() {
        let scripts: [(Int64, String, [String])] = [
            (101, "Alice", ["在吗？", "HGTP/1 的帧格式我通了", "Swift 侧也跑起来了"]),
            (102, "产品群", ["iOS 客户端分支开好了", "目标是 Telegram-iOS 那套分层"]),
            (103, "Bob", ["晚点对一下 updates 补偿逻辑"])
        ]
        for (index, script) in scripts.enumerated() {
            for (offset, line) in script.2.enumerated() {
                demoClock += 1
                let message = ChatMessage(
                    msgId: MsgId(hi: UInt32(demoClock), lo: 0),
                    chatId: script.0,
                    senderId: script.0,
                    date: demoClock,
                    text: line,
                    outgoing: offset % 3 == 0 && index == 1
                )
                apply(.newMessage(message: message, chatTitle: script.1))
            }
        }
    }

    private func startDemoFeed() {
        demoTask?.cancel()
        demoTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard let self, !Task.isCancelled else { return }
                self.demoClock += 1
                let line = "心跳 \(self.demoClock % 100)，CI 仍在线"
                let message = ChatMessage(
                    msgId: MsgId(hi: UInt32(self.demoClock), lo: 0),
                    chatId: 101,
                    senderId: 101,
                    date: self.demoClock,
                    text: line,
                    outgoing: false
                )
                self.apply(.newMessage(message: message, chatTitle: "Alice"))
            }
        }
    }
}
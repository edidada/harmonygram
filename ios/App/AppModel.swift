/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation
import Observation
import HarmonygramAPI
import HarmonygramCore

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
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import XCTest
@testable import HarmonygramCore

final class ChatStoreTests: XCTestCase {
    private let chatId: Int64 = 42

    private func message(_ second: UInt32, _ text: String, outgoing: Bool = false, chat: Int64? = nil) -> ChatMessage {
        ChatMessage(
            msgId: MsgId(hi: second, lo: 0),
            chatId: chat ?? chatId,
            senderId: outgoing ? 1 : 2,
            date: Int64(second),
            text: text,
            outgoing: outgoing
        )
    }

    private func seeded(_ messages: [ChatMessage]) -> ChatState {
        messages.reduce(ChatState.empty) { state, message in
            ChatStore.apply(.newMessage(message: message, chatTitle: "Alice"), to: state)
        }
    }

    func testFirstMessageCreatesChatAndCountsUnread() {
        let state = seeded([message(100, "hello")])
        XCTAssertEqual(state.chats.count, 1)
        XCTAssertEqual(state.chats[0].title, "Alice")
        XCTAssertEqual(state.chats[0].unreadCount, 1)
        XCTAssertEqual(state.chats[0].lastPreview, "hello")
        XCTAssertEqual(state.chats[0].lastDate, 100)
    }

    func testOutgoingMessageDoesNotRaiseUnread() {
        let state = seeded([message(100, "sent", outgoing: true)])
        XCTAssertEqual(state.chats[0].unreadCount, 0)
    }

    func testMessagesStayInMsgIdOrder() {
        let state = seeded([message(102, "third"), message(100, "first"), message(101, "second")])
        XCTAssertEqual(state.messages(in: chatId).map(\.text), ["first", "second", "third"])
    }

    func testLateOlderMessageKeepsNewestPreview() {
        var state = seeded([message(102, "newest")])
        state = ChatStore.apply(.newMessage(message: message(100, "older"), chatTitle: nil), to: state)
        XCTAssertEqual(state.chats[0].lastPreview, "newest")
        XCTAssertEqual(state.chats[0].unreadCount, 2)
    }

    func testReplayIsIgnored() {
        let first = seeded([message(100, "hello")])
        let second = ChatStore.apply(.newMessage(message: message(100, "hello"), chatTitle: nil), to: first)
        XCTAssertEqual(second.messages(in: chatId).count, 1)
    }

    func testLongPreviewIsTruncated() {
        let long = String(repeating: "x", count: 300)
        let state = seeded([message(100, long)])
        XCTAssertEqual(state.chats[0].lastPreview.count, 121)
        XCTAssertTrue(state.chats[0].lastPreview.hasSuffix("…"))
    }

    func testEditUpdatesTextAndPreview() {
        var state = seeded([message(100, "typo")])
        state = ChatStore.apply(
            .editMessage(chatId: chatId, msgId: MsgId(hi: 100, lo: 0), text: "fixed", editedAt: 170),
            to: state
        )
        XCTAssertEqual(state.messages(in: chatId)[0].text, "fixed")
        XCTAssertEqual(state.messages(in: chatId)[0].editedAt, 170)
        XCTAssertEqual(state.chats[0].lastPreview, "fixed")
    }

    func testDeleteLeavesTombstone() {
        var state = seeded([message(100, "one"), message(101, "two")])
        state = ChatStore.apply(
            .deleteMessages(chatId: chatId, msgIds: [MsgId(hi: 100, lo: 0)]),
            to: state
        )
        let list = state.messages(in: chatId)
        XCTAssertEqual(list.count, 2)
        XCTAssertTrue(list[0].deleted)
        XCTAssertEqual(list[0].text, "")
        XCTAssertFalse(list[1].deleted)
    }

    func testDeleteUpdatesPreview() {
        var state = seeded([message(100, "bye")])
        state = ChatStore.apply(
            .deleteMessages(chatId: chatId, msgIds: [MsgId(hi: 100, lo: 0)]),
            to: state
        )
        XCTAssertEqual(state.chats[0].lastPreview, "[deleted]")
    }

    func testReadHistoryRecountsUnread() {
        var state = seeded([message(100, "a"), message(101, "b"), message(102, "c")])
        XCTAssertEqual(state.chats[0].unreadCount, 3)
        state = ChatStore.apply(.readHistory(chatId: chatId, maxId: MsgId(hi: 101, lo: 0)), to: state)
        XCTAssertEqual(state.chats[0].unreadCount, 1)
    }

    func testPinnedChatFloatsToTop() {
        var state = seeded([message(200, "newer")])
        state = ChatStore.apply(
            .newMessage(message: message(100, "older", chat: 7), chatTitle: "Carol"),
            to: state
        )
        XCTAssertEqual(state.chats.map(\.chatId), [42, 7])
        state = ChatStore.apply(.chatMeta(chatId: 7, title: nil, pinned: true, muted: nil, online: nil), to: state)
        XCTAssertEqual(state.chats.map(\.chatId), [7, 42])
    }

    func testPartialMetadataUpdate() {
        var state = seeded([message(100, "hi")])
        state = ChatStore.apply(.chatMeta(chatId: chatId, title: nil, pinned: nil, muted: true, online: true), to: state)
        XCTAssertTrue(state.chats[0].muted)
        XCTAssertTrue(state.chats[0].online)
        XCTAssertEqual(state.chats[0].title, "Alice")
    }

    func testUnknownChatMetadataIsNoOp() {
        let state = ChatState.empty
        let next = ChatStore.apply(.chatMeta(chatId: 1, title: nil, pinned: nil, muted: true, online: nil), to: state)
        XCTAssertTrue(next.chats.isEmpty)
    }

    func testReduceFoldsBatchInOrder() {
        let updates: [Update] = [
            .newMessage(message: message(100, "a"), chatTitle: "Alice"),
            .newMessage(message: message(101, "b"), chatTitle: nil),
            .readHistory(chatId: chatId, maxId: MsgId(hi: 101, lo: 0))
        ]
        let state = ChatStore.reduce(.empty, updates)
        XCTAssertEqual(state.chats[0].unreadCount, 0)
        XCTAssertEqual(state.chats[0].lastPreview, "b")
        XCTAssertEqual(state.totalUnread, 0)
    }
}
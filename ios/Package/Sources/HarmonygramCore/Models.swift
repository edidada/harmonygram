/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// A chat row as rendered in the chat list.
public struct ChatSummary: Hashable, Sendable {
    public let chatId: Int64
    public let title: String
    public let unreadCount: Int
    public let lastDate: Int64
    public let lastMessageId: MsgId?
    public let lastPreview: String
    public let pinned: Bool
    public let muted: Bool
    public let online: Bool

    public init(
        chatId: Int64,
        title: String,
        unreadCount: Int,
        lastDate: Int64,
        lastMessageId: MsgId?,
        lastPreview: String,
        pinned: Bool,
        muted: Bool,
        online: Bool
    ) {
        self.chatId = chatId
        self.title = title
        self.unreadCount = unreadCount
        self.lastDate = lastDate
        self.lastMessageId = lastMessageId
        self.lastPreview = lastPreview
        self.pinned = pinned
        self.muted = muted
        self.online = online
    }

    public func copy(
        title: String? = nil,
        unreadCount: Int? = nil,
        lastDate: Int64? = nil,
        lastPreview: String? = nil,
        pinned: Bool? = nil,
        muted: Bool? = nil,
        online: Bool? = nil
    ) -> ChatSummary {
        ChatSummary(
            chatId: chatId,
            title: title ?? self.title,
            unreadCount: unreadCount ?? self.unreadCount,
            lastDate: lastDate ?? self.lastDate,
            lastMessageId: lastMessageId,
            lastPreview: lastPreview ?? self.lastPreview,
            pinned: pinned ?? self.pinned,
            muted: muted ?? self.muted,
            online: online ?? self.online
        )
    }
}

/// A single message inside a chat.
public struct ChatMessage: Hashable, Sendable {
    public let msgId: MsgId
    public let chatId: Int64
    public let senderId: Int64
    public let date: Int64
    public let text: String
    public let outgoing: Bool
    public let editedAt: Int64?
    public let deleted: Bool
    /// Attachment descriptor when the message carries media instead of plain text.
    public let media: MessageMedia?

    public init(
        msgId: MsgId,
        chatId: Int64,
        senderId: Int64,
        date: Int64,
        text: String,
        outgoing: Bool,
        editedAt: Int64? = nil,
        deleted: Bool = false,
        media: MessageMedia? = nil
    ) {
        self.msgId = msgId
        self.chatId = chatId
        self.senderId = senderId
        self.date = date
        self.text = text
        self.outgoing = outgoing
        self.editedAt = editedAt
        self.deleted = deleted
        self.media = media
    }
}

/// Full client side conversation index. Immutable by contract.
public struct ChatState: Sendable {
    public var chats: [ChatSummary]
    public var messages: [Int64: [ChatMessage]]

    public init(chats: [ChatSummary] = [], messages: [Int64: [ChatMessage]] = [:]) {
        self.chats = chats
        self.messages = messages
    }

    public static let empty = ChatState()

    public func messages(in chatId: Int64) -> [ChatMessage] {
        messages[chatId] ?? []
    }

    public var totalUnread: Int {
        chats.reduce(0) { $0 + $1.unreadCount }
    }
}

/// Result of a monotonic local-state reconciliation (see `PtsTracker`).
public struct LocalState: Equatable, Sendable {
    public var pts: Int
    public var qts: Int
    public var seq: Int
    public var date: Int64

    public init(pts: Int, qts: Int, seq: Int, date: Int64) {
        self.pts = pts
        self.qts = qts
        self.seq = seq
        self.date = date
    }
}
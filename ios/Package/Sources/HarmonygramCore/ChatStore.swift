/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import Foundation

/// One server update, mirroring the ArkTS `Update` union.
public enum Update: Sendable {
    case newMessage(message: ChatMessage, chatTitle: String?)
    case editMessage(chatId: Int64, msgId: MsgId, text: String, editedAt: Int64)
    case deleteMessages(chatId: Int64, msgIds: [MsgId])
    case readHistory(chatId: Int64, maxId: MsgId)
    case chatMeta(chatId: Int64, title: String?, pinned: Bool?, muted: Bool?, online: Bool?)
}

/// Pure reducer over the immutable `ChatState`.
///
/// Rules the tests pin down: messages are stored in `msgId` order regardless of
/// arrival order, replayed ids are ignored, deletes leave tombstones so the
/// sequence index never shifts, and `readHistory` recounts the unread badge.
public enum ChatStore {
    static let previewLimit = 120

    public static func reduce(_ state: ChatState, _ updates: [Update]) -> ChatState {
        updates.reduce(state) { apply($1, to: $0) }
    }

    public static func apply(_ update: Update, to state: ChatState) -> ChatState {
        switch update {
        case let .newMessage(message, chatTitle):
            return applyNewMessage(message, chatTitle: chatTitle, to: state)
        case let .editMessage(chatId, msgId, text, editedAt):
            return applyEdit(chatId: chatId, msgId: msgId, text: text, editedAt: editedAt, to: state)
        case let .deleteMessages(chatId, msgIds):
            return applyDelete(chatId: chatId, msgIds: msgIds, to: state)
        case let .readHistory(chatId, maxId):
            return applyReadHistory(chatId: chatId, maxId: maxId, to: state)
        case let .chatMeta(chatId, title, pinned, muted, online):
            return applyMeta(
                chatId: chatId,
                title: title,
                pinned: pinned,
                muted: muted,
                online: online,
                to: state
            )
        }
    }

    private static func applyNewMessage(_ message: ChatMessage, chatTitle: String?, to state: ChatState) -> ChatState {
        var list = state.messages(in: message.chatId)
        if list.contains(where: { $0.msgId == message.msgId }) {
            return state
        }
        list = insertSorted(message, into: list)

        let known = state.chats.first { $0.chatId == message.chatId }
        let isLatest: Bool
        if let known, let lastId = known.lastMessageId {
            isLatest = message.msgId > lastId
        } else {
            isLatest = true
        }

        let base = known ?? ChatSummary(
            chatId: message.chatId,
            title: chatTitle ?? "",
            unreadCount: 0,
            lastDate: message.date,
            lastMessageId: nil,
            lastPreview: "",
            pinned: false,
            muted: false,
            online: false
        )

        let unreadDelta = (!message.outgoing && !message.deleted) ? 1 : 0
        var updated = base.copy(
            title: chatTitle ?? base.title,
            unreadCount: base.unreadCount + unreadDelta,
            lastDate: isLatest ? message.date : base.lastDate,
            lastPreview: isLatest ? preview(of: message) : base.lastPreview
        )
        if isLatest {
            updated = ChatSummary(
                chatId: updated.chatId,
                title: updated.title,
                unreadCount: updated.unreadCount,
                lastDate: updated.lastDate,
                lastMessageId: message.msgId,
                lastPreview: updated.lastPreview,
                pinned: updated.pinned,
                muted: updated.muted,
                online: updated.online
            )
        }

        var next = state
        next.chats = place(updated, in: state.chats)
        next.messages[message.chatId] = list
        return next
    }

    private static func applyEdit(
        chatId: Int64,
        msgId: MsgId,
        text: String,
        editedAt: Int64,
        to state: ChatState
    ) -> ChatState {
        var list = state.messages(in: chatId)
        guard let index = list.firstIndex(where: { $0.msgId == msgId }) else {
            return state
        }
        let original = list[index]
        list[index] = ChatMessage(
            msgId: original.msgId,
            chatId: original.chatId,
            senderId: original.senderId,
            date: original.date,
            text: text,
            outgoing: original.outgoing,
            editedAt: editedAt,
            deleted: original.deleted,
            media: original.media
        )

        var next = state
        next.messages[chatId] = list
        if let chat = state.chats.first(where: { $0.chatId == chatId }),
           chat.lastMessageId == msgId {
            next.chats = place(chat.copy(lastPreview: preview(of: list.last)), in: state.chats)
        }
        return next
    }

    private static func applyDelete(chatId: Int64, msgIds: [MsgId], to state: ChatState) -> ChatState {
        var list = state.messages(in: chatId)
        guard !list.isEmpty else { return state }
        let targets = Set(msgIds)
        list = list.map { message in
            guard targets.contains(message.msgId) else { return message }
            return ChatMessage(
                msgId: message.msgId,
                chatId: message.chatId,
                senderId: message.senderId,
                date: message.date,
                text: "",
                outgoing: message.outgoing,
                editedAt: message.editedAt,
                deleted: true,
                media: message.media
            )
        }

        var next = state
        next.messages[chatId] = list
        if let chat = state.chats.first(where: { $0.chatId == chatId }) {
            next.chats = place(chat.copy(lastPreview: preview(of: list.last)), in: state.chats)
        }
        return next
    }

    private static func applyReadHistory(chatId: Int64, maxId: MsgId, to state: ChatState) -> ChatState {
        guard let chat = state.chats.first(where: { $0.chatId == chatId }) else {
            return state
        }
        let list = state.messages(in: chatId)
        let unread = list.filter { !$0.outgoing && !$0.deleted && $0.msgId > maxId }.count
        guard unread != chat.unreadCount else { return state }

        var next = state
        next.chats = place(chat.copy(unreadCount: unread), in: state.chats)
        return next
    }

    private static func applyMeta(
        chatId: Int64,
        title: String?,
        pinned: Bool?,
        muted: Bool?,
        online: Bool?,
        to state: ChatState
    ) -> ChatState {
        guard let chat = state.chats.first(where: { $0.chatId == chatId }) else {
            return state
        }
        var next = state
        next.chats = place(
            chat.copy(title: title, pinned: pinned, muted: muted, online: online),
            in: state.chats
        )
        return next
    }

    private static func insertSorted(_ message: ChatMessage, into list: [ChatMessage]) -> [ChatMessage] {
        var copy = list
        let position = copy.firstIndex { $0.msgId > message.msgId } ?? copy.endIndex
        copy.insert(message, at: position)
        return copy
    }

    private static func preview(of message: ChatMessage?) -> String {
        guard let message else { return "" }
        if message.deleted { return "[deleted]" }
        if let media = message.media {
            let label = describeMedia(media)
            return message.text.isEmpty ? label : "\(label) \(message.text)"
        }
        if message.text.count > previewLimit {
            return String(message.text.prefix(previewLimit)) + "…"
        }
        return message.text
    }

    private static func place(_ chat: ChatSummary, in chats: [ChatSummary]) -> [ChatSummary] {
        var copy = chats
        if let index = copy.firstIndex(where: { $0.chatId == chat.chatId }) {
            copy[index] = chat
        } else {
            copy.append(chat)
        }
        copy.sort { left, right in
            if left.pinned != right.pinned { return left.pinned }
            if left.lastDate != right.lastDate { return right.lastDate < left.lastDate }
            return right.chatId < left.chatId
        }
        return copy
    }
}
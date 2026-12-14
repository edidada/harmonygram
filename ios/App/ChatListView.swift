/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import HarmonygramCore
import SwiftUI

struct ChatListView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.chats, id: \.chatId) { chat in
                    NavigationLink(value: chat.chatId) {
                        ChatRow(chat: chat)
                    }
                    .swipeActions {
                        Button("退出登录", role: .destructive) {
                            model.signOut()
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("消息")
            .navigationDestination(for: Int64.self) { chatId in
                ChatView(model: model, chatId: chatId, title: title(for: chatId))
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.signOut()
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                    }
                    .accessibilityLabel("退出登录")
                }
            }
            .overlay {
                if model.chats.isEmpty {
                    ContentUnavailableView("还没有会话", systemImage: "bubble.left.and.bubble.right")
                }
            }
        }
    }

    private func title(for chatId: Int64) -> String {
        model.chats.first { $0.chatId == chatId }?.title ?? "会话"
    }
}

private struct ChatRow: View {
    let chat: ChatSummary

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.15))
                Text(String(chat.title.prefix(1)))
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(chat.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if chat.muted {
                        Image(systemName: "bell.slash.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text(RelativeTime.text(for: chat.lastDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Text(chat.lastPreview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if chat.unreadCount > 0 {
                        Text("\(chat.unreadCount)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.accent))
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

enum RelativeTime {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static func text(for seconds: Int64) -> String {
        guard seconds > 0 else { return "" }
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }
}
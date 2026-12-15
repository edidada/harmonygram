/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import HarmonygramCore
import SwiftUI

struct MessageBubbleView: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.outgoing { Spacer(minLength: 48) }

            VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 2) {
                if let media = message.media, !message.deleted {
                    mediaBlock(media)
                }

                if message.media == nil || !captionIsPreview {
                    Text(message.deleted ? "该消息已删除" : message.text)
                        .font(.body)
                        .italic(message.deleted)
                        .foregroundStyle(message.outgoing ? Theme.outgoingText : Theme.incomingText)
                        .textSelection(.enabled)
                }

                HStack(spacing: 4) {
                    Text(RelativeTime.text(for: message.date))
                        .font(.caption2)
                    if message.editedAt != nil {
                        Text("已编辑")
                            .font(.caption2)
                    }
                }
                .foregroundStyle(message.outgoing ? Theme.outgoingText.opacity(0.7) : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: Theme.bubbleRadius, style: .continuous)
                    .fill(message.outgoing ? Theme.outgoing : Theme.incoming)
            )

            if !message.outgoing { Spacer(minLength: 48) }
        }
    }

    /// `sendMedia` fills the text body with the same preview the chat list
    /// shows, so the bubble must not print it a second time under the media.
    private var captionIsPreview: Bool {
        guard let media = message.media else { return false }
        return message.text == describeMedia(media)
    }

    @ViewBuilder
    private func mediaBlock(_ media: MessageMedia) -> some View {
        let isWide = media.kind == .photo || media.kind == .video
        VStack(spacing: 2) {
            Text(label(for: media))
                .font(isWide ? .caption : .body)
                .foregroundStyle(message.outgoing ? Theme.outgoingText.opacity(0.9) : .secondary)
            Text(subtitle(for: media))
                .font(.caption2)
                .foregroundStyle(message.outgoing ? Theme.outgoingText.opacity(0.7) : .secondary)
        }
        .frame(width: isWide ? 168 : nil, height: isWide ? 126 : 40)
        .frame(maxWidth: isWide ? nil : .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(message.outgoing ? Color.white.opacity(0.18) : Color.secondary.opacity(0.12))
        )
    }

    private func label(for media: MessageMedia) -> String {
        switch media.kind {
        case .photo: return "照片"
        case .video: return "视频"
        case .voice: return "▶ 语音"
        case .document: return "文件"
        }
    }

    /// Same fields, same order as the ArkTS bubble subtitle.
    private func subtitle(for media: MessageMedia) -> String {
        var parts: [String] = []
        if let width = media.width, let height = media.height {
            parts.append("\(width)×\(height)")
        }
        if let duration = media.durationMs {
            parts.append(formatDuration(duration))
        }
        parts.append(formatBytes(media.size))
        if media.kind == .document {
            parts.append(media.mime)
        }
        if media.thumbFileId != nil {
            parts.append("含缩略图")
        }
        return parts.joined(separator: " · ")
    }
}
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
                Text(message.deleted ? "该消息已删除" : message.text)
                    .font(.body)
                    .italic(message.deleted)
                    .foregroundStyle(message.outgoing ? Theme.outgoingText : Theme.incomingText)
                    .textSelection(.enabled)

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
}
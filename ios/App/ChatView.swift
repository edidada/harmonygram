/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import HarmonygramCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @Bindable var model: AppModel
    let chatId: Int64
    let title: String

    @State private var draft = ""
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false

    private var messages: [ChatMessage] { model.messages(in: chatId) }
    private var secretFingerprint: String { model.fingerprint(chatId: chatId) }
    private var secretActive: Bool { !secretFingerprint.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if secretActive {
                secretBanner
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(messages, id: \.msgId) { message in
                            MessageBubbleView(message: message)
                                .id(message.msgId)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .onChange(of: messages.count) {
                    guard let last = messages.last else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(last.msgId, anchor: .bottom)
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                Menu {
                    Button("照片") { showPhotoPicker = true }
                    Button("文件") { showFileImporter = true }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.accent)
                }
                .accessibilityLabel("添加附件")

                TextField("发消息", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Theme.incoming)
                    )

                Button {
                    model.send(text: draft, to: chatId)
                    draft = ""
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Theme.accent))
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .navigationTitle(secretActive ? "\(title) · 加密" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.toggleSecret(chatId: chatId)
                } label: {
                    Image(systemName: secretActive ? "lock.fill" : "lock.open")
                }
                .accessibilityLabel(secretActive ? "结束加密会话" : "开启加密会话")
            }
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $pickerItems,
            maxSelectionCount: 1,
            matching: .images
        )
        .onChange(of: pickerItems) { _, items in
            guard let item = items.first else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                pickerItems = []
                guard let data else { return }
                model.attachPhoto(chatId: chatId, size: data.count, width: nil, height: nil)
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
            let size = values?.fileSize ?? 0
            let mime = values?.contentType?.preferredMIMEType ?? ""
            model.attachDocument(chatId: chatId, name: url.lastPathComponent, bytes: size, mime: mime)
        }
        .onAppear { model.markRead(chatId: chatId) }
    }

    /// Green strip with the fingerprint both users should read to each other.
    private var secretBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("端到端加密已开启")
                    .font(.subheadline)
                Text("核对指纹 \(secretFingerprint)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.green.opacity(0.08))
    }
}
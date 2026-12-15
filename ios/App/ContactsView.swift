/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import HarmonygramCore
import SwiftUI

/// Contact directory.
///
/// Ranking lives in `HarmonygramCore.searchContacts`, which the ArkTS client
/// also uses; this view only decides how the already ordered rows are grouped.
/// Section headers are hidden while a query is active — an alphabetical header
/// over a relevance-ordered list is simply wrong.
struct ContactsView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack {
            Group {
                if model.contactHits.isEmpty {
                    ContentUnavailableView(
                        "没有匹配的联系人",
                        systemImage: "person.crop.circle.badge.questionmark",
                        description: Text("换个关键词，或按号码搜索")
                    )
                } else {
                    List {
                        if model.contactSections.isEmpty {
                            Section {
                                rows(model.contactHits)
                            }
                        } else {
                            ForEach(model.contactSections) { section in
                                Section(section.letter) {
                                    rows(section.hits)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("联系人")
            .searchable(text: $model.contactQuery, prompt: "搜索联系人或 @用户名")
            .onAppear { model.refreshContacts() }
        }
    }

    @ViewBuilder
    private func rows(_ hits: [ContactHit]) -> some View {
        ForEach(hits, id: \.contact.userId) { hit in
            ContactRow(hit: hit)
        }
    }
}

private struct ContactRow: View {
    let hit: ContactHit

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.15))
                Text(String(hit.contact.displayName.prefix(1)))
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(hit.contact.displayName)
                    .font(.body)
                    .lineLimit(1)
                Text(hit.contact.username.isEmpty ? "未设置用户名" : "@\(hit.contact.username)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if hit.reason == .phone {
                Text("号码匹配")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
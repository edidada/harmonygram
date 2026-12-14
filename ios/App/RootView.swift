/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            switch model.phase {
            case .signedOut:
                LoginView(model: model)
            case .signedIn:
                ChatListView(model: model)
            }
        }
        .tint(Theme.accent)
        .animation(.easeInOut(duration: 0.2), value: model.phase)
    }
}
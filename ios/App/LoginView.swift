/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import SwiftUI

struct LoginView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("数据源", selection: $model.mode) {
                        ForEach(AppModel.Mode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(model.mode == .demo
                         ? "演示模式不联网，用本地脚本生成会话，验证码固定 \(AppModel.demoCode)。"
                         : "连接模式走 HGTP/1 二进制 RPC，需要可达的网关地址。")
                }

                if model.mode == .live {
                    Section("网关") {
                        TextField("https://hg.example.com", text: $model.endpoint)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                }

                Section("手机号") {
                    TextField("+86 138 0000 0000", text: $model.phone)
                        .keyboardType(.phonePad)
                    Button("发送验证码") {
                        Task { await model.sendCode() }
                    }
                    .disabled(model.phone.isEmpty || model.busy)
                }

                Section("验证码") {
                    TextField("5 位数字", text: $model.code)
                        .keyboardType(.numberPad)
                    Button("登录") {
                        Task { await model.signIn() }
                    }
                    .disabled(model.busy)
                }

                if !model.statusLine.isEmpty {
                    Section {
                        Text(model.statusLine)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("HarmonyGram")
            .overlay {
                if model.busy {
                    ProgressView()
                }
            }
        }
    }
}
# HarmonyGram for iOS

An iOS client for the same HGTP/1 backend as the HarmonyOS app in this repo. The
module split follows **Telegram-iOS** on purpose — that project is the reference
for how a large messenger gets carved up — but the wire protocol is our own
(`spec/hgtp1-vectors.json`), and nothing here talks to Telegram servers.

## Module map

| Telegram-iOS | Here | Responsibility |
| --- | --- | --- |
| `TelegramCore` / `Postbox` | `HarmonygramCore` | Wire codec, msg_id generation, pts/seq reconciliation, immutable chat store, logging |
| `MtProtoKit` + `TelegramApi` | `HarmonygramAPI` | Framing, HTTP carrier, retry policy, unary RPC |
| `TelegramUI` | `App/` | SwiftUI screens, view model, demo feed |

The split matters because `HarmonygramCore` and `HarmonygramAPI` are
Foundation-only: they build and test on Linux/macOS without Xcode, which is what
the CI package job relies on. Only `App/` needs UIKit/SwiftUI.

## Layout

```
ios/
├── Package/                 SPM package, no Xcode project needed
│   ├── Sources/HarmonygramCore/
│   ├── Sources/HarmonygramAPI/
│   └── Tests/HarmonygramCoreTests/ + HarmonygramAPITests/
├── App/                     SwiftUI app sources
└── project.yml              XcodeGen spec; HarmonyGram.xcodeproj is generated
```

## Local commands

```bash
# library + tests, no Xcode required
swift test --package-path ios/Package

# app project and simulator build
brew install xcodegen
cd ios && xcodegen generate --spec project.yml
xcodebuild build -project ios/HarmonyGram.xcodeproj -scheme HarmonyGram \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

## Cross-language wire contract

`spec/hgtp1-vectors.json` is generated from the ArkTS implementation
(`npm run vectors`). Two test suites consume the same file:

- TypeScript: `commons/core/test/*.test.ts` plus `npm run vectors:check`
- Swift: `VectorConformanceTests` reads the file by walking up from `#filePath`

If one side changes the encoding, the other side's suite fails. That is the
whole point — the two clients must agree on bytes before they can agree on
anything else.

## Behaviour pinned by tests

- `msg_id` is `(seconds << 32) | (counter * 4)`, strictly increasing, and a
  backwards clock is an error rather than a silent duplicate.
- `pts` gaps and `seq` gaps are reported with exact ranges so the caller can ask
  the server for just the missing slice.
- Deletes leave tombstones: message indexes never shift under the UI.
- Retries happen only for retryable carrier failures and stop at the attempt cap.

## Status

`App/` is a working skeleton: login, chat list, conversation, send, unread badge,
edit/delete rendering. Media, contacts search, and E2E secret chats are on the
roadmap, not implemented.

## CI reality

This account has no macOS runner capacity (`macos-14` is rejected outright,
`macos-13/15` never get scheduled — see `runner-probe.yml`). So the workflow does
what it actually can:

- `swift build` + `swift test` inside `swift:5.9-jammy` on `ubuntu-latest` — 52
  XCTest cases including the wire-vector conformance suite, with LLVM coverage.
  This works because `HarmonygramCore` and `HarmonygramAPI` import Foundation only.
- `swiftc -parse ios/App/*.swift` — syntax gate. Type-checking the SwiftUI layer
  needs the macOS SDK.
- XcodeGen + `xcodebuild` for the simulator lives behind a manual
  `workflow_dispatch` input (`build_app`), so a missing macOS runner shows as
  skipped, never as a green build.
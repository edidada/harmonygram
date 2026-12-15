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
edit/delete rendering, media bubbles with a photo/file picker, a contacts tab
with the shared ranking, and a secret-chat toggle with a fingerprint strip.

What is real and what is not:

- Media: descriptor codec, persistence-friendly model and bubble rendering are
  real and vector-checked. The **file service client is real too**
  (`FileUploader` / `FileDownloader` / `FileServiceClient`), but the UI is not
  wired to it yet: the picker still builds a local descriptor, so the bubble
  shows a placeholder plus `1280×720 · 210 KB`.
- Files: chunked, resumable upload and download where the server owns progress
  via durable offsets, plus streaming SHA-256 verification. 125 XCTest cases
  cover it, including retry/cap semantics and digest mismatch.
- Contacts: `searchContacts` is the same algorithm as the ArkTS side and is
  vector-checked; the directory itself is sample data until the server exists.
- Secret chats: the **Double Ratchet** is real (DH ratchet step, header bound
  into the AAD, skip window, snapshot restore) and byte-compatible with the
  ArkTS implementation through the shared `ratchet` vectors. Post-compromise
  security is asserted, not just claimed: a session restored from a stolen
  snapshot cannot read messages the victim sends after ratcheting. Still
  missing: the handshake (X3DH or an equivalent prekey exchange), header
  encryption, persisted skipped keys and an audit. See `docs/PROTOCOL.md`
  § Double Ratchet.

## CI reality

This account has no macOS runner capacity (`macos-14` is rejected outright,
`macos-13/15` never get scheduled — see `runner-probe.yml`). So the workflow does
what it actually can:

- `swift build` + `swift test` inside `swift:5.9-jammy` on `ubuntu-latest` — the
  full XCTest suite including the wire-vector conformance suite, with LLVM
  coverage. This works because `HarmonygramCore` and `HarmonygramAPI` import
  Foundation only; AES-GCM and HKDF come from `swift-crypto`, which resolves
  inside the container.
- `swiftc -parse ios/App/*.swift` — syntax gate. Type-checking the SwiftUI layer
  needs the macOS SDK.
- XcodeGen + `xcodebuild` for the simulator lives behind a manual
  `workflow_dispatch` input (`build_app`), so a missing macOS runner shows as
  skipped, never as a green build.
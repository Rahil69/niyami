# Niyami — agent notes

Native iOS (SwiftUI) booking client for Maldivian. A hidden `WKWebView` drives
maldivian.aero / book.maldivian.aero; custom SwiftUI sits on top. The WebView is
shown only for a Turnstile tap and the BML payment page.

## Build & run

The iOS app lives under `ios/`. Run the build from there (or point
`-project` at `ios/Niyami.xcodeproj`):

```sh
cd ios
xcodebuild -project Niyami.xcodeproj -scheme Niyami \
  -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

Install/launch on a booted simulator:

```sh
xcrun simctl install booted ios/build/Build/Products/Debug-iphonesimulator/Niyami.app
xcrun simctl launch booted me.yazak.niyami
```

## Conventions

- Swift 5 language mode, iOS 17+. Observation framework (`@Observable`), not
  `ObservableObject`/`@Published`. `@Bindable var vm` in views that bind.
- One type per file with the standard header block. `Features/<Feature>/`,
  `Shared/`, `Support/`, `Engine/`. Views are `…View`; the flow store is
  `BookingViewModel`.
- The project uses a file-system-synchronized group: new files dropped under
  `Niyami/` are picked up automatically, no project edits.
- What users see in the Inbox is `Features/Inbox/ChangeLog.swift`: add an entry on top
  when something they'd notice ships.

## The engine

`docs/` is the spec: the page map (FPOW/ALPI/APIS/DFSR/PURC/CONF), the per-step
field tables, and the payment hand-off. `Engine/WebViewDriver.swift` mirrors the
page helpers; `Engine/BookingSession.swift` holds the engine state and steps.

Do not add Turnstile stealth flags or a custom User-Agent — keep the WebView's
own UA (a desktop UA trips Turnstile 600010). Turnstile and payment are
human-in-the-loop by design.

## Not yet validated

The passenger → payment chain is built from the docs but hasn't been run against
a live payload (needs a Turnstile tap; running it holds real seats / charges a
card). The exact ALPI/APIS/DFSR ordering and the result/traveller parsing need a
real run to confirm — `submitForm` accepts a loose set of next pageIds for now.
Round-trip booking is disabled (needs the return flight/reco ids).

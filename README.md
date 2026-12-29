# Niyami

A native iOS booking client for Maldivian (maldivian.aero).

The airline has no public API — a booking crosses three sites and is gated by
Cloudflare Turnstile and an engine browser-check. Niyami drives a **hidden
`WKWebView`** through the real flow and renders **custom SwiftUI** on top. The
WebView is only shown for a Turnstile tap and the BML card-payment page.

## Layout

```
ios/                       Native iOS app (SwiftUI)
  Niyami.xcodeproj
  Niyami/
    NiyamiApp.swift        App entry
    ContentView.swift      Root: hidden WebView + native UI
    Engine/
      WebViewDriver.swift  WKWebView primitives (load, readPage, waitForPage,
                           fillAndSubmit, AjaxCall) + JSON walker
      BookingSession.swift Engine state (pageTicket, jsessionid, pageId) + steps
    Shared/                Models (Airport, FareOption, Traveller, …)
    Support/               DriverWebView, shared chrome
    Features/              Search · Results · Passengers · Review · Confirmation
android/                   Native Android app (planned)
docs/                      Reverse-engineered engine/payment flow (the spec)
```

## Flow

`search → FPOW/FDCT → fare check (ALPI) → passenger details → review (PURC) →
hold seats → BML payment → CONF`. The two irreversible steps (seat hold and
payment) are gated behind an explicit confirmation.

See `docs/` for the field tables and page map.

## Build & run

```sh
xcodebuild -project ios/Niyami.xcodeproj -scheme Niyami \
  -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone 17' build
```

Or open `ios/Niyami.xcodeproj` in Xcode and run. iOS 17+.

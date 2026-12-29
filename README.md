# Niyami

Native iOS and Android booking clients for Maldivian (maldivian.aero).

The airline has no public API — a booking crosses three sites and is gated by
Cloudflare Turnstile and an engine browser-check. Niyami uses a hidden browser
for the airline search and shows it when verification needs a tap. SwiftUI
and Jetpack Compose provide the native booking and card payment screens.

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
android/                   Native Android app (Kotlin and Jetpack Compose)
  src/main/assets/         Airline WebView scripts
  src/main/java/me/yazak/niyami/
    MainActivity.kt        App entry and shared UI
    Flights.kt             Home, search and fare tickets
    Booking.kt             Flow state and passenger submissions
    Engine.kt              WebView and airline HTTP client
    Passenger*.kt          Details, encrypted saved profiles and review
    Bank.kt                BML checkout and 3-D Secure
    CardPayment.kt         Card entry and bank challenges
  src/test/                JVM tests for pricing, profiles and payment
  src/androidTest/         Compose and WebView integration tests
  src/sharedTest/          Simulated bank responses used by both suites
docs/                      Reverse-engineered engine/payment flow (the spec)
```

## Flow

`search → FPOW/FDCT → fare check (ALPI) → passenger details → review (PURC) →
hold seats → BML payment → CONF`. The two irreversible steps (seat hold and
payment) are gated behind an explicit confirmation.

See `docs/` for the field tables and page map.

## Build & run

### Android

Open `android/` in Android Studio with JDK 17 or 21 and Android SDK 36.
The app runs on Android 8.0 (API 26) and later. From PowerShell with
`JAVA_HOME` and `ANDROID_HOME` configured, run

```powershell
cd android
.\gradlew.bat assembleDebug testDebugUnitTest lintDebug
.\gradlew.bat installDebug
```

The APK is in `android/build/outputs/apk/debug/Niyami-debug.apk`.

To run the UI tests on a dedicated Android emulator, run
`./gradlew.bat connectedDebugAndroidTest` from `android/`. The tests use local
HTML, simulated airline and bank responses, and a separate passenger file.
They exercise the booking and payment screens without creating an order.
The delayed confirmation test waits for the actual checkout timeout.

Both checkout paths require acceptance of the terms and a second tap to
hold seats. The native path uses Kotlin HTTP clients. The WebView path
forwards the signed airline form and switches to native card entry at BML.
If BML confirms payment but the airline never returns `CONF`, Android shows
**Payment received** with a reference. Only `CONF` shows **You're booked**.
Saved passenger profiles are encrypted with a device-local Android Keystore
key. The app does not save card fields or one-time codes to the profile.

Live testing on an Android 15 emulator reached the passenger form after a
one-way fare check. Passenger submission, seat holds, bank authentication
and ticket confirmation still need live validation. Continuing from review
in the app can hold real seats. Return trips are search-only on both platforms.

### iOS

```sh
xcodebuild -project ios/Niyami.xcodeproj -scheme Niyami \
  -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone 17' build
```

Or open `ios/Niyami.xcodeproj` in Xcode and run. iOS 17+.

# Niyami for Android

Getting around the Maldives, as a native Android app: Maldivian flights (maldivian.aero)
and RTL's buses and ferries (rtl.mv), from the Transport app.

The app opens on **Book a flight**. Its **RTL** pill turns that page into RTL's: the title, pills,
route and button travel to their places on a sheet over the live map, and back again with
**Flights**. The arrow at the top leads to the home screen.

In RTL everything is on that sheet, with no bar at the foot. Swiped down it shows only the **Bus**
and **Ferry** pills, half way the trip search, and swiped up also tickets, favourites and routes.
A route or stop on the map is a smaller sheet: swipe it up for the whole page, or down to close it.

The home screen and flights started as the port in commit `3e37769`.
They follow the iOS design up to commit `8b1aeab`, and share it with RTL through `:design`.

## Flights

The airline has no public API: a booking crosses three sites and is gated by Cloudflare
Turnstile and an engine browser check. Niyami drives a **hidden WebView** through the real
flow and draws **Jetpack Compose** screens on top. The WebView is only shown when Turnstile
wants a tap, or if the payment hand-off gets stuck.

## Build and run

Open the folder in Android Studio, or:

```sh
./gradlew assembleDebug                # build the app
./gradlew installDebug                 # put it on a connected phone or emulator
./gradlew testDebugUnitTest :rtl:domain:test   # both services; payments against stand-ins
./gradlew connectedDebugAndroidTest    # in the real app; RTL's data is live, but orders are faked
```

From a terminal, `JAVA_HOME` must point at a JDK 17 or newer; Android Studio's own is in its
`jbr` folder. Runs on Android 8.0 (API 26) and up.

## Layout

| Module | Contents |
|---|---|
| `:app` | Flights, the home screen, and flights' own card payment |
| `:design` | Niyami's colours, type, form rows, chrome, the trip search and ticket cards, and the morph between pages (`Morph.kt`), used by every screen module. Keep it in step with the colours in `MainActivity.kt` |
| `:pay` | Card payment through Bank of Maldives: the client, card form and one-time code. RTL uses all of it; flights use the card formatting |
| `:rtl` | RTL's screens, map and swipe-up sheet (`Sheet.kt`). `RtlServices` joins its layers |
| `:rtl:data` | RTL client, ferry booking, cache, PDFs, location |
| `:rtl:domain` | RTL's types, timetables and booking rules, in plain Kotlin |

```
app/src/main/assets/       Scripts run in the airline's pages
app/src/main/java/me/yazak/niyami/
  MainActivity.kt          App root, shared UI, and the change between flights and RTL
  Flights.kt               Home, search and fare tickets
  FlightTickets.kt         Booked flights, encrypted on the phone
  Booking.kt               Flow state and passenger submissions
  Engine.kt                WebView and airline HTTP client
  Passenger*.kt            Details, encrypted saved profiles and review
  Bank.kt                  BML checkout and 3-D Secure for flights
  CardPayment.kt           Card entry and bank challenges for flights
app/src/sharedTest/        Simulated bank replies used by both test suites
docs/                      The reverse-engineered booking and payment flow (the spec)
```

## Flow

`search → fare check (ALPI) → passenger details → review → hold seats (PURC) → bank → CONF`

Seats are held only after "Continue to payment" is confirmed on the review screen, and
nothing is charged until a card is entered and "Pay now" is tapped.

## What has been checked

| Step | State |
|---|---|
| Airports, search, results, fare check | Run against the live site |
| Card payment, 3-D Secure, bank hand-off | Run against a stand-in server only |
| Passenger pages, seat hold, real payment | **Never run for real**: they hold seats and charge a card |
| RTL routes, live buses, timetables, sailings and free seats | Run against RTL's live data |
| RTL orders and seat holds | Run with faked replies only |
| RTL card payment | A real ticket was bought once, with the bank's code asked for natively. After a failure, `adb logcat -s NiyamiPay` shows the steps it reached, without card details |
| RTL tickets | My tickets fetched and showed that real bus ticket. Ferry tickets have never been seen; if one is laid out differently, RTL's own document is shown instead |

Known gaps, the same as on iOS: return trips can be searched but not booked; infants are sent
as ordinary travellers, not with the `INFANT_` fields in `docs/02-booking.md`; the islands on
the home screen are placeholders; and Rides isn't built.

Before publishing: get RTL's agreement to use its data and sell its tickets, check CARTO's terms
for the map, and write a privacy policy, as location and passenger details are used.

The typeface is Plus Jakarta Sans, used under the SIL Open Font License 1.1.

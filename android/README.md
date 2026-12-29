# Niyami for Android

Getting around the Maldives, as a native Android app: Maldivian flights (maldivian.aero)
and RTL's buses and ferries (rtl.mv), from the Transport app.

The app opens on **Book a flight**. The bar at its top leads to the other services, each a page of its
own: **Bus**, **Ferry** and **Taxi**. The title, pills, route and button travel to their places on a
sheet over the live map, and back again with **Flights**.

Bus and Ferry each have their own trip search, tickets, favourites and routes, on that sheet. Swiped
down it shows only the bar, half way the trip search, and swiped up everything else. A route or stop
on the map is a smaller sheet: swipe it up for the whole page, or down to close it. **Taxi** is only a
place for one: no taxi service is connected, and its page says so.

Tickets are in a wallet (`Wallet.kt` in `:design`), one for each service. At most two stick
out of it, and pressing it opens the list of all of them.

Flights started as the port in commit `3e37769`.
It follows the iOS design up to commit `8b1aeab`, and shares it with RTL through `:design`.

## Flights

The airline has no public API: a booking crosses three sites and is gated by Cloudflare
Turnstile and an engine browser check. Niyami drives a **hidden WebView** through the real
flow and draws **Jetpack Compose** screens on top. The WebView is only shown when Turnstile
wants a tap. Paying never shows it.

That page takes more memory than the rest of the app, so `SaveBrowser` in `MainActivity.kt` unloads it
45 seconds after another page is opened, and in the background, but never during a search, booking or payment.

What keeps a search quick, mostly on slow phones:

- The airports of the last time are kept in `airports.json`, so the app can be used at once.
- The home page and its check are made ready while the person is still choosing, and renewed before the
  check's pass runs out. The page must count as visible for that: Android slows hidden ones too much.
- `PageWeight.kt` leaves out what is never seen: the home page's pictures, fonts and trackers, and the
  program of the results page. The check, the airline's own scripts and all payment pages are untouched.
- `Engine.greet` visits the booking site ahead, so that its own browser check is done before the first search.
- `Engine.readyNext` opens a second home page while results show, so that its check is done for the next search.
  The page of the results stays, as the booking goes on from it.
- `onlySearch.js` removes the unused "manage booking" and "check in" forms, each of which runs its own check.

`adb logcat -s NiyamiSearch` shows how long each part took, without what was searched.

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
| `:app` | Flights, and the start page |
| `:design` | Niyami's colours, type, form rows, chrome, the trip search, ticket cards and wallet, and the morph between pages (`Morph.kt`), used by every screen module. Keep it in step with the colours in `MainActivity.kt` |
| `:pay` | Card payment through Bank of Maldives: the client, card form and one-time code. Both flights and RTL use it |
| `:rtl` | The bus, ferry and taxi pages, map and swipe-up sheet (`Sheet.kt`). `RtlServices` joins its layers |
| `:rtl:data` | RTL client, ferry booking, cache, PDFs, location |
| `:rtl:domain` | RTL's types, timetables and booking rules, in plain Kotlin |

```
app/src/main/assets/       Scripts run in the airline's pages
app/src/main/java/me/yazak/niyami/
  MainActivity.kt          App root, shared UI, and the change between flights and the other pages
  Flights.kt               Search and fare tickets
  FlightTickets.kt         Booked flights, encrypted on the phone
  Booking.kt               Flow state and passenger submissions
  Engine.kt                WebView and airline HTTP client
  Passenger*.kt            Details, encrypted saved profiles and review
  Bank.kt                  Flights' use of `:pay`
  CardPayment.kt           Card entry for flights
app/src/sharedTest/        Simulated bank replies used by both test suites
docs/                      The reverse-engineered booking and payment flow (the spec)
```

## Flow

`search → fare check (ALPI) → passenger details → review → hold seats (PURC) → bank → CONF`

Seats are held only after "Continue to payment" is confirmed on the review screen, and
nothing is charged until a card is entered and the button with the amount ("Pay MVR …") is tapped.

## What has been checked

| Step | State |
|---|---|
| Airports, search, results, fare check | Run against the live site |
| Flight hand-off, card payment and 3-D Secure | Run against stand-ins only. `adb logcat -s NiyamiPay` shows the steps a real one reached, without personal details |
| Passenger pages, seat hold, real payment | **Never run for real**: they hold seats and charge a card |
| RTL routes, live buses, timetables, sailings and free seats | Run against RTL's live data |
| RTL orders and seat holds | Run with faked replies only |
| RTL card payment | A real ticket was bought once, with the bank's code asked for natively. After a failure, `adb logcat -s NiyamiPay` shows the steps it reached, without card details |
| RTL tickets | The wallet fetched and showed that real bus ticket. Ferry tickets have never been seen; if one is laid out differently, RTL's own document is shown instead |

Known gaps, the same as on iOS: return trips can be searched but not booked; infants are sent
as ordinary travellers, not with the `INFANT_` fields in `docs/02-booking.md`; and taxis can't be booked.

Before publishing: get RTL's agreement to use its data and sell its tickets, check CARTO's terms
for the map, and write a privacy policy, as location and passenger details are used.

The typeface is Plus Jakarta Sans, used under the SIL Open Font License 1.1.

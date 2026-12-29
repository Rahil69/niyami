# iOS — RTL buses & ferries

How the iOS app is laid out after it became a multi-service client, and how RTL
(rtl.mv — the Maldives' public bus and ferry operator) is being ported from the
Android app to iOS.

## App shape

The app opens straight onto **Maldivian flight search** — that is page one.
A persistent bar at the top of every page switches services:

```
Flights        Bus          Ferry        Taxi
(Maldivian)    (RTL)        (RTL)        (placeholder)
```

There is no separate hub screen. The old `ServicesHomeView` was removed; the
flight search is the home.

- **Flights** — Maldivian's search → book → pay flow (unchanged).
- **Bus / Ferry** — RTL, ported from Android (in progress; see Stages).
- **Taxi** — a plain placeholder. No taxi operator (Avas, …) is connected yet,
  and the page says so.

### Why the flight page stays mounted

`RootView` keeps `MaldivianFlightsView` mounted underneath at all times and
*covers* it with the selected service's page. That way Maldivian's engine
browser-check (Cloudflare Turnstile + Imperva) isn't re-run every time you tab
away and back. The top bar is shown on every page, including while flights is
still connecting, so you can reach Bus/Ferry without waiting.

## iOS layout

```
ios/Niyami/Features/
  Root/
    RootView.swift        App root, the ServiceTab enum, the shared ServiceTabBar
  Flights/
    MaldivianFlightsView  Maldivian engine (hidden WKWebView) + the search flow
  Search/ Results/ …      The Maldivian booking flow (unchanged)
  Transit/                RTL buses & ferries
    RtlModels.swift       Swift port of android rtl/domain models
    RtlBrowseView.swift   Bus / Ferry home: live MapKit map + a sheet of routes
    TaxiView.swift        Placeholder
```

The RTL models deliberately avoid UIKit/engine imports so they stay testable,
and `Line` is named `TransitLine` on iOS to avoid clashing with the existing
`Line` shape in `ResultsView`.

## Source of truth: `android/rtl`

The Android module is the reference for the port. Its layers:

- `rtl/domain` — models and the interfaces the screens depend on
  (`Transport`, `FerryBooking`, `Choices`, `Locations`). These define the whole
  feature's contract; the iOS port mirrors them.
- `rtl/data` — `RtlClient` (routes, stops, live positions, bus tickets),
  `FerryBooker` (atoll-ferry journeys, seat holds, payment), `PhoneWallet`,
  `PhoneChoices`.
- `rtl/*` (UI) — `BrowseScreen`, `RouteScreen`, `StopScreen`, `Timetables`,
  `SailingScreen`, seat selection, `MyTickets`, `PaymentScreen`, `TransitMap`.

### RTL endpoints (from `RtlClient` / `FerryBooker`)

RTL has **no public API**; the app talks to its booking backend directly.

| Purpose | Endpoint |
| --- | --- |
| Routes, stops, bus tickets, orders | `https://bo.rtl.mv:4455/maldives/api/booking` |
| Live speedboat/ferry ETA by schedule | `https://bo.rtl.mv:4455/maldives/api/gps-engine-sb/eta/speedboat/byschedule` |
| Payment service | `https://bo.rtl.mv:443/paymentservice/api/payment` |

Ticket PDFs are fetched from an obfuscated address built client-side; the key
and IV are RTL's own public constants (they ship to every visitor and protect
nothing — see `android/rtl/data/.../TicketAddress.kt`).

Buying a ticket (`Transport.buy` / `FerryBooking.hold`) places a **real** order
with RTL and holds **real** seats, so it is never retried. Nothing is charged
until the passenger pays on the returned payment page, which runs through the
shared Bank of Maldives card client (`BmlCardPayClient`, already on iOS).

## Stages

- [x] **1 — Restructure + foundation.** Remove the hub; flight search is root;
      top bar switches Flights/Bus/Ferry/Taxi. RTL domain models ported. Bus/
      Ferry pages show a live MapKit map of Greater Malé with a routes sheet
      (empty state for now). Taxi placeholder. This doc.
- [ ] **2 — Data layer.** Port `Transport` (`RtlClient`) to a Swift
      `URLSession` client: `lines`, `line`, `live`, `stop`, `tickets`.
- [ ] **3 — Bus screens.** Route list/search, route detail (path + live buses),
      stop board (departures), bus ticket purchase → BML payment.
- [ ] **4 — Ferry.** `ferrySchedules`/`liveFerries`/`track`, plus
      `FerryBooking`: journeys, seat selection, hold, passenger check, pay.
- [ ] **5 — Wallet.** Saved RTL tickets with QR codes, alongside flight tickets.

## Testing note

Bus/Ferry data calls hit RTL's live backend, which isn't reachable from the test
harness here; the Android suite fakes airline/bank/RTL replies. iOS stages 2–5
should do the same (inject a fake `Transport`/`FerryBooking`) so tests never
place a real order.

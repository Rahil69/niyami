# iOS — RTL buses & ferries

How the iOS app is laid out after it became a multi-service client, and how RTL
(rtl.mv — the Maldives' public bus and ferry operator) is being ported from the
Android app to iOS.

## App shape

The app opens straight onto **Maldivian flight search** — that is page one.
Every page wears the FLYORA-style **niyami header** (menu · logo + wordmark ·
bell/⋯) instead of a title bar. A persistent bar below it switches **three**
services:

```
Flights            RTL                      Taxi
(Maldivian)        (Bus / Ferry switch)     (placeholder)
```

There is no separate hub screen. The old `ServicesHomeView` was removed; the
flight search is the home.

- **Flights** — Maldivian's search → book → pay flow.
- **RTL** — opens a hub (`RtlHubView`) with a **Bus / Ferry** segmented switch.
  Each is a flight-page-style landing: header, the service bar, the switch, then
  **routes near you** on the canvas, with the live map revealed on scroll.
- **Taxi** — a plain placeholder. No taxi operator (Avas, …) is connected yet.

## Map & location

The map is **MapLibre GL Native** rendering **OpenFreeMap**'s `positron`
OpenMapTiles/OSM **vector** style — keyless, smooth, custom-styleable
(`TransitMapView`). `LocationProvider` supplies the device location (permission
string in the build settings). The bus landing centres and deep-zooms on the
user, filters routes to those **near you** (`RtlStore.routesNear`), shows live
buses as pins and highlights the **nearest bus** with a summary card. Ferry does
the same route filtering and shows the terminals; live ferry positions (atoll
GPS only) are a later add.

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
      top bar switches Flights/Bus/Ferry/Taxi. RTL domain models ported. Taxi
      placeholder. This doc.
- [x] **2 — Bus data layer.** `RtlClient` (a Swift `URLSession` actor) +
      `RtlReply` parse RTL's bus backend: `busLines` (`/v2/bus/routedetails`),
      `line` road shape (`/v2/bus/roadshape`), `liveLine` positions
      (`/v3/bus/livedata`, fallback `/v1/bus/livecoordinates`) and ETAs
      (`/v1/bus/eta`), and `stop` boards derived from the routes. `RtlStore`
      holds them for the UI. `RtlTransport` is a protocol so a fake can be
      injected in tests.
- [x] **3 — Bus screens (live).** `RtlBrowseView` lists every route (colour,
      name, area, stop count) with search, over the map. `RtlRouteView` draws
      the road-shape path, every stop and **live bus positions** (auto-refresh
      every 5 s) with a timetable list. `RtlStopView` is the stop board: each
      calling route with its departures.
- [x] **3b — Bus tickets (native payment).** `tickets`/`buy`
      (`/v1/bus/productdetails`, `/v2/bus/bookticket`, `/v2/bus/payment`).
      `RtlTicketView` + `RtlCheckoutModel`: pick a ticket, place a **real** order
      behind an explicit confirmation, then pay by card **natively through the
      same `BmlCardPayClient`** the Maldivian flight uses (no webview; 3-D Secure
      OTP in a sheet). RTL emails the ticket + QR to the buyer.
- [x] **4a — Ferry browse.** Harbour ferries (`/v1/vessel/routedetails`) under
      the RTL hub's Ferry switch: routes near you + the terminals on the map.
- [ ] **4b — Ferry booking.** Atoll `ferrySchedules`/`liveFerries`/`track`, plus
      `FerryBooking`: journeys, seat selection, hold, passenger check, pay.
- [ ] **5 — Wallet.** Saved RTL tickets with QR codes, alongside flight tickets.

## Testing note

Bus/Ferry data calls hit RTL's live backend, which isn't reachable from the test
harness here; the Android suite fakes airline/bank/RTL replies. iOS stages 2–5
should do the same (inject a fake `Transport`/`FerryBooking`) so tests never
place a real order.

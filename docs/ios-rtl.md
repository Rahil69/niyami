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
- **RTL** — `RtlHubView`, the flight search page for buses: the same `RouteCard`
  with three-letter codes, tiles, Search, active tickets. The page is a card (`MapCard`)
  over a full-screen map: pull it down from the top and the map is behind it, while
  the service bar stays put and the bottom bar hides. A search that finds a route pulls it down for you,
  keeping the zoom, with the route, its live buses and a **Ticket** button.
  From starts as your closest stop, To as a random one on the same routes, and the
  date as today. Where ferries
  run near you a **Bus / Ferry** switch appears and Ferry is the same page
  (`RtlLanding`) over the ferry routes; elsewhere there is no mention of ferries.
- **Taxi** — a plain placeholder. No taxi operator (Avas, …) is connected yet.

## Map & location

The map is **MapLibre GL Native** rendering **OpenFreeMap**'s `positron`
OpenMapTiles/OSM **vector** style — keyless, smooth, custom-styleable
(`TransitMapView`). `LocationProvider` supplies the device location (permission
string in the build settings).

From / To are **islands** wherever the routes near you link more than one: Gan,
Feydhoo, M-Feydhoo, Maradhoo and Hithadhoo in Addu; Malé, Hulhulé and
Hulhumalé in Greater Malé, with Hulhumalé's two phases apart because different
routes serve them at different fares. Where buses never leave the island (Fuvahmulah,
Villimalé, …) they are stops. `TravelPlaces` grows the list from the route nearest
you, or from Greater Malé without a location. RTL prices some trips by island but
doesn't say which island a stop is on, so `Island` holds the boundaries; its names
must keep matching RTL's `islandList` labels, which is how a search finds its fare.
Single stops get codes from `StopCodes`. All codes are display-only: never send
them to RTL. Ferries count as running near you within 15 km of a terminal.

Routes load at launch, with last time's (`LineCache`, no departures) standing in
until they arrive, and RTL stays mounted once opened, so the page is never empty.
Location is only asked for when RTL is opened. The map isn't drawn while the card
covers it (`BehindCard`); otherwise it shows through as the page fades.

A search lists its routes as a row of `FoundRouteCard`s above the pull-down card;
swiping to one shows it on the map. They're ordered by the next departure from the
stop you'd get on at (RTL's live arrival if it gives one, else the timetable), then
by how close that stop is. Changing the trip with the map open searches again.

### Live buses

RTL reports each bus about every ten seconds. `RoadGlide` spreads each move over
the time the last one took, along the route's road shape, so buses roll smoothly
one report behind. `LiveBusLayer` moves the markers each frame and sleeps when
nothing is moving. Pressing a bus keeps the camera on it until the map is dragged.
The bus is a SceneKit model built in code (`BusModel`), drawn
once per direction and colour and then reused as a picture. Harbour ferries
report no positions.

### Why the airline's page is behind everything

`RootView` keeps Maldivian's page (a `WKWebView`) underneath the tab bar and all
its tabs. That way the browser check (Cloudflare Turnstile + Imperva) isn't re-run
every time you tab away and back, and a booking can be looked up from Activity: the
system's `TabView` takes the tabs you aren't on off the screen, and a web view that
was in one of them would stop with it. When the page needs a tap, the tabs are
hidden and `DriverPage` is laid over it.

## iOS layout

```
ios/Niyami/Features/
  Root/
    RootView.swift        App root, the tabs, the ServiceTab enum, the shared ServiceTabBar
    DriverPage.swift      What's shown over the airline's page when it needs a tap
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
      `RtlTicketView` + `RtlCheckoutModel`: the search hands over a
      `TicketRequest` with the tickets already loaded, so the page is payment
      straight away. **Pay** places the **real** order and pays it **natively
      through `BmlCardPayClient`** (3-D Secure OTP in a sheet). A retry pays the
      same order, and a bank figure that differs from the button is never charged
      without a second press. RTL emails the ticket + QR to the buyer.
- [x] **4a — Ferry browse.** Harbour ferries (`/v1/vessel/routedetails`) under
      the RTL hub's Ferry switch, on the same landing as buses.
- [x] **4a+ — Harbour ferry tickets.** The bus checkout at RTL's vessel addresses
      (`/v1/vessel/productdetails`, `bookticket`, `payment`), as on Android. Not
      yet run with a real order.
- [ ] **4b — Ferry booking.** Atoll `ferrySchedules`/`liveFerries`/`track`, plus
      `FerryBooking`: journeys, seat selection, hold, passenger check, pay.
- [x] **5 — Tickets.** Saved RTL tickets with QR codes, alongside flight tickets, on the
  home pages (`ActiveTickets`) and in Activity.

## Testing note

Bus/Ferry data calls hit RTL's live backend, which isn't reachable from the test
harness here; the Android suite fakes airline/bank/RTL replies. iOS stages 2–5
should do the same (inject a fake `Transport`/`FerryBooking`) so tests never
place a real order.

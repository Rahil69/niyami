//
//  RtlBrowseView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import CoreLocation

enum RtlMode: String, CaseIterable {
    case bus, ferry
    var searchTitle: String { self == .bus ? "Search Buses" : "Search Ferries" }
}

/// Where the RTL stack can push.
enum TransitDestination: Hashable {
    case line(String)
    case stop(String)
    case ticket(TicketRequest)
}

/// Greater Malé — what the map shows when there's no location yet.
let maleCenter = CLLocationCoordinate2D(latitude: 4.2105, longitude: 73.5215)
/// Malé itself — where trips start from when there's no location.
let maleCity = CLLocationCoordinate2D(latitude: 4.1755, longitude: 73.5093)

/// RTL hub. The Maldivian search page for buses — and for ferries, with a
/// Bus / Ferry switch, wherever ferries run near you. The page is a card over a
/// full-screen map: pull it down from the top to see the map.
struct RtlHubView: View {
    @Binding var service: ServiceTab
    @Binding var mapOpen: Bool
    /// On screen, rather than kept ready behind another service.
    let isActive: Bool
    @State private var picked: RtlMode = .bus
    @State private var store = RtlStore.shared
    @State private var location = LocationProvider.shared

    /// Without a location everything falls back to Greater Malé, which has them.
    private var hasFerries: Bool {
        if let here = location.coordinate { return store.hasFerries(near: here) }
        return !store.ferries.isEmpty
    }

    var body: some View {
        NavigationStack {
            RtlLanding(service: $service, picked: $picked, mapOpen: $mapOpen, hasFerries: hasFerries)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: TransitDestination.self) { dest in
                    switch dest {
                    case .line(let id): RtlRouteView(lineId: id)
                    case .stop(let id): RtlStopView(stopId: id)
                    case .ticket(let order): RtlTicketView(order: order)
                    }
                }
        }
        .task(id: isActive) {
            guard isActive else { return }
            location.start()
            await store.refresh()
        }
    }
}

/// Bus ↔ Ferry switch for the RTL hub.
struct RtlModePicker: View {
    @Binding var mode: RtlMode

    var body: some View {
        HStack(spacing: 6) {
            segment("Bus", "bus.fill", .bus)
            segment("Ferry", "ferry.fill", .ferry)
        }
        .padding(5)
        .background(Capsule().fill(Theme.surfaceHi))
    }

    private func segment(_ title: String, _ icon: String, _ value: RtlMode) -> some View {
        let active = mode == value
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { mode = value }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.app(14, .semibold))
                Text(title).font(.app(15, .semibold))
            }
            .foregroundStyle(active ? .white : Theme.inkDim)
            .frame(maxWidth: .infinity).padding(.vertical, 11)
            .background(Capsule().fill(active ? Theme.accent : .clear))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Landing — bus or ferry, mirrors the Maldivian flight home

enum RtlTrip { case single, round }

private struct RtlLanding: View {
    @Binding var service: ServiceTab
    @Binding var picked: RtlMode
    @Binding var mapOpen: Bool
    let hasFerries: Bool

    @State private var store = RtlStore.shared
    @State private var location = LocationProvider.shared
    @State private var wallet = TicketStore.shared

    /// Everywhere From / To can be, given where you are.
    @State private var places: [TravelPlace] = []
    @State private var from: TravelPlace?
    @State private var to: TravelPlace?
    @State private var trip: RtlTrip = .single
    @State private var count = 1
    /// Nil until a day is picked, which means today — whatever day that is by then.
    @State private var date: Date?
    /// The routes found, and the one being shown.
    @State private var found: [TransitLine] = []
    @State private var searched: TransitLine?
    @State private var following: String?
    @State private var searchedDetail: LineDetail?
    @State private var searching = false
    /// What each route found last said about its buses.
    @State private var live: [String: LiveLine] = [:]
    /// Where the map was last sent; nil follows the traveller.
    @State private var focus: CLLocationCoordinate2D?
    @State private var focusCount = 0
    @State private var noRoute = false
    /// The traveller chose the stops, so the suggested ones stay out of the way.
    @State private var stopsPicked = false
    /// What the current suggestion was made for, so coming back doesn't redo it.
    @State private var suggestedFor: [String] = []
    @State private var progress = MapCardProgress()
    @State private var selectedTicket: Ticket?
    @State private var sheet: Sheet?

    enum Sheet: Int, Identifiable { case from, to, passengers, date; var id: Int { rawValue } }

    private var mode: RtlMode { hasFerries ? picked : .bus }
    private var userCoord: CLLocationCoordinate2D? { location.coordinate }
    private var here: LngLat { (userCoord ?? maleCity).lngLat }
    private var buses: [Vehicle] { searched.flatMap { live[$0.id]?.vehicles } ?? [] }
    private var canSearch: Bool { from != nil && to != nil }

    /// The bottom bar floats over the last stretch of the card.
    private static let bottomBar: CGFloat = 138
    /// Pulled down, the card still shows From / To, and the switch if there is one.
    private var peek: CGFloat { (hasFerries ? 220 : 168) + (showsNames ? 26 : 0) }
    /// Islands are named under their code; single stops are just the code.
    private var showsNames: Bool { places.contains { $0.island != nil } }

    var body: some View {
        ZStack(alignment: .top) {
            BehindCard(progress: progress) {
                ZStack {
                    mapView.ignoresSafeArea()
                    foundRoutes
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, peek + 14)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            VStack(spacing: 0) {
                ServiceTabBar(selection: $service, overMap: true)
                    .padding(.horizontal, Theme.Metric.gutter)
                    .padding(.top, 8).padding(.bottom, 4)
                    .background(HeaderCover(progress: progress))
                MapCard(isOpen: $mapOpen, peek: peek, progress: progress) { page }
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .sheet(item: $sheet) { sheetContent($0) }
        .sheet(item: $selectedTicket) { TicketSheet(ticket: $0) }
        // Before the first frame, so the page never shows up empty.
        .onChange(of: suggestionKey, initial: true) { updatePlaces() }
        .task(id: suggestionKey) { await waitForLocation() }
        .task(id: searched?.id) { await loadSearched() }
        .task(id: mapOpen ? searched?.id : nil) { await followBuses() }
        .onChange(of: [from?.id, to?.id]) { tripChanged() }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 0) {
                grabber
                if hasFerries { RtlModePicker(mode: $picked) }
            }
            routeCard
            optionTiles.padding(.top, -8)
            searchButton
            if noRoute {
                Text("No direct route between these places")
                    .font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                    .frame(maxWidth: .infinity)
            }
            WalletStack(tickets: wallet.tickets.sorted { $0.date < $1.date }) { selectedTicket = $0 }
                .padding(.top, 12)
        }
        .padding(.horizontal, Theme.Metric.gutter)
        .padding(.bottom, Self.bottomBar)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var grabber: some View {
        Button { mapOpen.toggle() } label: {
            Capsule().fill(Theme.inkFaint.opacity(0.7)).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity).frame(height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mapOpen ? "Hide map" : "Show map")
    }

    // MARK: Route card (From -> To)

    private var routeCard: some View {
        RouteCard(
            from: .init(label: "From", code: from?.code ?? "", name: from?.name ?? "", showsName: showsNames),
            to: .init(label: "To", code: to?.code ?? "", name: to?.name ?? "", showsName: showsNames),
            onFrom: { sheet = .from },
            onTo: { sheet = .to },
            onSwap: { let f = from; from = to; to = f; stopsPicked = true }
        )
    }

    // MARK: Suggested stops

    /// What the places depend on; looked at again when any of it changes. Location
    /// counts in steps of about 100 m.
    private var suggestionKey: [String] {
        let here = userCoord.map { String(format: "%.3f,%.3f", $0.latitude, $0.longitude) } ?? ""
        return [mode.rawValue, "\(store.lines(mode).count)", here, location.denied ? "denied" : ""]
    }

    private func updatePlaces() {
        places = store.places(mode, near: userCoord)
        // Another service or another area: what was picked no longer applies.
        let isStale = { (p: TravelPlace?) in p.map { !places.contains($0) } ?? false }
        if isStale(from) || isStale(to) {
            from = nil; to = nil; stopsPicked = false
            clearSearch()
        }
        // A location is moments away; Malé would only be swapped out again.
        if userCoord == nil, location.isAllowed { return }
        suggestStops()
    }

    /// Settles for Malé if the location doesn't come.
    private func waitForLocation() async {
        guard userCoord == nil, location.isAllowed else { return }
        try? await Task.sleep(for: .seconds(3))
        if !Task.isCancelled { suggestStops() }
    }

    /// Start from the place you're in, to a random one you can reach from it.
    private func suggestStops() {
        let key = [mode.rawValue, userCoord == nil ? "" : "located"] + places.map(\.id)
        guard !stopsPicked, !places.isEmpty, suggestedFor != key, searched == nil,
              let trip = store.suggestedTrip(mode, among: places, near: userCoord) else { return }
        from = trip.from
        to = trip.to
        suggestedFor = key
    }

    // MARK: Option tiles — trip type / passengers / date

    private var optionTiles: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) { trip = trip == .round ? .single : .round }
            } label: { tripTile }.buttonStyle(.plain)
            Button { sheet = .passengers } label: {
                tile("person.2", "\(count) \(count == 1 ? "Person" : "People")")
            }.buttonStyle(.plain)
            Button { sheet = .date } label: {
                tile("calendar", dateText)
            }.buttonStyle(.plain)
        }
    }

    private var dateText: String {
        guard let date, !Calendar.current.isDateInToday(date) else { return "Today" }
        return Self.dateFmt.string(from: date)
    }

    private var tripTile: some View {
        let isReturn = trip == .round
        return VStack(spacing: 10) {
            Image(systemName: "arrow.left.arrow.right").font(.app(19, .light)).foregroundStyle(Theme.inkDim)
                .rotationEffect(.degrees(isReturn ? 180 : 0))
                .frame(width: 44, height: 44).background(Circle().fill(Theme.surfaceHi))
            ZStack {
                Text(isReturn ? "Return" : "One way")
                    .font(.app(14, .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                    .id(isReturn)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                            removal: .move(edge: .bottom).combined(with: .opacity)))
            }
            .frame(height: 18).clipped()
        }
        .frame(maxWidth: .infinity).padding(.vertical, 20)
        .background(ConcaveCard(cornerRadius: 16).fill(Theme.surface))
    }

    private func tile(_ icon: String, _ value: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.app(19, .light)).foregroundStyle(Theme.inkDim)
                .frame(width: 44, height: 44).background(Circle().fill(Theme.surfaceHi))
            Text(value).font(.app(14, .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 20)
        .background(ConcaveCard(cornerRadius: 16).fill(Theme.surface))
    }

    private var searchButton: some View {
        Button { Task { await search() } } label: {
            if searching { ProgressView().tint(.white) } else { Text(mode.searchTitle) }
        }
        .buttonStyle(BeaconButtonStyle(enabled: canSearch))
        .disabled(!canSearch || searching)
    }

    /// Finds the routes between the two places and uncovers the map where you'd get
    /// on. The one that comes soonest is first, then the one stopping closest.
    private func search() async {
        guard let from, let to else { return }
        let routes = store.routes(mode, from: from, to: to)
        noRoute = routes.isEmpty
        guard !routes.isEmpty else { clearSearch(); return }
        searching = true
        let live = mode == .bus ? await store.liveLines(routes.map(\.id)) : [:]
        searching = false
        guard from == self.from, to == self.to else { return }

        self.live = live
        let isToday = date.map { Calendar.current.isDateInToday($0) } ?? true
        let ranked = routes.map { line in
            (line: line,
             wait: isToday ? wait(for: line) ?? .max : 0,
             walk: boarding(line)?.point.meters(to: here) ?? .infinity)
        }.sorted { ($0.wait, $0.walk) < ($1.wait, $1.walk) }
        found = ranked.map(\.line)
        show(found[0])
        mapOpen = true
        // Have the tickets ready, so the ticket page opens straight onto payment.
        for route in found { Task { try? await store.tickets(route.id) } }
    }

    /// With the map open a new trip is looked up right away; otherwise the old one
    /// is just put away.
    private func tripChanged() {
        let wasShowing = searched != nil || noRoute
        noRoute = false
        if mapOpen, wasShowing, canSearch { Task { await search() } } else { clearSearch() }
    }

    private func show(_ line: TransitLine) {
        following = nil
        searched = line
        if let stop = boarding(line) { go(to: stop.point.coordinate) }
    }

    private func boarding(_ line: TransitLine) -> Stop? {
        from?.boarding(line, near: here, toward: to)
    }

    private func clearSearch() {
        found = []; searched = nil; focus = nil; following = nil; live = [:]
    }

    private func go(to place: CLLocationCoordinate2D) {
        focus = place
        focusCount += 1
    }

    // MARK: Map — the traveller, or the searched route

    /// The routes found, side by side just above the card. Swiping to one shows it
    /// on the map.
    @ViewBuilder private var foundRoutes: some View {
        if noRoute {
            Text("No direct route between these places")
                .font(.app(14, .semibold)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 20).frame(height: 48)
                .background(Capsule().fill(Theme.surface))
                .shadow(color: .black.opacity(0.10), radius: 14, y: 5)
                .accessibilityHidden(!mapOpen)
        } else if !found.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(found) { line in
                        foundCard(line)
                            // Leaves the edge of the next one in sight.
                            .containerRelativeFrame(.horizontal) { width, _ in found.count > 1 ? width - 22 : width }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Theme.Metric.gutter, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: Binding(get: { searched?.id }, set: { id in
                if let line = found.first(where: { $0.id == id }), line.id != searched?.id { show(line) }
            }))
            .scrollClipDisabled()
            .frame(height: FoundRouteCard.height)
            .accessibilityHidden(!mapOpen)
        }
    }

    private func foundCard(_ line: TransitLine) -> some View {
        let isShown = line.id == searched?.id
        return FoundRouteCard(
            line: line, timing: timing(of: line), stop: boarding(line)?.name ?? line.name,
            isFollowing: isShown && following != nil, canFollow: isShown && nearestBus != nil,
            ticket: TicketRequest(lineId: line.id, from: from?.name ?? "", to: to?.name ?? "",
                                  count: count, isReturn: trip == .round)
        ) {
            if isShown { following = following == nil ? nearestBus?.id : nil } else { show(line) }
        }
    }

    private var nearestBus: Vehicle? {
        guard let here = searched.flatMap(boarding)?.point else { return buses.first }
        return buses.min { $0.point.meters(to: here) < $1.point.meters(to: here) }
    }

    /// Minutes until RTL expects a bus at the stop you'd get on at.
    private func liveMinutes(_ line: TransitLine) -> Int? {
        guard let stop = boarding(line) else { return nil }
        return live[line.id]?.arrivals.filter { $0.stopId == stop.id }.map(\.minutes).min()
    }

    /// The next one there by the timetable, as "19:45".
    private func nextDeparture(_ line: TransitLine) -> String? {
        let id = boarding(line)?.id, now = Self.clock.string(from: .now)
        return line.stops.filter { $0.id == id }.flatMap(\.departures).filter { $0 >= now }.min()
    }

    /// Minutes until the next one: live if RTL says, by the timetable if not.
    private func wait(for line: TransitLine) -> Int? {
        if let minutes = liveMinutes(line) { return minutes }
        func minutes(_ time: String) -> Int? {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            return parts.count >= 2 ? parts[0] * 60 + parts[1] : nil
        }
        guard let next = nextDeparture(line).flatMap(minutes),
              let now = minutes(Self.clock.string(from: .now)) else { return nil }
        return next - now
    }

    private func timing(of line: TransitLine) -> String {
        if let minutes = liveMinutes(line) { return minutes == 0 ? "Arriving now" : "In \(minutes) min" }
        if let next = nextDeparture(line) { return "Next at \(next)" }
        // RTL has no times for some ferries, which doesn't mean none are running.
        guard line.service == .bus else { return line.name }
        return live[line.id]?.vehicles.isEmpty == false ? "On the road" : "None right now"
    }

    private var mapView: some View {
        let line = searchedDetail?.line
        let color = UIColor(rtlHex: line?.color ?? "")
        return TransitMapView(
            center: focus ?? userCoord ?? maleCenter,
            zoom: focus == nil && userCoord == nil ? 12.5 : 15.5,
            vehicles: line == nil ? [] : buses.map { VehiclePin(id: $0.id, coordinate: $0.point.coordinate, color: color) },
            stops: line?.stops.map { StopPin(id: $0.id, coordinate: $0.point.coordinate, color: color) } ?? [],
            pathSegments: searchedDetail?.path.segments.map { $0.map(\.coordinate) } ?? [],
            pathColor: color,
            insets: UIEdgeInsets(top: 60, left: 0,
                                 bottom: peek + (noRoute ? 70 : found.isEmpty ? 0 : FoundRouteCard.height + 22), right: 0),
            focus: focusCount,
            following: following,
            onFollow: { following = $0 }
        )
    }

    /// Asks where the buses are while the map is showing a bus route.
    private func followBuses() async {
        // Closed, what was heard goes stale.
        guard mapOpen else { live = [:]; return }
        guard let line = searched, line.service == .bus else { return }
        var heard: [String: (bus: Vehicle, at: Date)] = [:]
        while !Task.isCancelled {
            if let reply = try? await store.liveLine(line.id), !Task.isCancelled {
                for bus in reply.vehicles { heard[bus.id] = (bus, .now) }
                // One missed reply shouldn't make a bus blink out.
                heard = heard.filter { $0.value.at.timeIntervalSinceNow > -20 }
                live[line.id] = LiveLine(vehicles: heard.values.map(\.bus).sorted { $0.id < $1.id },
                                         arrivals: reply.arrivals)
                if let id = following, heard[id] == nil { following = nil }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func loadSearched() async {
        guard searchedDetail?.line.id != searched?.id else { return }
        searchedDetail = nil
        guard let s = searched else { return }
        searchedDetail = try? await store.line(s.id)
    }

    // MARK: Sheets

    @ViewBuilder private func sheetContent(_ which: Sheet) -> some View {
        switch which {
        case .from: StopPickSheet(title: "From", mode: mode, places: places, selected: from?.id) { from = $0; stopsPicked = true; sheet = nil }
        case .to: StopPickSheet(title: "To", mode: mode, places: places, selected: to?.id) { to = $0; stopsPicked = true; sheet = nil }
        case .passengers: PassengerCountSheet(count: $count) { sheet = nil }
        case .date: DateSheet(date: Binding(get: { date ?? .now }, set: { date = $0 }), title: "Date") { sheet = nil }
        }
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d-M-yy"; return f
    }()

    /// RTL's timetable is in Maldives time, wherever the phone thinks it is.
    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Indian/Maldives")
        f.dateFormat = "HH:mm"
        return f
    }()
}

/// What the card covers. Not drawn at all while it's covered, so it can't show
/// through when the page fades in or out.
private struct BehindCard<Content: View>: View {
    let progress: MapCardProgress
    @ViewBuilder let content: Content

    var body: some View {
        content.opacity(progress.value > 0.001 ? 1 : 0)
    }
}

/// The canvas behind the service bar, fading out as the map is uncovered.
private struct HeaderCover: View {
    let progress: MapCardProgress

    var body: some View {
        Theme.canvas
            .opacity(1 - min(progress.value * 4, 1))
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }
}

/// Pick where From / To is. Same list as the airport picker.
private struct StopPickSheet: View {
    let title: String
    let mode: RtlMode
    let places: [TravelPlace]
    let selected: String?
    let onPick: (TravelPlace) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var store = RtlStore.shared
    @State private var query = ""

    private var filtered: [TravelPlace] {
        let q = query.trimmed.lowercased()
        guard !q.isEmpty else { return places }
        return places.filter { $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    @ViewBuilder private var content: some View {
        switch store.phase(mode) {
        case .idle, .loading:
            ProgressView().tint(Theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            Failure(message: message) { Task { await store.load(mode) } }
        case .loaded:
            List(filtered) { choice in
                Button { onPick(choice) } label: {
                    HStack(spacing: 14) {
                        Text(choice.code).font(.app(15, .bold)).foregroundStyle(Theme.ink)
                            .frame(width: 44, alignment: .leading)
                        Text(choice.name).foregroundStyle(Theme.ink)
                        Spacer()
                        if choice.id == selected {
                            Image(systemName: "checkmark").font(.app(15, .semibold)).foregroundStyle(Theme.accent)
                        }
                    }
                }
                .accessibilityAddTraits(choice.id == selected ? .isSelected : [])
            }
            .searchable(text: $query, prompt: "Search")
        }
    }
}

/// A small stepper sheet for the number of passengers.
private struct PassengerCountSheet: View {
    @Binding var count: Int
    let done: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Stepper("\(count) passenger\(count == 1 ? "" : "s")", value: $count, in: 1...10)
            }
            .niyamiScreen()
            .navigationTitle("Passengers").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { done() } } }
        }
        .presentationDetents([.height(180)])
    }
}

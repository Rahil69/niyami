//
//  RtlBrowseView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import CoreLocation

enum RtlMode: String, CaseIterable { case bus, ferry }

/// Where the RTL stack can push.
enum TransitDestination: Hashable {
    case line(String)
    case stop(String)
    case ticket(String)
}

/// Greater Malé — the fallback centre when there's no location yet.
let maleCenter = CLLocationCoordinate2D(latitude: 4.2105, longitude: 73.5215)

/// RTL hub. Styled like the Maldivian search page — the niyami header, the
/// service bar, then a Bus / Ferry switch, then cards on the canvas with the
/// live map revealed on scroll.
struct RtlHubView: View {
    @Binding var service: ServiceTab
    @State private var mode: RtlMode = .bus

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                ServiceTabBar(selection: $service)
                    .padding(.horizontal, Theme.Metric.gutter)
                    .padding(.top, 8)
                RtlModePicker(mode: $mode)
                    .padding(.horizontal, Theme.Metric.gutter)
                if mode == .bus { BusLanding() } else { FerryLanding() }
            }
            .background(SeaBackground())
            .navigationDestination(for: TransitDestination.self) { dest in
                switch dest {
                case .line(let id): RtlRouteView(lineId: id)
                case .stop(let id): RtlStopView(stopId: id)
                case .ticket(let id): RtlTicketView(lineId: id)
                }
            }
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

// MARK: - Bus landing — mirrors the Maldivian flight home

enum RtlTrip { case single, round }

private struct BusLanding: View {
    @State private var store = RtlStore.shared
    @State private var location = LocationProvider.shared
    @State private var wallet = TicketStore.shared

    @State private var fromStop: Stop?
    @State private var toStop: Stop?
    @State private var trip: RtlTrip = .single
    @State private var count = 1
    @State private var date = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    @State private var datePicked = false
    @State private var searched: TransitLine?
    @State private var searchedDetail: LineDetail?
    @State private var noRoute = false
    @State private var selectedTicket: Ticket?
    @State private var sheet: Sheet?

    enum Sheet: Int, Identifiable { case from, to, passengers, date; var id: Int { rawValue } }

    private var userCoord: CLLocationCoordinate2D? { location.coordinate }
    private var stops: [Stop] { RtlReply.stops(of: store.busLines).sorted { $0.name < $1.name } }
    private var canSearch: Bool { fromStop != nil && toStop != nil }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                routeCard
                optionTiles
                searchButton
                WalletStack(tickets: wallet.tickets.sorted { $0.date < $1.date }) { selectedTicket = $0 }
                    .padding(.top, 4)
                mapSection
            }
            .padding(.horizontal, Theme.Metric.gutter)
            .padding(.top, 6)
            .padding(.bottom, 104)
        }
        .sheet(item: $sheet) { sheetContent($0) }
        .sheet(item: $selectedTicket) { TicketSheet(ticket: $0) }
        .task { location.start(); await store.loadIfNeeded() }
        .task(id: searched?.id) { await loadSearched() }
    }

    // MARK: Route card (From -> To)

    private var routeCard: some View {
        ZStack {
            RouteArc()
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                .foregroundStyle(Theme.inkFaint)
                .frame(width: 108, height: 22)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.24),
                                             .init(color: .black, location: 0.76), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))

            HStack(spacing: 0) {
                placeGroup("From", fromStop?.name, .leading) { sheet = .from }
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 96)
                placeGroup("To", toStop?.name, .trailing) { sheet = .to }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Button {
                let f = fromStop; fromStop = toStop; toStop = f
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.app(16, .semibold)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(Circle().fill(Theme.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 12)
    }

    private func placeGroup(_ label: String, _ name: String?, _ align: HorizontalAlignment, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(alignment: align, spacing: 8) {
                Text(label).font(.app(13, .medium)).foregroundStyle(Theme.inkDim)
                    .frame(maxWidth: .infinity, alignment: align == .leading ? .leading : .trailing)
                Text(name ?? "Select")
                    .font(.app(15, .semibold))
                    .foregroundStyle(name == nil ? Theme.inkFaint : Theme.ink)
                    .lineLimit(2).multilineTextAlignment(align == .leading ? .leading : .trailing)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: align == .leading ? .topLeading : .topTrailing)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
            }
        }
        .buttonStyle(.plain)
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
                tile("calendar", datePicked ? Self.dateFmt.string(from: date) : "Date")
            }.buttonStyle(.plain)
        }
    }

    private var tripTile: some View {
        let isReturn = trip == .round
        return VStack(spacing: 10) {
            Image(systemName: "arrow.left.arrow.right").font(.app(19, .light)).foregroundStyle(Theme.inkDim)
                .rotationEffect(.degrees(isReturn ? 180 : 0))
                .frame(width: 44, height: 44).background(Circle().fill(Theme.surfaceHi))
            ZStack {
                Text(isReturn ? "Return ticket" : "Single journey")
                    .font(.app(13, .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                    .id(isReturn)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                            removal: .move(edge: .bottom).combined(with: .opacity)))
            }
            .frame(height: 16).clipped()
        }
        .frame(maxWidth: .infinity).padding(.vertical, 18)
        .background(ConcaveCard(cornerRadius: 16).fill(Theme.surface))
    }

    private func tile(_ icon: String, _ value: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.app(19, .light)).foregroundStyle(Theme.inkDim)
                .frame(width: 44, height: 44).background(Circle().fill(Theme.surfaceHi))
            Text(value).font(.app(13, .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 18)
        .background(ConcaveCard(cornerRadius: 16).fill(Theme.surface))
    }

    private var searchButton: some View {
        Button {
            let f = fromStop?.id; let t = toStop?.id
            searched = store.busLines.first { line in
                guard let f, let t else { return false }
                let ids = Set(line.stops.map(\.id))
                return ids.contains(f) && ids.contains(t)
            }
            noRoute = canSearch && searched == nil
        } label: {
            Text("Search buses")
        }
        .buttonStyle(BeaconButtonStyle(enabled: canSearch))
        .disabled(!canSearch)
    }

    // MARK: Live map — zoomed to the user, or the searched route

    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Live map").font(.app(15, .semibold)).foregroundStyle(Theme.inkDim)
                Spacer()
                if let d = searchedDetail {
                    Button { searched = nil } label: {
                        Label("\(d.line.number)", systemImage: "xmark.circle.fill")
                            .font(.niyamiCaption).foregroundStyle(Theme.accent)
                    }
                } else if noRoute {
                    Text("No direct route").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                }
            }
            mapView
                .frame(height: 460)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line, lineWidth: 1))
        }
        .padding(.top, 4)
    }

    @ViewBuilder private var mapView: some View {
        if let d = searchedDetail {
            let ui = UIColor(rtlHex: d.line.color)
            TransitMapView(
                center: centerOf(d.line.stops.map(\.point)),
                zoom: fitZoom(d.line.stops.map(\.point)),
                stops: d.line.stops.map { StopPin(id: $0.id, coordinate: $0.point.coordinate, color: ui) },
                pathSegments: d.path.segments.map { $0.map(\.coordinate) },
                pathColor: ui
            )
        } else {
            TransitMapView(center: userCoord ?? maleCenter, zoom: userCoord == nil ? 12.5 : 15.5)
        }
    }

    private func loadSearched() async {
        guard let s = searched else { searchedDetail = nil; return }
        searchedDetail = try? await store.line(s.id)
    }

    // MARK: Sheets

    @ViewBuilder private func sheetContent(_ which: Sheet) -> some View {
        switch which {
        case .from: StopPickSheet(title: "From", stops: stops) { fromStop = $0; sheet = nil }
        case .to: StopPickSheet(title: "To", stops: stops) { toStop = $0; sheet = nil }
        case .passengers: PassengerCountSheet(count: $count) { sheet = nil }
        case .date: DateSheet(date: $date, title: "Date") { datePicked = true; sheet = nil }
        }
    }

    private func centerOf(_ points: [LngLat]) -> CLLocationCoordinate2D {
        guard let first = points.first else { return maleCenter }
        var a = first.lat, b = first.lat, c = first.lng, d = first.lng
        for p in points { a = min(a, p.lat); b = max(b, p.lat); c = min(c, p.lng); d = max(d, p.lng) }
        return CLLocationCoordinate2D(latitude: (a + b) / 2, longitude: (c + d) / 2)
    }

    private func fitZoom(_ points: [LngLat]) -> Double {
        guard let first = points.first else { return 12 }
        var a = first.lat, b = first.lat, c = first.lng, d = first.lng
        for p in points { a = min(a, p.lat); b = max(b, p.lat); c = min(c, p.lng); d = max(d, p.lng) }
        let span = max(b - a, d - c, 0.004)
        return min(max(log2(180.0 / span) - 1.3, 10.5), 15)
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d-M-yy"; return f
    }()
}

/// Pick a bus stop for From / To.
private struct StopPickSheet: View {
    let title: String
    let stops: [Stop]
    let onPick: (Stop) -> Void
    @State private var query = ""

    private var filtered: [Stop] {
        let q = query.trimmed.lowercased()
        return q.isEmpty ? stops : stops.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { stop in
                Button { onPick(stop) } label: {
                    Text(stop.name).foregroundStyle(Theme.ink)
                }
            }
            .searchable(text: $query, prompt: "Search stops")
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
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

// MARK: - Ferry landing

private struct FerryLanding: View {
    @State private var store = RtlStore.shared
    @State private var location = LocationProvider.shared
    @State private var query = ""

    private var userCoord: CLLocationCoordinate2D? { location.coordinate }

    private var routes: [TransitLine] {
        let q = query.trimmed.lowercased()
        if q.isEmpty { return store.ferryRoutesNear(userCoord) }
        return store.ferries.filter {
            $0.number.lowercased().contains(q) || $0.name.lowercased().contains(q)
        }
    }

    private var stopPins: [StopPin] {
        routes.flatMap { line in
            line.stops.map { StopPin(id: "\(line.id)-\($0.id)", coordinate: $0.point.coordinate,
                                     color: UIColor(rtlHex: line.color)) }
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ferries").font(.niyamiDisplay).foregroundStyle(Theme.ink)
                    Text(userCoord == nil ? "RTL harbour ferries." : "Harbour ferries near you.")
                        .font(.niyamiBody).foregroundStyle(Theme.inkDim)
                }
                searchField
                content
            }
            .padding(.horizontal, Theme.Metric.gutter).padding(.top, 4).padding(.bottom, 104)
        }
        .task { location.start(); await store.loadFerriesIfNeeded() }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkDim)
            TextField("Search ferry routes", text: $query)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
        }
        .font(.niyamiBody)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, lineWidth: 1))
    }

    @ViewBuilder private var content: some View {
        switch store.ferryPhase {
        case .loading, .idle:
            VStack(spacing: 10) {
                ProgressView().tint(Theme.accent)
                Text("Loading RTL ferries…").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 50)
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark").font(.app(24)).foregroundStyle(Theme.inkDim)
                Text(message).font(.niyamiBody).foregroundStyle(Theme.inkDim).multilineTextAlignment(.center)
                Button("Try again") { Task { await store.loadFerries() } }
                    .font(.app(15, .semibold)).foregroundStyle(Theme.accent)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 40)
        case .loaded:
            Text(query.isEmpty ? "Routes near you" : "Results")
                .font(.app(15, .semibold)).foregroundStyle(Theme.inkDim)
            if routes.isEmpty {
                Text("No ferry routes found.").font(.niyamiBody).foregroundStyle(Theme.inkDim)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(routes) { line in
                        NavigationLink(value: TransitDestination.line(line.id)) { RouteRow(line: line) }
                            .buttonStyle(.plain)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Live map").font(.app(15, .semibold)).foregroundStyle(Theme.inkDim)
                TransitMapView(center: userCoord ?? maleCenter, zoom: userCoord == nil ? 12 : 14, stops: stopPins)
                    .frame(height: 460)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line, lineWidth: 1))
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Route row

struct RouteRow: View {
    let line: TransitLine

    var body: some View {
        HStack(spacing: 14) {
            Text(line.number)
                .font(.app(15, .bold)).foregroundStyle(.white)
                .frame(minWidth: 46, minHeight: 34).padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(rtlHex: line.color)))
            VStack(alignment: .leading, spacing: 2) {
                Text(line.name).font(.app(15, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text("\(line.area) · \(line.stops.count) stops")
                    .font(.niyamiCaption).foregroundStyle(Theme.inkDim).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.app(13, .semibold)).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 10).padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line, lineWidth: 1))
    }
}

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

// MARK: - Bus landing

private struct BusLanding: View {
    @State private var store = RtlStore.shared
    @State private var location = LocationProvider.shared
    @State private var query = ""
    @State private var liveByLine: [String: [Vehicle]] = [:]

    private var userCoord: CLLocationCoordinate2D? { location.coordinate }

    /// Routes near the user (or all, filtered, when searching).
    private var routes: [TransitLine] {
        let q = query.trimmed.lowercased()
        if q.isEmpty { return store.routesNear(userCoord) }
        return store.busLines.filter {
            $0.number.lowercased().contains(q) || $0.name.lowercased().contains(q) || $0.area.lowercased().contains(q)
        }
    }

    /// Live buses on the routes shown, as map pins, nearest-to-user highlighted.
    private var pins: [VehiclePin] {
        let here = userCoord?.lngLat
        var all: [(line: TransitLine, v: Vehicle)] = []
        for line in routes { for v in liveByLine[line.id] ?? [] { all.append((line, v)) } }
        let nearestId = here.flatMap { h in
            all.min(by: { $0.v.point.meters(to: h) < $1.v.point.meters(to: h) })?.v.id
        }
        return all.map { item in
            VehiclePin(id: item.v.id, coordinate: item.v.point.coordinate,
                       color: UIColor(rtlHex: item.line.color),
                       isNearest: item.v.id == nearestId, systemImage: "bus.fill")
        }
    }

    /// The nearest bus and how far, for the summary chip.
    private var nearest: (line: TransitLine, meters: Double)? {
        guard let here = userCoord?.lngLat else { return nil }
        var best: (TransitLine, Double)?
        for line in routes {
            for v in liveByLine[line.id] ?? [] {
                let d = v.point.meters(to: here)
                if best == nil || d < best!.1 { best = (line, d) }
            }
        }
        return best.map { ($0.0, $0.1) }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                searchField
                content
            }
            .padding(.horizontal, Theme.Metric.gutter)
            .padding(.top, 4)
            .padding(.bottom, 104)
        }
        .task { await bootstrap() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Buses").font(.niyamiDisplay).foregroundStyle(Theme.ink)
            Text(userCoord == nil ? "RTL buses across Greater Malé." : "Live routes near you.")
                .font(.niyamiBody).foregroundStyle(Theme.inkDim)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkDim)
            TextField("Search all routes and stops", text: $query)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
        }
        .font(.niyamiBody)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, lineWidth: 1))
    }

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .loading, .idle:
            loading
        case .failed(let message):
            failed(message)
        case .loaded:
            if let n = nearest { nearestCard(n.line, n.meters) }
            Text(query.isEmpty ? "Routes near you" : "Results")
                .font(.app(15, .semibold)).foregroundStyle(Theme.inkDim)
            if routes.isEmpty {
                Text(query.isEmpty ? "No routes nearby." : "No routes match “\(query)”.")
                    .font(.niyamiBody).foregroundStyle(Theme.inkDim)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(routes) { line in
                        NavigationLink(value: TransitDestination.line(line.id)) { RouteRow(line: line) }
                            .buttonStyle(.plain)
                    }
                }
            }
            mapSection
        }
    }

    private func nearestCard(_ line: TransitLine, _ meters: Double) -> some View {
        NavigationLink(value: TransitDestination.line(line.id)) {
            HStack(spacing: 12) {
                Image(systemName: "dot.radiowaves.left.and.right").font(.app(18, .semibold)).foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color(rtlHex: line.color)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nearest bus").font(.niyamiCaption).foregroundStyle(.white.opacity(0.85))
                    Text("\(line.number) · \(distanceText(meters)) away").font(.app(16, .bold)).foregroundStyle(.white)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.app(13, .semibold)).foregroundStyle(.white.opacity(0.9))
            }
            .padding(16)
            .background(LinearGradient(colors: [Theme.accentSoft1, Theme.accentSoft2], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Live map").font(.app(15, .semibold)).foregroundStyle(Theme.inkDim)
            TransitMapView(center: userCoord ?? maleCenter, zoom: userCoord == nil ? 12 : 14.5, vehicles: pins)
                .frame(height: 460)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line, lineWidth: 1))
        }
        .padding(.top, 4)
    }

    private var loading: some View {
        VStack(spacing: 10) {
            ProgressView().tint(Theme.accent)
            Text("Loading RTL routes…").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 50)
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.app(24)).foregroundStyle(Theme.inkDim)
            Text(message).font(.niyamiBody).foregroundStyle(Theme.inkDim).multilineTextAlignment(.center)
            Button("Try again") { Task { await store.load() } }
                .font(.app(15, .semibold)).foregroundStyle(Theme.accent)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
    }

    private func distanceText(_ m: Double) -> String {
        m < 950 ? "\(Int((m / 50).rounded()) * 50) m" : String(format: "%.1f km", m / 1000)
    }

    private func bootstrap() async {
        location.start()
        await store.loadIfNeeded()
        while !Task.isCancelled {
            liveByLine = await store.liveBuses(routes.map(\.id))
            try? await Task.sleep(for: .seconds(6))
        }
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

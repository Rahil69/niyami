//
//  RtlBrowseView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import MapKit

enum RtlBrowseKind {
    case bus, ferry
    var title: String { self == .bus ? "Buses" : "Ferries" }
    var blurb: String {
        self == .bus
            ? "RTL buses across Greater Malé and the atolls."
            : "RTL harbour and atoll ferries."
    }
}

/// Where the RTL stack can push.
enum TransitDestination: Hashable {
    case line(String)
    case stop(String)
    case ticket(String)
}

/// Greater Malé — Malé, Hulhumalé and the airport.
let maleRegion = MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 4.2105, longitude: 73.5215),
    latitudinalMeters: 11000, longitudinalMeters: 11000
)

/// RTL bus / ferry home — a live map with a sheet of routes over it.
struct RtlBrowseView: View {
    let kind: RtlBrowseKind
    @Binding var service: ServiceTab

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                TransitMapView(center: maleRegion.center, zoom: 12).ignoresSafeArea()

                LinearGradient(colors: [Theme.canvas.opacity(0.95), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 150).ignoresSafeArea().allowsHitTesting(false)

                VStack(spacing: 0) {
                    ServiceTabBar(selection: $service)
                        .padding(.horizontal, Theme.Metric.gutter)
                        .padding(.top, 8)
                    Spacer()
                }

                if kind == .bus { BusSheet() } else { ferrySheet }
            }
            .navigationDestination(for: TransitDestination.self) { dest in
                switch dest {
                case .line(let id): RtlRouteView(lineId: id)
                case .stop(let id): RtlStopView(stopId: id)
                case .ticket(let id): RtlTicketView(lineId: id)
                }
            }
        }
    }

    private var ferrySheet: some View {
        TransitSheet {
            VStack(alignment: .leading, spacing: 16) {
                header(kind.title, kind.blurb)
                VStack(spacing: 10) {
                    Image(systemName: "ferry.fill").font(.app(26)).foregroundStyle(Theme.inkFaint)
                    Text("Ferries are next").font(.app(15, .semibold)).foregroundStyle(Theme.inkDim)
                    Text("Harbour and atoll ferries are being brought over from the Android app.")
                        .font(.niyamiCaption).foregroundStyle(Theme.inkFaint).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28)
            }
        }
    }
}

// MARK: - Bus sheet (routes)

private struct BusSheet: View {
    @State private var store = RtlStore.shared
    @State private var query = ""

    private var routes: [TransitLine] {
        let q = query.trimmed.lowercased()
        guard !q.isEmpty else { return store.busLines }
        return store.busLines.filter {
            $0.number.lowercased().contains(q) || $0.name.lowercased().contains(q) || $0.area.lowercased().contains(q)
        }
    }

    var body: some View {
        TransitSheet {
            VStack(alignment: .leading, spacing: 14) {
                header("Buses", "RTL buses across Greater Malé and the atolls.")
                searchField
                content
            }
        }
        .task { await store.loadIfNeeded() }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkDim)
            TextField("Search routes and stops", text: $query)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
        }
        .font(.niyamiBody)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surfaceHi))
    }

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .loading, .idle:
            loading
        case .failed(let message):
            failed(message)
        case .loaded:
            if routes.isEmpty {
                Text(query.isEmpty ? "No routes available." : "No routes match “\(query)”.")
                    .font(.niyamiBody).foregroundStyle(Theme.inkDim)
                    .frame(maxWidth: .infinity).padding(.vertical, 28)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 10) {
                        ForEach(routes) { line in
                            NavigationLink(value: TransitDestination.line(line.id)) {
                                RouteRow(line: line)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private var loading: some View {
        VStack(spacing: 10) {
            ProgressView().tint(Theme.accent)
            Text("Loading RTL routes…").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.app(24)).foregroundStyle(Theme.inkDim)
            Text(message).font(.niyamiBody).foregroundStyle(Theme.inkDim).multilineTextAlignment(.center)
            Button("Try again") { Task { await store.load() } }
                .font(.app(15, .semibold)).foregroundStyle(Theme.accent)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }
}

struct RouteRow: View {
    let line: TransitLine

    var body: some View {
        HStack(spacing: 14) {
            Text(line.number)
                .font(.app(15, .bold)).foregroundStyle(.white)
                .frame(minWidth: 46, minHeight: 34)
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(rtlHex: line.color)))
            VStack(alignment: .leading, spacing: 2) {
                Text(line.name).font(.app(15, .semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(1)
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

// MARK: - Shared sheet chrome

/// A rounded bottom sheet that floats over the map, a little past half the screen.
struct TransitSheet<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 14) {
                    Capsule().fill(Theme.line).frame(width: 40, height: 5).frame(maxWidth: .infinity)
                    content
                }
                .padding(20).padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: geo.size.height * 0.62, alignment: .top)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                        .fill(Theme.surface)
                        .overlay(UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                            .strokeBorder(Theme.line, lineWidth: 1))
                        .ignoresSafeArea(edges: .bottom)
                )
            }
        }
    }
}

@ViewBuilder
func header(_ title: String, _ blurb: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.app(24, .bold)).foregroundStyle(Theme.ink)
        Text(blurb).font(.niyamiBody).foregroundStyle(Theme.inkDim)
    }
}

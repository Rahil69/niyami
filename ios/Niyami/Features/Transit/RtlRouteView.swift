//
//  RtlRouteView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import CoreLocation

/// One bus route: its path and stops on the map, live buses moving on it, and a
/// list of stops you can open.
struct RtlRouteView: View {
    let lineId: String
    @State private var store = RtlStore.shared

    @State private var detail: LineDetail?
    @State private var live: LiveLine = LiveLine(vehicles: [], arrivals: [])
    @State private var error: String?

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else if let error {
                Failure(message: error) { Task { await loadDetail() } }
            } else {
                ProgressView().tint(Theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(SeaBackground())
        .navigationTitle(detail.map { "\($0.line.number) · \($0.line.name)" } ?? "Route")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if detail != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: TransitDestination.ticket(lineId)) {
                        Label("Buy", systemImage: "ticket")
                    }
                }
            }
        }
        .task(id: lineId) {
            await loadDetail()
            while !Task.isCancelled {
                await loadLive()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func content(_ detail: LineDetail) -> some View {
        let color = Color(rtlHex: detail.line.color)
        let ui = UIColor(rtlHex: detail.line.color)
        let points = detail.line.stops.map(\.point)
        return VStack(spacing: 0) {
            TransitMapView(
                center: centerOf(points),
                zoom: fitZoom(points),
                vehicles: live.vehicles.map {
                    VehiclePin(id: $0.id, coordinate: $0.point.coordinate, color: ui,
                               isNearest: false, systemImage: "bus.fill")
                },
                stops: detail.line.stops.map { StopPin(id: $0.id, coordinate: $0.point.coordinate, color: ui) },
                pathSegments: detail.path.segments.map { $0.map(\.coordinate) },
                pathColor: ui
            )
            .frame(height: 300)

            stopList(detail.line, color: color)
        }
    }

    private func stopList(_ line: TransitLine, color: Color) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("\(line.stops.count) stops").font(.app(16, .bold)).foregroundStyle(Theme.ink)
                    Spacer()
                    if !live.vehicles.isEmpty {
                        Label("\(live.vehicles.count) live", systemImage: "dot.radiowaves.left.and.right")
                            .font(.niyamiCaption).foregroundStyle(color)
                    }
                }
                .padding(.horizontal, Theme.Metric.gutter).padding(.vertical, 14)

                ForEach(Array(line.stops.enumerated()), id: \.element.id) { index, stop in
                    NavigationLink(value: TransitDestination.stop(stop.id)) {
                        stopRow(stop, color: color, isLast: index == line.stops.count - 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 24)
        }
    }

    private func stopRow(_ stop: LineStop, color: Color, isLast: Bool) -> some View {
        let mins = live.arrivals.filter { $0.stopId == stop.id }.map(\.minutes).min()
        return HStack(spacing: 14) {
            VStack(spacing: 0) {
                Circle().fill(color).frame(width: 12, height: 12)
                if !isLast { Rectangle().fill(color.opacity(0.35)).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .frame(width: 12)

            VStack(alignment: .leading, spacing: 3) {
                Text(stop.name).font(.app(15, .semibold)).foregroundStyle(Theme.ink)
                if let mins {
                    Text(mins == 0 ? "Arriving now" : "Bus in \(mins) min")
                        .font(.niyamiCaption).foregroundStyle(color)
                } else if let next = stop.departures.first {
                    Text("Next \(next)").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                } else {
                    Text("No more today").font(.niyamiCaption).foregroundStyle(Theme.inkFaint)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.app(12, .semibold)).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 8).padding(.horizontal, Theme.Metric.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: - Loading

    private func loadDetail() async {
        error = nil
        do { detail = try await store.line(lineId) }
        catch let err { error = (err as? TransportError)?.errorDescription ?? "Couldn't load this route." }
    }

    private func loadLive() async {
        if let l = try? await store.liveLine(lineId) { live = l }
    }

    private func centerOf(_ points: [LngLat]) -> CLLocationCoordinate2D {
        guard let first = points.first else { return maleCenter }
        var minLat = first.lat, maxLat = first.lat, minLng = first.lng, maxLng = first.lng
        for p in points {
            minLat = min(minLat, p.lat); maxLat = max(maxLat, p.lat)
            minLng = min(minLng, p.lng); maxLng = max(maxLng, p.lng)
        }
        return CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
    }

    private func fitZoom(_ points: [LngLat]) -> Double {
        guard let first = points.first else { return 12 }
        var minLat = first.lat, maxLat = first.lat, minLng = first.lng, maxLng = first.lng
        for p in points {
            minLat = min(minLat, p.lat); maxLat = max(maxLat, p.lat)
            minLng = min(minLng, p.lng); maxLng = max(maxLng, p.lng)
        }
        let span = max(maxLat - minLat, maxLng - minLng, 0.004)
        return min(max(log2(180.0 / span) - 1.3, 10.5), 15)
    }
}

/// Shared failure state for the RTL screens.
struct Failure: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(Theme.inkDim)
            Text(message).font(.niyamiBody).foregroundStyle(Theme.inkDim).multilineTextAlignment(.center)
            Button("Try again", action: retry)
                .font(.app(15, .semibold)).foregroundStyle(Theme.accent)
        }
        .padding(Theme.Metric.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

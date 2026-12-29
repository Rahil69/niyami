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
    var service: RtlService { self == .bus ? .bus : .harbourFerry }
}

/// RTL bus / ferry home — a live map with a sheet of routes over it, mirroring
/// the Android `rtl` module. The map is live now; routes, stops, timetables,
/// sailings and tickets are ported from the Android data layer in the next stage.
struct RtlBrowseView: View {
    let kind: RtlBrowseKind
    @Binding var service: ServiceTab

    /// Greater Malé — Malé, Hulhumalé and the airport.
    private static let male = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 4.2105, longitude: 73.5215),
        latitudinalMeters: 11000, longitudinalMeters: 11000
    )

    var body: some View {
        ZStack(alignment: .top) {
            Map(initialPosition: .region(Self.male))
                .ignoresSafeArea()

            // Keep the tab bar readable over the map.
            LinearGradient(colors: [Theme.canvas.opacity(0.9), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 140)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                ServiceTabBar(selection: $service)
                    .padding(.horizontal, Theme.Metric.gutter)
                    .padding(.top, 8)
                Spacer()
            }

            sheet
        }
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(alignment: .leading, spacing: 16) {
                Capsule().fill(Theme.line).frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 4) {
                    Text(kind.title).font(.app(24, .bold)).foregroundStyle(Theme.ink)
                    Text(kind.blurb).font(.niyamiBody).foregroundStyle(Theme.inkDim)
                }

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkDim)
                    Text("Search routes and stops").foregroundStyle(Theme.inkFaint)
                    Spacer()
                }
                .font(.niyamiBody)
                .padding(.horizontal, 16).padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surfaceHi))

                VStack(spacing: 10) {
                    Image(systemName: kind == .bus ? "bus.fill" : "ferry.fill")
                        .font(.app(26)).foregroundStyle(Theme.inkFaint)
                    Text("Live routes are on the way")
                        .font(.app(15, .semibold)).foregroundStyle(Theme.inkDim)
                    Text("RTL timetables, stops and tickets are being brought over from the Android app.")
                        .font(.niyamiCaption).foregroundStyle(Theme.inkFaint)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            }
            .padding(20)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                    .fill(Theme.surface)
                    .overlay(
                        UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                            .strokeBorder(Theme.line, lineWidth: 1)
                    )
                    .ignoresSafeArea(edges: .bottom)
            )
        }
    }
}

//
//  ServicesHomeView.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// The Niyami hub — the app's entry point. Niyami is the navigator (a dhoni's
/// helmsman), so the home leads with the journey: a bold flight hero drawn as a
/// charted route, with the other ways to travel waiting below.
struct ServicesHomeView: View {
    @State private var showFlights = false

    var body: some View {
        ZStack {
            SeaBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    greeting
                    FlightHeroCard { showFlights = true }
                    secondary
                    footer
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.top, 8)
                .padding(.bottom, 36)
            }
        }
        .fullScreenCover(isPresented: $showFlights) {
            MaldivianFlightsView()
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack {
            Text("niyami")
                .font(.niyamiWordmark)
                .foregroundStyle(Theme.ink)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "location.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.chart)
                Text("Malé")
                    .font(.niyamiCaption)
                    .foregroundStyle(Theme.inkDim)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule().fill(Theme.surface)
                    .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
            )
        }
    }

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greetingText)
                .font(.niyamiCaption)
                .foregroundStyle(Theme.inkDim)
            Text("Where to today?")
                .font(.niyamiDisplay)
                .foregroundStyle(Theme.ink)
        }
    }

    private var secondary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("More ways to get around")
                .font(.niyamiCaption)
                .foregroundStyle(Theme.inkDim)
            HStack(spacing: 12) {
                ForEach(TravelService.all.filter { $0.status == .soon }) { service in
                    SoonTile(service: service)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "location.north.fill")
                .rotationEffect(.degrees(45))
                .font(.system(size: 10, weight: .semibold))
            Text("Your navigator across the Maldives")
                .font(.niyamiCaption)
        }
        .foregroundStyle(Theme.inkFaint)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 4)
    }

    private var greetingText: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Travelling late?"
        }
    }
}

// MARK: - Flight hero

/// The primary action, as a charted route: a dashed arc between an origin dot
/// and a beacon destination, with the live flight service and its search entry.
private struct FlightHeroCard: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            ZStack {
                RouteArt()
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: "airplane")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.air)
                        Text("Maldivian")
                            .font(.niyamiCaption)
                            .foregroundStyle(Theme.inkDim)
                        Spacer()
                        StatusChip(kind: .live)
                    }

                    Spacer(minLength: 56)

                    Text("Fly the atolls")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text("Domestic flights, booked end to end.")
                        .font(.niyamiBody)
                        .foregroundStyle(Theme.inkDim)

                    Spacer(minLength: 18)

                    searchAffordance
                }
                .padding(20)
            }
            .frame(height: 264)
            .background(
                RoundedRectangle(cornerRadius: 24)
                    .fill(LinearGradient(colors: [Theme.surfaceHi, Theme.surface],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(Theme.air.opacity(0.4), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
    }

    private var searchAffordance: some View {
        HStack {
            Text("Search flights")
                .font(.niyamiTitle)
                .foregroundStyle(Theme.seaDeep)
            Spacer()
            Image(systemName: "arrow.right")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.seaDeep)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.beacon))
    }
}

/// Decorative chart motif behind the hero: faint atoll dots, a dashed route arc,
/// an origin dot, a beacon destination, and a plane in flight.
private struct RouteArt: View {
    private let atolls: [CGPoint] = [
        .init(x: 0.30, y: 0.20), .init(x: 0.46, y: 0.32), .init(x: 0.68, y: 0.22),
        .init(x: 0.80, y: 0.15), .init(x: 0.38, y: 0.15), .init(x: 0.24, y: 0.33),
    ]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let start = CGPoint(x: w * 0.04, y: h * 0.40)
            let end = CGPoint(x: w * 0.90, y: h * 0.38)
            let control = CGPoint(x: w * 0.46, y: h * 0.11)

            ZStack {
                ForEach(0..<atolls.count, id: \.self) { i in
                    Circle()
                        .fill(Theme.chart.opacity(0.14))
                        .frame(width: 3, height: 3)
                        .position(x: atolls[i].x * w, y: atolls[i].y * h)
                }

                Path { p in p.move(to: start); p.addQuadCurve(to: end, control: control) }
                    .stroke(Theme.air.opacity(0.45),
                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 6]))

                Circle()
                    .fill(Theme.beacon)
                    .frame(width: 10, height: 10)
                    .shadow(color: Theme.beacon.opacity(0.9), radius: 6)
                    .position(end)

                Image(systemName: "airplane")
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(Theme.air)
                    .rotationEffect(.degrees(-10))
                    .position(x: w * 0.62, y: h * 0.19)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Secondary service

/// A compact "coming soon" tile for a not-yet-live service.
private struct SoonTile: View {
    let service: TravelService

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: service.systemImage)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(service.tint.opacity(0.9))
            Spacer(minLength: 8)
            Text(service.name)
                .font(.niyamiTitle)
                .foregroundStyle(Theme.ink)
            HStack(spacing: 6) {
                Text(service.provider)
                    .font(.niyamiCaption)
                    .foregroundStyle(Theme.inkFaint)
                Spacer()
                Text("soon")
                    .font(.niyamiCaption)
                    .foregroundStyle(Theme.inkFaint)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.Metric.cardRadius)
                .fill(Theme.surface.opacity(0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Metric.cardRadius)
                        .strokeBorder(service.tint.opacity(0.14), lineWidth: 1)
                )
        )
    }
}

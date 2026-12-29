//
//  ServicesHomeView.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// The Niyami hub — the app's entry point. Niyami is the navigator (a dhoni's
/// helmsman), so the home asks where you're headed and offers each way to get
/// there. A live service opens its flow full-screen; others wait their turn.
struct ServicesHomeView: View {
    @State private var showFlights = false

    var body: some View {
        ZStack {
            SeaBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    prompt
                    services
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.top, 8)
                .padding(.bottom, 40)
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
            Image(systemName: "location.north.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.chart)
                .rotationEffect(.degrees(45))
        }
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Where to today?")
                .font(.niyamiDisplay)
                .foregroundStyle(Theme.ink)
            HStack(spacing: 10) {
                Rectangle()
                    .fill(Theme.line)
                    .frame(height: Theme.Metric.hairline)
                Text("MLE 073°")
                    .font(.niyamiReadout)
                    .foregroundStyle(Theme.inkFaint)
            }
        }
    }

    private var services: some View {
        VStack(spacing: 14) {
            ForEach(TravelService.all) { service in
                ServiceCard(service: service) {
                    if service.id == "flights" { showFlights = true }
                }
            }
        }
    }
}

/// A full-width service row: an element-tinted edge + glyph, the name and
/// provider, and a live/soon chip. Tapping a live one runs its `action`.
private struct ServiceCard: View {
    let service: TravelService
    let action: () -> Void

    private var isLive: Bool { service.status == .live }

    var body: some View {
        Button(action: { if isLive { action() } }) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(service.tint.opacity(0.14))
                    Image(systemName: service.systemImage)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(service.tint)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 3) {
                    Text(service.name)
                        .font(.niyamiTitle)
                        .foregroundStyle(Theme.ink)
                    Text(service.provider)
                        .font(.niyamiCaption)
                        .foregroundStyle(Theme.inkDim)
                }

                Spacer()
                StatusChip(kind: isLive ? .live : .soon)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: Theme.Metric.cardRadius)
                    .fill(Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Metric.cardRadius)
                            .strokeBorder(service.tint.opacity(isLive ? 0.45 : 0.12),
                                          lineWidth: Theme.Metric.hairline)
                    )
            )
            .opacity(isLive ? 1 : 0.6)
        }
        .buttonStyle(.plain)
        .disabled(!isLive)
    }
}

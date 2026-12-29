//
//  ServicesHomeView.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// The Niyami hub — the app's entry point. One emphasized action (the live
/// flight service) set against quiet, deliberately understated alternatives.
struct ServicesHomeView: View {
    @State private var showFlights = false

    private var soon: [TravelService] { TravelService.all.filter { $0.status == .soon } }

    var body: some View {
        ZStack {
            SeaBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    Text("niyami")
                        .font(.niyamiWordmark)
                        .foregroundStyle(Theme.ink)
                        .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(greetingText)
                            .font(.niyamiBody)
                            .foregroundStyle(Theme.inkDim)
                        Text("Where to today?")
                            .font(.system(size: 36, weight: .bold))
                            .foregroundStyle(Theme.ink)
                    }

                    flightsBlock
                    alternatives
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.bottom, 40)
            }
        }
        .fullScreenCover(isPresented: $showFlights) {
            MaldivianFlightsView()
        }
    }

    // The emphasized action: a flat block, a single beacon accent at its edge.
    private var flightsBlock: some View {
        Button { showFlights = true } label: {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Theme.beacon)
                    .frame(width: 4)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Flights")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text("Maldivian domestic routes, booked end to end in the app.")
                        .font(.niyamiBody)
                        .foregroundStyle(Theme.inkDim)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Book a flight")
                        .font(.niyamiTitle)
                        .foregroundStyle(Theme.beacon)
                        .padding(.top, 4)
                }
                .padding(22)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // The quiet alternatives: plain rows, hairline-separated, visibly waiting.
    private var alternatives: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("More ways to get around")
                .font(.niyamiCaption)
                .foregroundStyle(Theme.inkFaint)
                .padding(.bottom, 4)

            ForEach(Array(soon.enumerated()), id: \.element.id) { index, service in
                if index > 0 {
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                HStack(spacing: 16) {
                    Image(systemName: service.systemImage)
                        .font(.system(size: 19))
                        .foregroundStyle(Theme.inkFaint)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(service.name)
                            .font(.niyamiTitle)
                            .foregroundStyle(Theme.inkDim)
                        Text(service.provider)
                            .font(.niyamiCaption)
                            .foregroundStyle(Theme.inkFaint)
                    }
                    Spacer()
                    Text("Soon")
                        .font(.niyamiCaption)
                        .foregroundStyle(Theme.inkFaint)
                }
                .padding(.vertical, 18)
            }
        }
    }

    private var greetingText: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Travelling late"
        }
    }
}

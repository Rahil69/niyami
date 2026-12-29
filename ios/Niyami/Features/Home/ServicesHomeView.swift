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

            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        masthead
                        headline
                            .padding(.top, 36)
                        flightsBlock
                            .padding(.top, 36)
                        alternatives
                            .padding(.top, 40)
                        Spacer(minLength: 32)
                        footer
                    }
                    .frame(minHeight: proxy.size.height, alignment: .top)
                    .padding(.horizontal, Theme.Metric.gutter)
                    .padding(.vertical, 12)
                }
            }
        }
        .fullScreenCover(isPresented: $showFlights) {
            MaldivianFlightsView()
        }
    }

    private var masthead: some View {
        Text("niyami")
            .font(.system(size: 22, weight: .heavy, design: .rounded))
            .tracking(0.3)
            .foregroundStyle(Theme.ink)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greetingText)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.inkDim)
            Text("Where to today?")
                .font(.system(size: 38, weight: .bold))
                .tracking(-0.5)
                .foregroundStyle(Theme.ink)
        }
    }

    // The emphasized action: a flat block with a single beacon marker at its edge.
    private var flightsBlock: some View {
        Button { showFlights = true } label: {
            VStack(alignment: .leading, spacing: 12) {
                Text("Flights")
                    .font(.system(size: 30, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.ink)
                Text("Every Maldivian domestic route, booked in the app.")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Theme.inkDim)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Book a flight")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.beacon)
                    .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface)
            .overlay(alignment: .leading) {
                Rectangle().fill(Theme.beacon).frame(width: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // The quiet alternatives: plain rows, inset hairlines, visibly waiting.
    private var alternatives: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("More ways to get around")
                .font(.system(size: 13, weight: .medium))
                .tracking(0.3)
                .foregroundStyle(Theme.inkFaint)
                .padding(.bottom, 8)

            ForEach(Array(soon.enumerated()), id: \.element.id) { index, service in
                if index > 0 {
                    Rectangle()
                        .fill(Theme.line)
                        .frame(height: 1)
                        .padding(.leading, 40)
                }
                HStack(spacing: 16) {
                    Image(systemName: service.systemImage)
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.inkDim)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(service.name)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.inkDim)
                        Text(service.provider)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.inkFaint)
                    }
                    Spacer()
                    Text("Soon")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.inkFaint)
                }
                .padding(.vertical, 18)
            }
        }
    }

    private var footer: some View {
        Text("Your navigator across the Maldives")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.inkFaint)
            .frame(maxWidth: .infinity, alignment: .center)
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

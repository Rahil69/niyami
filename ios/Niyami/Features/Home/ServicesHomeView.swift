//
//  ServicesHomeView.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// The Niyami hub — a warm, editorial travel home. A greeting, a search, the
/// ways to travel, and a few islands to get you dreaming.
struct ServicesHomeView: View {
    @State private var showFlights = false

    var body: some View {
        ZStack(alignment: .bottom) {
            SeaBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    greeting
                    SearchPill { showFlights = true }
                    ServiceGrid { showFlights = true }
                    popularIslands
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.top, 8)
                .padding(.bottom, 110)   // clear the tab bar
            }

            TabBar()
        }
        .fullScreenCover(isPresented: $showFlights) {
            MaldivianFlightsView()
        }
    }

    // MARK: - Greeting

    private var greeting: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greetingText)
                    .font(.niyamiCaption)
                    .foregroundStyle(Theme.inkDim)
                Text("Where to in the Maldives?")
                    .font(.niyamiDisplay)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Circle()
                .fill(Theme.surface)
                .frame(width: 44, height: 44)
                .overlay(Image(systemName: "bell").font(.system(size: 17)).foregroundStyle(Theme.ink))
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
        }
    }

    // MARK: - Popular islands

    private var popularIslands: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Popular islands")
                    .font(.niyamiSerif(22, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text("See all")
                    .font(.niyamiCaption)
                    .foregroundStyle(Theme.coral)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Island.popular) { island in
                        DestinationCard(island: island) { showFlights = true }
                    }
                }
            }
            .scrollClipDisabled()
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

// MARK: - Search

private struct SearchPill: View {
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.inkFaint)
                Text("Search flights & islands")
                    .font(.niyamiBody)
                    .foregroundStyle(Theme.inkFaint)
                Spacer()
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.coral))
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(Theme.surface)
                    .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Service grid

private struct ServiceGrid: View {
    let openFlights: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(TravelService.all) { service in
                ServiceTile(service: service) {
                    if service.status == .live { openFlights() }
                }
            }
            MoreTile()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous)
                .fill(Theme.lavender)
        )
    }
}

private struct ServiceTile: View {
    let service: TravelService
    let tap: () -> Void
    private var live: Bool { service.status == .live }

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Circle()
                        .fill(Theme.surface)
                        .frame(width: 54, height: 54)
                        .overlay(
                            Image(systemName: service.systemImage)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(live ? Theme.ink : Theme.inkFaint)
                        )
                    if live {
                        Circle().fill(Theme.coral).frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(Theme.lavender, lineWidth: 2))
                            .offset(x: 2, y: -2)
                    }
                }
                Text(service.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(live ? Theme.ink : Theme.inkDim)
            }
            .frame(maxWidth: .infinity)
            .opacity(live ? 1 : 0.7)
        }
        .buttonStyle(.plain)
        .disabled(!live)
    }
}

private struct MoreTile: View {
    var body: some View {
        VStack(spacing: 8) {
            Circle()
                .fill(Theme.surface)
                .frame(width: 54, height: 54)
                .overlay(Image(systemName: "ellipsis").font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.inkDim))
            Text("More")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.inkDim)
        }
        .frame(maxWidth: .infinity)
        .opacity(0.7)
    }
}

// MARK: - Destination card

private struct DestinationCard: View {
    let island: Island
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                // Placeholder "photo": a lagoon gradient with a soft horizon.
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: island.palette, startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(14)
                    VStack { Spacer()
                        HStack { Spacer()
                            Chip(text: "from MVR \(island.price)", fill: Theme.mint, textColor: Theme.ink)
                                .padding(10)
                        }
                    }
                }
                .frame(height: 150)

                VStack(alignment: .leading, spacing: 6) {
                    Text(island.name)
                        .font(.niyamiSerif(19, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(island.region)
                        .font(.niyamiCaption)
                        .foregroundStyle(Theme.inkDim)
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Theme.coral)
                        Text(island.rating).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text("· \(island.flight)").font(.niyamiCaption).foregroundStyle(Theme.inkFaint)
                    }
                    .padding(.top, 2)
                }
                .padding(14)
            }
            .frame(width: 200, alignment: .leading)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Bottom tab bar (visual)

private struct TabBar: View {
    var body: some View {
        HStack(spacing: 0) {
            tab("house.fill", active: true)
            tab("map", active: false)
            tab("suitcase", active: false)
            tab("person", active: false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(
            Capsule().fill(Theme.surface)
                .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
                .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
        )
        .padding(.bottom, 8)
    }

    private func tab(_ symbol: String, active: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(active ? .white : Theme.inkDim)
            .frame(width: 52, height: 52)
            .background(Circle().fill(active ? Theme.coral : .clear))
    }
}

// MARK: - Island data (placeholder content)

struct Island: Identifiable {
    let id = UUID()
    let name: String
    let region: String
    let price: String
    let rating: String
    let flight: String
    let palette: [Color]

    static let popular: [Island] = [
        Island(name: "Addu · Gan", region: "Seenu Atoll", price: "1,290", rating: "4.8",
               flight: "1h 30m", palette: [Color(hex: 0x6FD0E0), Color(hex: 0xBfE9DD)]),
        Island(name: "Hanimaadhoo", region: "Haa Dhaalu", price: "1,150", rating: "4.7",
               flight: "1h 10m", palette: [Color(hex: 0x7EC8C0), Color(hex: 0xE7E3C9)]),
        Island(name: "Fuvahmulah", region: "Gnaviyani", price: "1,420", rating: "4.9",
               flight: "1h 25m", palette: [Color(hex: 0x5FB9D6), Color(hex: 0xCfE9D2)]),
        Island(name: "Dharavandhoo", region: "Baa Atoll", price: "990", rating: "4.8",
               flight: "25m", palette: [Color(hex: 0x86D2C4), Color(hex: 0xF0E4C4)]),
    ]
}

//
//  RootView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// The four ways to get around that Niyami covers. The app opens on `flights`
/// (Maldivian's booking flow); the top bar switches to RTL's buses and ferries,
/// and to taxis.
enum ServiceTab: String, CaseIterable, Identifiable {
    case flights, bus, ferry, taxi
    var id: String { rawValue }

    var title: String {
        switch self {
        case .flights: return "Flights"
        case .bus:     return "Bus"
        case .ferry:   return "Ferry"
        case .taxi:    return "Taxi"
        }
    }

    var systemImage: String {
        switch self {
        case .flights: return "airplane"
        case .bus:     return "bus.fill"
        case .ferry:   return "ferry.fill"
        case .taxi:    return "car.fill"
        }
    }
}

/// App root. The Maldivian flight page stays mounted underneath (so its engine
/// browser-check isn't re-run on every switch); picking another service covers
/// it with that service's own page.
struct RootView: View {
    @State private var service: ServiceTab = .flights

    var body: some View {
        ZStack {
            MaldivianFlightsView(service: $service)

            switch service {
            case .flights:
                EmptyView()
            case .bus:
                RtlBrowseView(kind: .bus, service: $service)
                    .transition(.opacity)
            case .ferry:
                RtlBrowseView(kind: .ferry, service: $service)
                    .transition(.opacity)
            case .taxi:
                TaxiView(service: $service)
                    .transition(.opacity)
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.light)
    }
}

/// The persistent top bar shown on every service page. Tapping a pill switches
/// the whole page under it.
struct ServiceTabBar: View {
    @Binding var selection: ServiceTab

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ServiceTab.allCases) { tab in
                    let active = tab == selection
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { selection = tab }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: tab.systemImage).font(.app(15, .semibold))
                            Text(tab.title).font(.app(15, .semibold))
                        }
                        .foregroundStyle(active ? Theme.ink : Theme.inkFaint)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .background(
                            Capsule().fill(active ? Theme.surface : .clear)
                                .overlay(Capsule().strokeBorder(active ? Theme.line : .clear, lineWidth: 1))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

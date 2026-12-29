//
//  RootView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// The three services the top bar switches between. RTL opens a hub that then
/// lets you pick Bus or Ferry.
enum ServiceTab: String, CaseIterable, Identifiable {
    case flights, rtl, taxi
    var id: String { rawValue }

    var title: String {
        switch self {
        case .flights: return "Flights"
        case .rtl:     return "RTL"
        case .taxi:    return "Taxi"
        }
    }

    var systemImage: String {
        switch self {
        case .flights: return "airplane"
        case .rtl:     return "bus.fill"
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
            case .rtl:
                RtlHubView(service: $service).transition(.opacity)
            case .taxi:
                TaxiView(service: $service).transition(.opacity)
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.light)
    }
}

/// The persistent top bar shown on every service page.
struct ServiceTabBar: View {
    @Binding var selection: ServiceTab

    var body: some View {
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
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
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

// MARK: - Niyami header (FLYORA-style wordmark)

/// A round header button (menu / bell / …).
struct HeaderCircle: View {
    let system: String
    var body: some View {
        Circle().fill(Theme.surface)
            .frame(width: 42, height: 42)
            .overlay(Image(systemName: system).font(.app(16, .semibold)).foregroundStyle(Theme.ink))
            .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// The app header: a menu button, the centred logo + "niyami" wordmark, and a
/// trailing button. A real logo goes left of the wordmark later.
struct NiyamiHeader<Trailing: View>: View {
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            HeaderCircle(system: "line.3.horizontal")
            Spacer()
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.accentSoft1, Theme.accent],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 30, height: 30)
                    .overlay(Image(systemName: "paperplane.fill").font(.app(13, .bold)).foregroundStyle(.white))
                Text("niyami").font(.niyamiWordmark).foregroundStyle(Theme.ink)
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, Theme.Metric.gutter)
        .frame(height: 52)
    }
}

extension NiyamiHeader where Trailing == HeaderCircle {
    init() { self.init { HeaderCircle(system: "bell") } }
}

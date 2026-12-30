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
        .overlay(alignment: .bottom) { BottomNavBar() }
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
                    .padding(.vertical, 17)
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

/// The app header: the logo on the left and an optional trailing button (the
/// flight page's menu). A real logo replaces the placeholder mark later.
struct NiyamiHeader<Trailing: View>: View {
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [Theme.accentSoft1, Theme.accent],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 32, height: 32)
                .overlay(Image(systemName: "paperplane.fill").font(.app(14, .bold)).foregroundStyle(.white))
            Spacer()
            trailing
        }
        .padding(.horizontal, Theme.Metric.gutter)
        .padding(.top, 10)
        .frame(height: 50, alignment: .bottom)
    }
}

extension NiyamiHeader where Trailing == EmptyView {
    init() { self.init { EmptyView() } }
}

// MARK: - Bottom nav bar (FLYORA-style)

/// Floating bottom bar: the selected item is a dark pill with its label; the
/// rest are round icon buttons. Visual for now.
struct BottomNavBar: View {
    @State private var selected = 0

    private let items: [(icon: String, label: String)] = [
        ("house.fill", "Home"),                 // the flight / RTL / taxi hub
        ("clock.arrow.circlepath", "Logs"),     // history of ticket attempts
        ("person", "Account"),                  // user data
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { selected = i }
                } label: {
                    item(i, active: i == selected)
                }
                .buttonStyle(.plain)
                if i < items.count - 1 { Spacer(minLength: 0) }
            }
        }
        .padding(.horizontal, Theme.Metric.gutter)
        .padding(.top, 12)
        .background(
            LinearGradient(colors: [Theme.canvas.opacity(0), Theme.canvas, Theme.canvas],
                           startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        )
    }

    @ViewBuilder
    private func item(_ i: Int, active: Bool) -> some View {
        if active {
            HStack(spacing: 8) {
                Image(systemName: items[i].icon).font(.app(15, .semibold))
                Text(items[i].label).font(.app(15, .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20).frame(height: 52)
            .background(Capsule().fill(Theme.ink))
        } else {
            Image(systemName: items[i].icon).font(.app(18, .regular)).foregroundStyle(Theme.inkDim)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Theme.surfaceHi))
        }
    }
}

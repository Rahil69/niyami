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

/// The bottom-bar sections.
enum NavTab: String, CaseIterable, Identifiable {
    case home, logs, account
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Home"
        case .logs: return "Logs"
        case .account: return "Account"
        }
    }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .logs: return "clock.arrow.circlepath"
        case .account: return "person"
        }
    }
}

/// App root. The Home hub (flight / RTL / taxi) stays mounted so its engine
/// browser-check isn't re-run; Logs and Account cover it when selected in the
/// bottom bar.
struct RootView: View {
    @State private var service: ServiceTab = .flights
    @State private var tab: NavTab = .home
    /// RTL's map is uncovered; the bottom bar gets out of its way.
    @State private var mapOpen = false
    /// RTL stays up once opened, so going back to it finds it as it was.
    @State private var rtlOpened = false
    @State private var flightVM = BookingViewModel(session: BookingSession(driver: WebViewDriver()))

    var body: some View {
        ZStack {
            home
            if tab == .logs { LogsView().transition(.opacity) }
            if tab == .account { AccountView(vm: flightVM).transition(.opacity) }
        }
        .overlay(alignment: .bottom) {
            if !mapOpen {
                BottomNavBar(selection: $tab)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: mapOpen)
        .onChange(of: service) { mapOpen = false }
        .task {
            // Ready before RTL is opened.
            LocationProvider.shared.startIfAllowed()
            await RtlStore.shared.refresh()
        }
        .tint(Theme.accent)
        .preferredColorScheme(.light)
    }

    private var home: some View {
        ZStack {
            MaldivianFlightsView(vm: flightVM, service: $service)

            if service == .rtl || rtlOpened {
                RtlHubView(service: $service, mapOpen: $mapOpen, isActive: service == .rtl)
                    .opacity(service == .rtl ? 1 : 0)
                    .allowsHitTesting(service == .rtl)
                    .accessibilityHidden(service != .rtl)
                    .transition(.opacity)
                    .onAppear { rtlOpened = true }
            }
            if service == .taxi {
                TaxiView(service: $service).transition(.opacity)
            }
        }
    }
}

/// The persistent top bar shown on every service page.
struct ServiceTabBar: View {
    @Binding var selection: ServiceTab
    /// Fills in the unselected tabs so they stay readable on top of a map.
    var overMap = false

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
                    .foregroundStyle(active ? Theme.ink : Theme.inkDim)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 17)
                    .background(
                        Capsule().fill(active ? Theme.surface : overMap ? Theme.canvas : .clear)
                            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1.5))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Bottom nav bar

/// A compact floating pill. The selected tab expands into a black pill with
/// its label; the others stay as quiet icons. No shadow — just a hairline.
struct BottomNavBar: View {
    @Binding var selection: NavTab

    var body: some View {
        HStack(spacing: 6) {
            ForEach(NavTab.allCases) { tab in
                let active = tab == selection
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { selection = tab }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tab.icon).font(.app(16, .semibold))
                        if active {
                            Text(tab.title).font(.app(15, .semibold)).fixedSize()
                                .transition(.opacity.combined(with: .move(edge: .leading)))
                        }
                    }
                    .foregroundStyle(active ? .white : Theme.inkDim)
                    .padding(.horizontal, active ? 20 : 15)
                    .frame(height: 50)
                    .background(Capsule().fill(active ? Theme.ink : .clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(
            Capsule().fill(Theme.surface)
                .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
        )
        .padding(.bottom, 2)
    }
}

// MARK: - Logs & Account (placeholders; Account holds the browser reset)

struct LogsView: View {
    var body: some View {
        ZStack {
            SeaBackground()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Logs").font(.niyamiDisplay).foregroundStyle(Theme.ink)
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath").font(.app(28)).foregroundStyle(Theme.inkFaint)
                        Text("No attempts yet").font(.app(15, .semibold)).foregroundStyle(Theme.inkDim)
                        Text("Every ticket you try to book — flights and RTL — will show up here.")
                            .font(.niyamiCaption).foregroundStyle(Theme.inkFaint).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 44)
                    .background(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius).fill(Theme.surface))
                }
                .padding(.horizontal, Theme.Metric.gutter).padding(.top, 16).padding(.bottom, 104)
            }
        }
    }
}

struct AccountView: View {
    @Bindable var vm: BookingViewModel
    @State private var clearing = false

    var body: some View {
        ZStack {
            SeaBackground()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Account").font(.niyamiDisplay).foregroundStyle(Theme.ink)
                    Text("Your profile and saved details will live here.")
                        .font(.niyamiBody).foregroundStyle(Theme.inkDim)

                    Button { Task { clearing = true; await vm.resetBrowser(); clearing = false } } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "trash").font(.app(18, .light)).foregroundStyle(Theme.inkDim)
                                .frame(width: 44, height: 44).background(Circle().fill(Theme.surfaceHi))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Clear cookies").font(.app(16, .semibold)).foregroundStyle(Theme.ink)
                                Text("Resets the booking browser if it gets stuck.")
                                    .font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                            }
                            Spacer()
                            if clearing { ProgressView().tint(Theme.accent) }
                            else { Image(systemName: "chevron.right").font(.app(13, .semibold)).foregroundStyle(Theme.inkFaint) }
                        }
                        .padding(16).cardStyle()
                    }
                    .buttonStyle(.plain).disabled(clearing)
                }
                .padding(.horizontal, Theme.Metric.gutter).padding(.top, 16).padding(.bottom, 104)
            }
        }
    }
}

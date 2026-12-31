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
        case .rtl:     return "bus"
        case .taxi:    return "car"
        }
    }
}

/// The bottom-bar sections.
enum NavTab: String, CaseIterable, Identifiable {
    case home, activity, account
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Home"
        case .activity: return "Activity"
        case .account: return "Account"
        }
    }
    var icon: String {
        switch self {
        case .home: return "house"
        case .activity: return "ticket"
        case .account: return "person"
        }
    }
}

/// App root. The Home hub (flight / RTL / taxi) stays mounted so its engine
/// browser-check isn't re-run; Activity and Account cover it when selected in the
/// bottom bar.
struct RootView: View {
    @State private var service: ServiceTab = .flights
    /// The form that's up, or that is under Taxi.
    @State private var page: ServiceTab = .flights
    @State private var blends = true
    @State private var tab: NavTab = .home
    /// RTL's map is uncovered; the bottom bar gets out of its way.
    @State private var mapOpen = false
    /// RTL is kept ready, and stays as it was when you go back to it.
    @State private var rtlOpened = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flightVM = BookingViewModel(session: BookingSession(driver: WebViewDriver()))

    var body: some View {
        ZStack {
            home
            if tab == .activity {
                ActivityView(vm: flightVM) { service = $0; tab = .home }.transition(.opacity)
            }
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
        .onChange(of: flightVM.lookup) { old, new in
            // The airline's page is behind the flight form, so go there for its check.
            if new == .needsCheck { service = .flights; tab = .home } else if old == .needsCheck { tab = .activity }
        }
        .task {
            // Ready before RTL is opened.
            LocationProvider.shared.startIfAllowed()
            await RtlStore.shared.refresh()
            rtlOpened = true
        }
        .environment(\.openActivity) { tab = .activity }
        .tint(Theme.accent)
        .preferredColorScheme(.light)
    }

    /// The pages lie on top of each other. The flight and RTL forms have the same
    /// boxes, so while one fades into the other both move together, and it looks
    /// like a single form changing.
    private var home: some View {
        ZStack {
            MaldivianFlightsView(vm: flightVM, service: $service)
                .environment(\.formShift, page == .rtl && !reduceMotion ? RtlStore.shared.formDrop : 0)

            if page == .rtl || rtlOpened {
                RtlHubView(service: $service, mapOpen: $mapOpen, isActive: service == .rtl, isShown: page == .rtl)
                    // Faded as one picture. Box by box, what's under it would show through.
                    .compositingGroup()
                    .animation(blends ? HomeStyle.blend : nil) { $0.opacity(page == .rtl ? 1 : 0) }
                    .allowsHitTesting(service == .rtl)
                    .accessibilityHidden(service != .rtl)
                    .onAppear { rtlOpened = true }
            }
            TaxiView(service: $service)
                .compositingGroup()
                .animation(HomeStyle.blend) { $0.opacity(service == .taxi ? 1 : 0) }
                .allowsHitTesting(service == .taxi)
                .accessibilityHidden(service != .taxi)
        }
        .onChange(of: service) { old, new in
            guard new != .taxi else { return }
            // Taxi covers everything, so what's under it is swapped unseen.
            blends = old != .taxi
            if blends { withAnimation(HomeStyle.morph) { page = new } } else { page = new }
        }
    }
}

extension EnvironmentValues {
    /// How far the flight form is moved down, to where RTL's is.
    @Entry var formShift: CGFloat = 0
}

/// The persistent top bar shown on every service page: an icon per service, and a
/// blue pill that slides to the chosen one.
struct ServiceTabBar: View {
    @Binding var selection: ServiceTab

    var body: some View {
        HStack(spacing: HomeStyle.gap) {
            ForEach(ServiceTab.allCases) { tab in
                let active = tab == selection
                Button {
                    withAnimation(HomeStyle.morph) { selection = tab }
                } label: {
                    Image(systemName: tab.systemImage).font(.app(20))
                        .foregroundStyle(active ? .white : HomeStyle.ink)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .background { pills }
    }

    private var pills: some View {
        GeometryReader { bar in
            let all = ServiceTab.allCases
            let width = (bar.size.width - HomeStyle.gap * CGFloat(all.count - 1)) / CGFloat(all.count)
            HStack(spacing: HomeStyle.gap) {
                ForEach(all) { _ in Capsule().fill(HomeStyle.wash) }
            }
            Capsule().fill(HomeStyle.sky)
                .frame(width: width)
                .offset(x: CGFloat(all.firstIndex(of: selection) ?? 0) * (width + HomeStyle.gap))
        }
    }
}

// MARK: - Bottom nav bar

/// A compact floating pill. The selected tab expands into a black pill with
/// its label; the others are quiet circles.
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
                        Image(systemName: tab.icon).font(.app(15, .medium))
                        if active {
                            Text(tab.title).font(.app(14, .medium)).fixedSize()
                                .transition(.opacity.combined(with: .move(edge: .leading)))
                        }
                    }
                    .foregroundStyle(active ? .white : HomeStyle.ink)
                    .padding(.horizontal, active ? 18 : 0)
                    .frame(minWidth: 46).frame(height: 46)
                    .background(Capsule().fill(active ? HomeStyle.ink : HomeStyle.wash))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
            }
        }
        .padding(4)
        .background(Capsule().fill(HomeStyle.page).shadow(color: .black.opacity(0.12), radius: 10, y: 4))
        .padding(.bottom, 2)
    }
}

// MARK: - Account (a placeholder that holds the browser reset)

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

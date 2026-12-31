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

/// The tabs.
enum NavTab: String, CaseIterable, Identifiable {
    case home, activity, inbox, account
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Home"
        case .activity: return "Activity"
        case .inbox: return "Inbox"
        case .account: return "Account"
        }
    }
    var icon: String {
        switch self {
        case .home: return "house"
        case .activity: return "list.bullet.rectangle.portrait"
        case .inbox: return "tray"
        case .account: return "person"
        }
    }
}

/// App root: Home, Activity, Inbox and Account in the system's tab bar. The airline's
/// page is behind all of it, so it keeps working whichever tab is up.
struct RootView: View {
    @State private var service: ServiceTab = .flights
    /// The form that's up, or that is under Taxi.
    @State private var page: ServiceTab = .flights
    @State private var blends = true
    @State private var tab: NavTab = .home
    @AppStorage(ChangeLog.seenKey) private var seenNews = 0
    /// RTL's map is uncovered.
    @State private var mapOpen = false
    /// RTL is kept ready, and stays as it was when you go back to it.
    @State private var rtlOpened = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flightVM = BookingViewModel(session: BookingSession(driver: WebViewDriver()))

    /// The bar goes away for the map, and for a booking, which has its own buttons down there.
    private var hidesBar: Bool { mapOpen || (service == .flights && !flightVM.path.isEmpty) }

    var body: some View {
        ZStack {
            DriverWebView(webView: flightVM.session.driver.webView).ignoresSafeArea()
                .accessibilityHidden(!flightVM.webViewVisible)
            tabs
                .opacity(flightVM.webViewVisible ? 0 : 1)
                .allowsHitTesting(!flightVM.webViewVisible)
                .accessibilityHidden(flightVM.webViewVisible)
            if flightVM.webViewVisible { DriverPage(vm: flightVM) }
        }
        .overlay { DialogHost() }
        .homeDialog(flightVM.bookingError.map {
            .notice(flightVM.path.last == .payment ? "Payment" : "That didn't work", $0) { flightVM.clearBookingError() }
        })
        .onChange(of: service) { mapOpen = false }
        .task { await flightVM.bootstrap() }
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

    private var tabs: some View {
        TabView(selection: $tab) {
            home
                .toolbar(hidesBar ? .hidden : .visible, for: .tabBar)
                .modifier(TabPage(tab: .home, selection: tab))
            ActivityView(vm: flightVM) { service = $0; tab = .home }.modifier(TabPage(tab: .activity, selection: tab))
            InboxView().modifier(TabPage(tab: .inbox, selection: tab))
                .badge(ChangeLog.all.filter { $0.id > seenNews }.count)
            AccountView(vm: flightVM).modifier(TabPage(tab: .account, selection: tab))
        }
        .tint(HomeStyle.sky)
    }

    private struct TabPage: ViewModifier {
        let tab: NavTab
        let selection: NavTab

        func body(content: Content) -> some View {
            content
                .tint(Theme.accent)
                .tabItem {
                    Image(systemName: tab.icon)
                        // Left alone, the system fills them all.
                        .environment(\.symbolVariants, tab == selection ? .fill : .none)
                        .accessibilityLabel(tab.title)
                }
                .tag(tab)
        }
    }

    /// The pages lie on top of each other. The flight and RTL forms have the same
    /// boxes, so while one fades into the other both move together, and it looks
    /// like a single form changing.
    private var home: some View {
        ZStack {
            SearchView(vm: flightVM, service: $service)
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

/// The segmented control on top of every service page: an icon per service, and a
/// blue pill that slides to the chosen one.
struct ServiceTabBar: View {
    @Binding var selection: ServiceTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ServiceTab.allCases) { tab in
                let active = tab == selection
                Button {
                    withAnimation(HomeStyle.morph) { selection = tab }
                } label: {
                    Image(systemName: tab.systemImage).font(.app(19))
                        .foregroundStyle(active ? .white : HomeStyle.ink)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .background { track }
    }

    private var track: some View {
        GeometryReader { bar in
            let all = ServiceTab.allCases
            let width = (bar.size.width - 8) / CGFloat(all.count)
            Capsule().fill(HomeStyle.wash)
            Capsule().fill(HomeStyle.sky)
                .frame(width: width)
                .padding(4)
                .offset(x: CGFloat(all.firstIndex(of: selection) ?? 0) * width)
        }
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
                .padding(.horizontal, Theme.Metric.gutter).padding(.top, 16).padding(.bottom, 24)
            }
        }
    }
}

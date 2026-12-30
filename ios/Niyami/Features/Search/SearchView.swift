//
//  SearchView.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct SearchView: View {
    @Bindable var vm: BookingViewModel
    @Binding var service: ServiceTab
    @Bindable private var tickets = TicketStore.shared
    @State private var sheet: ActiveSheet?
    @State private var selectedTicket: Ticket?

    enum ActiveSheet: Int, Identifiable { case origin, destination, passengers, date, returnDate; var id: Int { rawValue } }

    var body: some View {
        NavigationStack(path: $vm.path) {
            VStack(spacing: 10) {
                ServiceTabBar(selection: $service)
                    .padding(.horizontal, Theme.Metric.gutter)
                    .padding(.top, 8)
                switch vm.phase {
                case .loading: loading
                case .error(let message): errorView(message)
                default: searchForm
                }
            }
            .background(SeaBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: BookingViewModel.Route.self) { route in
                switch route {
                case .results: ResultsView(vm: vm)
                case .passengers: PassengerDetailsView(vm: vm)
                case .review: ReviewView(vm: vm)
                case .payment: CardPaymentView(vm: vm)
                case .confirmation: ConfirmationView(vm: vm)
                }
            }
        }
    }

    // MARK: - Form

    private var searchForm: some View {
        ZStack {
            SeaBackground()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    routeCard
                    optionTiles.padding(.top, -8)
                    searchButton
                    wallet
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.top, 8)
                .padding(.bottom, 104)
            }
        }
        .sheet(item: $sheet) { sheetContent($0) }
        .sheet(item: $selectedTicket) { TicketSheet(ticket: $0) }
        .alert("Search", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var routeCard: some View {
        ZStack {
            routeLines

            HStack(spacing: 0) {
                codeGroup("From", vm.originCode, align: .leading) { sheet = .origin }
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 108)
                codeGroup("From", vm.destinationCode, align: .trailing) { sheet = .destination }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Button {
                let o = vm.originCode; vm.originCode = vm.destinationCode; vm.destinationCode = o
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.app(15, .regular)).foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 18)
    }

    /// Gray flight path: a dashed arc with a solid line beneath, both fading out
    /// before they reach the letter tiles.
    private var routeLines: some View {
        ZStack {
            RouteArc()
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                .foregroundStyle(Theme.inkFaint)
            RouteArc()
                .stroke(lineWidth: 1.5)
                .foregroundStyle(Theme.inkFaint.opacity(0.7))
                .offset(y: 8)
        }
        .frame(width: 140, height: 22)
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.24),
                .init(color: .black, location: 0.76),
                .init(color: .clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing)
        )
    }

    private func codeGroup(_ label: String, _ code: String, align: HorizontalAlignment, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(alignment: align, spacing: 8) {
                Text(label).font(.app(13, .medium)).foregroundStyle(Theme.inkDim)
                letterTiles(code)
                let city = cityName(code)
                if !city.isEmpty {
                    Text(city).font(.app(14, .medium)).foregroundStyle(Theme.inkDim).lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// The airport's place name under the code: "Malé (MLE)" → "Malé",
    /// "Addu City (GAN)" → "Addu".
    private func cityName(_ code: String) -> String {
        guard !code.isEmpty else { return "" }
        var s = vm.airportName(code)
        if s == code { return "" }
        if let r = s.range(of: #"\s*\([^)]*\)\s*$"#, options: .regularExpression) { s.removeSubrange(r) }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix(" City") { s = String(s.dropLast(5)).trimmingCharacters(in: .whitespaces) }
        return s
    }

    private func letterTiles(_ code: String) -> some View {
        let chars = Array(code.uppercased().prefix(3))
        return HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Text(i < chars.count ? String(chars[i]) : "–")
                    .font(.app(22, .semibold))
                    .foregroundStyle(i < chars.count ? Theme.ink : Theme.inkFaint)
                    .frame(width: 30, height: 44)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.surface))
            }
        }
    }

    private var optionTiles: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) {
                        vm.tripType = vm.tripType == .round ? .oneWay : .round
                    }
                } label: {
                    tripTile
                }.buttonStyle(.plain)
                Button { sheet = .passengers } label: {
                    tile(icon: "person.2", value: "\(vm.passengers.total) \(vm.passengers.total == 1 ? "Person" : "People")")
                }.buttonStyle(.plain)
                // One-way shows the single date here; a return trip moves both
                // dates into the wide card below.
                if vm.tripType == .oneWay {
                    Button { sheet = .date } label: {
                        tile(icon: "calendar",
                             value: vm.departPicked ? Self.dateFmt.string(from: vm.departDate) : "Departure")
                    }
                    .buttonStyle(.plain)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            if vm.tripType == .round {
                dualDateCard
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.78), value: vm.tripType)
    }

    /// The trip-type toggle: the arrows rotate, and the label slides — the old
    /// word drops away while the new one comes in from the other side.
    private var tripTile: some View {
        let isReturn = vm.tripType == .round
        return VStack(spacing: 10) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.app(19, .light))
                .foregroundStyle(Theme.inkDim)
                .rotationEffect(.degrees(isReturn ? 180 : 0))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.surfaceHi))
            ZStack {
                Text(isReturn ? "Return" : "One way")
                    .font(.app(14, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    .id(isReturn)
                    .transition(.asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity),
                        removal: .move(edge: .bottom).combined(with: .opacity)))
            }
            .frame(height: 18)
            .clipped()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(ConcaveCard(cornerRadius: 16).fill(Theme.surface))
    }

    /// Return trip: both dates in one full-width card, same shape as the tiles.
    private var dualDateCard: some View {
        HStack(spacing: 0) {
            dateHalf(value: vm.departPicked ? Self.dateFmt.string(from: vm.departDate) : "Departure") { sheet = .date }
            Rectangle().fill(Theme.line).frame(width: 1, height: 52)
            dateHalf(value: vm.returnPicked ? Self.dateFmt.string(from: vm.returnDate) : "Return") { sheet = .returnDate }
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(ConcaveCard(cornerRadius: 16).fill(Theme.surface))
    }

    private func dateHalf(value: String, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 10) {
                Image(systemName: "calendar")
                    .font(.app(19, .light)).foregroundStyle(Theme.inkDim)
                    .frame(width: 44, height: 44).background(Circle().fill(Theme.surfaceHi))
                Text(value).font(.app(14, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }.buttonStyle(.plain)
    }

    private func tile(icon: String, value: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.app(19, .light))
                .foregroundStyle(Theme.inkDim)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.surfaceHi))
            Text(value).font(.app(14, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(ConcaveCard(cornerRadius: 16).fill(Theme.surface))
    }

    private var searchButton: some View {
        Button { vm.startSearch() } label: {
            if vm.phase == .searching { ProgressView().tint(.white) }
            else { Text("Search Flights") }
        }
        .buttonStyle(BeaconButtonStyle(enabled: canSearch))
        .disabled(!canSearch)
    }

    private var wallet: some View {
        WalletStack(tickets: tickets.tickets.sorted { $0.date < $1.date }) { selectedTicket = $0 }
            .padding(.top, 12)   // ~28 below the Search button (16 stack spacing + 12)
    }

    private var canSearch: Bool {
        vm.phase != .searching && !vm.originCode.isEmpty && !vm.destinationCode.isEmpty
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(_ which: ActiveSheet) -> some View {
        switch which {
        case .origin: AirportSheet(title: "From", options: vm.origins) { vm.originCode = $0; sheet = nil }
        case .destination: AirportSheet(title: "To", options: vm.destinations) { vm.destinationCode = $0; sheet = nil }
        case .passengers: PassengersSheet(passengers: $vm.passengers, nationality: $vm.nationality) { sheet = nil }
        case .date:
            DateSheet(date: $vm.departDate, title: "Departure") {
                vm.departPicked = true
                // Default the return to the departure date, unless the traveller
                // has already picked a return themselves.
                if !vm.returnManual { vm.returnDate = vm.departDate; vm.returnPicked = true }
                sheet = nil
            }
        case .returnDate:
            DateSheet(date: $vm.returnDate, title: "Return") {
                vm.returnPicked = true; vm.returnManual = true; sheet = nil
            }
        }
    }

    // MARK: - States

    private var loading: some View {
        VStack(spacing: 12) {
            ProgressView().tint(Theme.accent)
            Text("Connecting to Maldivian…").foregroundStyle(Theme.inkDim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(SeaBackground())
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(Theme.accent)
            Text(message).multilineTextAlignment(.center).foregroundStyle(Theme.inkDim)
            Button("Try again") { Task { await vm.bootstrap() } }.buttonStyle(BeaconButtonStyle()).fixedSize()
        }
        .padding(Theme.Metric.gutter).frame(maxWidth: .infinity, maxHeight: .infinity).background(SeaBackground())
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d-M-yy"; return f
    }()
}

// MARK: - Wallet (stacked tickets in a dipped-top billfold)

/// The wallet front: a rounded rect whose flat top dips smoothly at the centre.
/// Corners and the dip are fixed-size; only the flat parts stretch with width.
struct WalletShape: Shape {
    var corner: CGFloat = 33
    var dipHalf: CGFloat = 45
    var dipDepth: CGFloat = 15.7

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, cx = rect.midX
        let k = corner * 0.45           // cubic handle for the corner, from the reference
        var p = Path()
        p.move(to: CGPoint(x: 0, y: corner))
        p.addCurve(to: CGPoint(x: corner, y: 0), control1: CGPoint(x: 0, y: k), control2: CGPoint(x: k, y: 0))
        p.addLine(to: CGPoint(x: cx - dipHalf, y: 0))
        p.addCurve(to: CGPoint(x: cx, y: dipDepth),
                   control1: CGPoint(x: cx - dipHalf + 16, y: 0),
                   control2: CGPoint(x: cx - 17, y: dipDepth))
        p.addCurve(to: CGPoint(x: cx + dipHalf, y: 0),
                   control1: CGPoint(x: cx + 17, y: dipDepth),
                   control2: CGPoint(x: cx + dipHalf - 16, y: 0))
        p.addLine(to: CGPoint(x: w - corner, y: 0))
        p.addCurve(to: CGPoint(x: w, y: corner), control1: CGPoint(x: w - k, y: 0), control2: CGPoint(x: w, y: k))
        p.addLine(to: CGPoint(x: w, y: h - corner))
        p.addCurve(to: CGPoint(x: w - corner, y: h), control1: CGPoint(x: w, y: h - k), control2: CGPoint(x: w - k, y: h))
        p.addLine(to: CGPoint(x: corner, y: h))
        p.addCurve(to: CGPoint(x: 0, y: h - corner), control1: CGPoint(x: k, y: h), control2: CGPoint(x: 0, y: h - k))
        p.closeSubpath()
        return p
    }
}

/// The whole wallet graphic: tickets behind, two light-blue layers, the front,
/// and stitching. States: 0, 1, or up to 3 tickets (soonest in front).
struct WalletStack: View {
    let tickets: [Ticket]
    let onTap: (Ticket) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let frontH: CGFloat = 211
    private let ticketAbove: CGFloat = 91     // front ticket's top above the wallet front
    private let step: CGFloat = 11            // each ticket behind sits this much higher
    private let lightRaise: CGFloat = 15.4
    private let midRaise: CGFloat = 7.7

    private var shown: [Ticket] { Array(tickets.prefix(3)) }
    private var peak: CGFloat {
        shown.isEmpty ? lightRaise : ticketAbove + step * CGFloat(shown.count - 1)
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Tickets — backmost (highest, narrowest) drawn first.
            ForEach(Array(shown.enumerated()).reversed(), id: \.element.id) { i, t in
                TicketFace(ticket: t, showsContent: i == 0)
                    .frame(width: 306 * (1 - 0.05 * CGFloat(i)))
                    .offset(y: peak - (ticketAbove + step * CGFloat(i)))
            }
            // Light layer
            WalletShape().fill(Color(hex: 0xC0E9FF))
                .frame(height: frontH).padding(.horizontal, 15)
                .offset(y: peak - lightRaise)
            // Middle layer
            WalletShape().fill(Color(hex: 0x8FCDF3))
                .frame(height: frontH).padding(.horizontal, 7.5)
                .offset(y: peak - midRaise)
            // Front
            WalletShape()
                .fill(LinearGradient(colors: [Color(hex: 0x0F5C9C), Color(hex: 0x0D4B7E), Color(hex: 0x0C3663)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(height: frontH)
                .shadow(color: Color(hex: 0x0C3663).opacity(0.25), radius: 14, y: 6)
                .offset(y: peak)
            // Stitching — follows the outline, inset 8.
            WalletShape(corner: 25)
                .stroke(Color(hex: 0x6FB0DC).opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .frame(height: frontH).padding(8)
                .offset(y: peak)
        }
        .frame(maxWidth: .infinity)
        .frame(height: peak + frontH, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture { if let t = shown.first { onTap(t) } }
        .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.82), value: tickets.count)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(shown.isEmpty ? [] : .isButton)
        .accessibilityLabel(shown.isEmpty ? "Your wallet is empty"
                            : "\(shown.count) ticket\(shown.count == 1 ? "" : "s") in your wallet")
    }
}

/// A white ticket. The front one shows its details; the rest only peek at the top.
private struct TicketFace: View {
    let ticket: Ticket
    let showsContent: Bool

    var body: some View {
        VStack(spacing: 0) {
            if showsContent {
                VStack(spacing: 7) {
                    HStack(spacing: 8) {
                        Text(ticket.origin).font(.app(24, .semibold)).foregroundStyle(Theme.ink)
                        dash
                        Image(systemName: "airplane").font(.app(13)).foregroundStyle(Color(hex: 0x1273B8))
                        dash
                        Text(ticket.destination).font(.app(24, .semibold)).foregroundStyle(Theme.ink)
                    }
                    HStack {
                        Text(ticket.cityFrom).font(.app(12)).foregroundStyle(Color(hex: 0x6D717C))
                        Spacer()
                        Text(ticket.dateText).font(.app(12)).foregroundStyle(Color(hex: 0x6D717C))
                        Spacer()
                        Text(ticket.cityTo).font(.app(12)).foregroundStyle(Color(hex: 0x6D717C))
                    }
                    WalletDash().stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])).frame(height: 1)
                }
                .padding(.horizontal, 16).padding(.top, 14)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 150)
        .frame(maxWidth: .infinity)
        .background(ConcaveCard(cornerRadius: 12).fill(.white))
    }

    private var dash: some View {
        WalletDash().stroke(Color(hex: 0x9FD0EF), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .frame(height: 1).frame(maxWidth: .infinity)
    }
}

// MARK: - Wallet ticket card

private struct WalletCard: View {
    let ticket: Ticket
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "airplane.departure").font(.app(13, .semibold))
                            Text(ticket.airline).font(.app(13, .semibold))
                        }
                        Spacer()
                        Text("ACTIVE").font(.app(9, .bold)).tracking(0.5)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Capsule().fill(.white.opacity(0.22)))
                    }
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ticket.origin).font(.app(30, .bold))
                            Text(ticket.cityFrom).font(.app(11, .medium)).foregroundStyle(.white.opacity(0.8))
                        }
                        Spacer(minLength: 10)
                        ZStack {
                            WalletDash().stroke(style: .init(lineWidth: 1, dash: [4, 4]))
                                .foregroundStyle(.white.opacity(0.45)).frame(height: 1)
                            Image(systemName: "airplane").font(.app(13)).foregroundStyle(.white)
                        }
                        .frame(width: 58)
                        Spacer(minLength: 10)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(ticket.destination).font(.app(30, .bold))
                            Text(ticket.cityTo).font(.app(11, .medium)).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }
                .padding(18)

                notchRow

                HStack {
                    field("Date", ticket.dateText)
                    Spacer()
                    field("Booking", ticket.reference, align: .trailing)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
            }
            .foregroundStyle(.white)
            .frame(width: 300, alignment: .leading)
            .background(LinearGradient(colors: [Theme.accentSoft1, Theme.accentSoft2],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var notchRow: some View {
        ZStack {
            WalletDash().stroke(style: .init(lineWidth: 1.5, dash: [5, 5]))
                .foregroundStyle(.white.opacity(0.5)).frame(height: 1)
                .padding(.horizontal, 16)
            HStack {
                Circle().fill(Theme.canvas).frame(width: 18, height: 18).offset(x: -9)
                Spacer()
                Circle().fill(Theme.canvas).frame(width: 18, height: 18).offset(x: 9)
            }
        }
        .frame(height: 18)
    }

    private func field(_ label: String, _ value: String, align: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: align, spacing: 2) {
            Text(label).font(.app(9, .medium)).foregroundStyle(.white.opacity(0.7)).tracking(0.3)
            Text(value).font(.app(13, .semibold))
        }
    }
}

/// A horizontal line, for the wallet card's dashed perforation.
private struct WalletDash: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

// MARK: - Ticket detail sheet

private struct TicketSheet: View {
    let ticket: Ticket
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            SeaBackground()
            VStack(spacing: 20) {
                WalletCard(ticket: ticket) {}
                    .frame(maxWidth: .infinity)
                    .disabled(true)
                VStack(spacing: 12) {
                    detailRow("Passenger fare", ticket.priceText)
                    Divider()
                    detailRow("Booking reference", ticket.reference)
                    Divider()
                    detailRow("Date", ticket.dateText)
                }
                .padding(18)
                .cardStyle()
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(BeaconButtonStyle())
            }
            .padding(Theme.Metric.gutter)
            .padding(.top, 24)
        }
        .presentationDetents([.medium, .large])
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.niyamiBody).foregroundStyle(Theme.inkDim)
            Spacer()
            Text(value).font(.app(16, .semibold)).foregroundStyle(Theme.ink)
        }
    }
}

/// A rounded rectangle whose four corners are scooped INWARD (concave) — a bite
/// taken out of each corner. Each corner is a quarter-circle of `cornerRadius`
/// centred on the corner vertex, bulging toward the card's interior.
struct ConcaveCard: Shape {
    var cornerRadius: CGFloat = 16

    func path(in rect: CGRect) -> Path {
        let r = min(cornerRadius, min(rect.width, rect.height) / 2)
        let minX = rect.minX, minY = rect.minY, maxX = rect.maxX, maxY = rect.maxY
        var p = Path()

        // Top edge (between the two top scoops)
        p.move(to: CGPoint(x: minX + r, y: minY))
        p.addLine(to: CGPoint(x: maxX - r, y: minY))
        // Top-right scoop (centre = top-right corner)
        p.addArc(center: CGPoint(x: maxX, y: minY), radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        // Right edge
        p.addLine(to: CGPoint(x: maxX, y: maxY - r))
        // Bottom-right scoop
        p.addArc(center: CGPoint(x: maxX, y: maxY), radius: r,
                 startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
        // Bottom edge
        p.addLine(to: CGPoint(x: minX + r, y: maxY))
        // Bottom-left scoop
        p.addArc(center: CGPoint(x: minX, y: maxY), radius: r,
                 startAngle: .degrees(0), endAngle: .degrees(270), clockwise: true)
        // Left edge
        p.addLine(to: CGPoint(x: minX, y: minY + r))
        // Top-left scoop
        p.addArc(center: CGPoint(x: minX, y: minY), radius: r,
                 startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// A gentle dashed flight-path arc from the left code group to the right,
/// humping up through the middle (behind the swap button).
private struct RouteArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                       control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.4))
        return p
    }
}

// MARK: - Airport picker sheet

private struct AirportSheet: View {
    let title: String
    let options: [Airport]
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [Airport] {
        guard !query.isEmpty else { return options }
        let q = query.lowercased()
        return options.filter { $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { airport in
                Button { onPick(airport.code) } label: {
                    HStack(spacing: 14) {
                        Text(airport.code).font(.app(15, .bold)).foregroundStyle(Theme.ink)
                            .frame(width: 44, alignment: .leading)
                        Text(airport.name).foregroundStyle(Theme.ink)
                        Spacer()
                    }
                }
            }
            .searchable(text: $query, prompt: "Search airports")
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

// MARK: - Passengers sheet

private struct PassengersSheet: View {
    @Binding var passengers: PassengerCounts
    @Binding var nationality: String
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Travellers") {
                    stepper("Adults", value: $passengers.adults, range: 1...9)
                    stepper("Children", value: $passengers.children, range: 0...8)
                    stepper("Infants", value: $passengers.infants, range: 0...passengers.adults)
                }
                Section("Nationality") {
                    TextField("ISO code (e.g. MV)", text: $nationality)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                }
            }
            .navigationTitle("Travellers").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }

    private func stepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack { Text(title); Spacer(); Text("\(value.wrappedValue)").foregroundStyle(.secondary) }
        }
    }
}

// MARK: - Date sheet

private struct DateSheet: View {
    @Binding var date: Date
    var title: String = "Date"
    let done: () -> Void

    var body: some View {
        NavigationStack {
            DatePicker(title, selection: $date, in: Date()..., displayedComponents: .date)
                .datePickerStyle(.graphical).padding()
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { done() } } }
        }
        .presentationDetents([.medium])
    }
}

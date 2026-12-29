//
//  SearchView.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct SearchView: View {
    @Bindable var vm: BookingViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: ActiveSheet?

    enum ActiveSheet: Int, Identifiable { case origin, destination, passengers, date; var id: Int { rawValue } }

    var body: some View {
        NavigationStack(path: $vm.path) {
            Group {
                switch vm.phase {
                case .loading: loading
                case .error(let message): errorView(message)
                default: searchForm
                }
            }
            .navigationTitle("Book a flight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.left") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { Task { await vm.resetBrowser() } } label: {
                            Label("Reset browser (clear cookies)", systemImage: "arrow.clockwise")
                        }
                        if BookingViewModel.nativeExperimentEnabled {
                            Button { Task { await vm.runNativeProbe() } } label: {
                                Label("Run native probe (experiment)", systemImage: "flask")
                            }
                            Toggle(isOn: $vm.useNativeEngine) {
                                Label("Native engine (fare + passenger)", systemImage: "bolt")
                            }
                        }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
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
                VStack(alignment: .leading, spacing: 22) {
                    serviceTabs
                    routeCard
                    optionTiles
                    searchButton
                    specialOffers
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .sheet(item: $sheet) { sheetContent($0) }
        .alert("Search", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var serviceTabs: some View {
        HStack(spacing: 10) {
            ForEach(TravelService.all) { s in
                let active = s.status == .live
                HStack(spacing: 8) {
                    Image(systemName: s.systemImage).font(.system(size: 15, weight: .semibold))
                    Text(s.name).font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(active ? Theme.ink : Theme.inkFaint)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(
                    Capsule().fill(active ? Theme.surface : .clear)
                        .overlay(Capsule().strokeBorder(active ? Theme.line : .clear, lineWidth: 1))
                )
            }
            Spacer()
        }
    }

    private var routeCard: some View {
        ZStack {
            // Dashed flight-path arc sweeping across the gap behind the swap.
            RouteArc()
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                .foregroundStyle(Theme.accent.opacity(0.45))
                .frame(height: 30)
                .padding(.horizontal, 64)
                .offset(y: -1)

            HStack(spacing: 0) {
                codeGroup("From", vm.originCode, align: .leading) { sheet = .origin }
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 64)
                codeGroup("From", vm.destinationCode, align: .trailing) { sheet = .destination }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Button {
                let o = vm.originCode; vm.originCode = vm.destinationCode; vm.destinationCode = o
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 15, weight: .regular)).foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.accent))
            }
            .buttonStyle(.plain)
            .offset(y: -2)
        }
        .padding(.vertical, 22)
    }

    private func codeGroup(_ label: String, _ code: String, align: HorizontalAlignment, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(alignment: align, spacing: 8) {
                Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkDim)
                letterTiles(code)
                Text(cityName(code))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkDim).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }

    /// Full city name only — drop any trailing "(CODE)" the catalog includes.
    private func cityName(_ code: String) -> String {
        guard !code.isEmpty else { return "Choose" }
        let full = vm.airportName(code)
        if let paren = full.firstIndex(of: "(") {
            return String(full[..<paren]).trimmingCharacters(in: .whitespaces)
        }
        return full
    }

    private func letterTiles(_ code: String) -> some View {
        let chars = Array(code.uppercased().prefix(3))
        return HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Text(i < chars.count ? String(chars[i]) : "–")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(i < chars.count ? Theme.ink : Theme.inkFaint)
                    .frame(width: 30, height: 44)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.surface))
            }
        }
    }

    private var optionTiles: some View {
        HStack(spacing: 12) {
            Button {
                vm.tripType = vm.tripType == .round ? .oneWay : .round
            } label: {
                tile(icon: "arrow.left.arrow.right", value: vm.tripType == .round ? "Return" : "One way")
            }.buttonStyle(.plain)
            Button { sheet = .passengers } label: {
                tile(icon: "person.2", value: "\(vm.passengers.total) People")
            }.buttonStyle(.plain)
            Button { sheet = .date } label: {
                tile(icon: "calendar", value: Self.dateFmt.string(from: vm.departDate))
            }.buttonStyle(.plain)
        }
        .padding(.bottom, 22)
    }

    private func tile(icon: String, value: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .light))
                .foregroundStyle(Theme.inkDim)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.surfaceHi))
            Text(value).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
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

    private var specialOffers: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Special offers").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                Spacer()
                Text("See all").font(.niyamiCaption).foregroundStyle(Theme.accent)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Self.routes, id: \.to) { r in
                        OfferCard(route: r) { vm.originCode = r.from; vm.destinationCode = r.to; vm.startSearch() }
                    }
                }
            }
            .scrollClipDisabled()
        }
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
        case .date: DateSheet(date: $vm.departDate) { sheet = nil }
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
        let f = DateFormatter(); f.dateFormat = "d MMM yyyy"; return f
    }()

    private static let routes: [(from: String, to: String, price: String)] = [
        ("MLE", "GAN", "1,290"), ("MLE", "HAQ", "1,150"), ("MLE", "FVM", "1,420"),
    ]
}

// MARK: - Special offer card

private struct OfferCard: View {
    let route: (from: String, to: String, price: String)
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color(hex: 0x6FA8FF), Color(hex: 0x4B57D6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "airplane")
                    .font(.system(size: 64, weight: .regular))
                    .foregroundStyle(.white.opacity(0.14))
                    .rotationEffect(.degrees(-20))
                    .offset(x: 120, y: -20)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text(route.from).font(.system(size: 22, weight: .heavy))
                        Image(systemName: "airplane").font(.system(size: 13))
                        Text(route.to).font(.system(size: 22, weight: .heavy))
                    }
                    .foregroundStyle(.white)
                    Text("from MVR \(route.price)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(.white.opacity(0.22)))
                }
                .padding(18)
            }
            .frame(width: 280, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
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
                        Text(airport.code).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.ink)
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
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker("Depart", selection: $date, in: Date()..., displayedComponents: .date)
                .datePickerStyle(.graphical).padding()
                .navigationTitle("Depart").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

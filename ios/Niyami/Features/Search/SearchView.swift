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
                    Button { dismiss() } label: { Label("Home", systemImage: "chevron.left") }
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
                    } label: { Image(systemName: "ellipsis.circle") }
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

    // MARK: - Search form

    private var searchForm: some View {
        ZStack {
            SeaBackground()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Find a flight")
                        .font(.niyamiDisplay)
                        .foregroundStyle(Theme.ink)
                    routeCard
                    optionTiles
                    popularRoutes
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .safeAreaInset(edge: .bottom) { searchBar }
        .sheet(item: $sheet) { which in sheetContent(which) }
        .alert("Search", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var routeCard: some View {
        HStack(alignment: .top, spacing: 10) {
            endpoint(label: "From", code: vm.originCode, align: .leading) { sheet = .origin }
            swapButton
            endpoint(label: "To", code: vm.destinationCode, align: .trailing) { sheet = .destination }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
    }

    private func endpoint(label: String, code: String, align: HorizontalAlignment, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(alignment: align, spacing: 8) {
                Text(label).font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                letterBoxes(code)
                Text(code.isEmpty ? "Choose" : vm.airportName(code))
                    .font(.niyamiCaption)
                    .foregroundStyle(Theme.inkDim)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: align == .leading ? .leading : .trailing)
        }
        .buttonStyle(.plain)
    }

    private func letterBoxes(_ code: String) -> some View {
        let chars = Array(code.uppercased().prefix(3))
        return HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Text(i < chars.count ? String(chars[i]) : "–")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(i < chars.count ? Theme.ink : Theme.inkFaint)
                    .frame(width: 38, height: 46)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.surfaceHi))
            }
        }
    }

    private var swapButton: some View {
        Button {
            let o = vm.originCode; vm.originCode = vm.destinationCode; vm.destinationCode = o
        } label: {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.coral))
        }
        .buttonStyle(.plain)
        .padding(.top, 26)
    }

    private var optionTiles: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(TripType.allCases) { t in
                    Button(t.rawValue) { vm.tripType = t }
                }
            } label: {
                tile(icon: "arrow.left.arrow.right", value: vm.tripType == .round ? "Return" : "One way")
            }

            Button { sheet = .passengers } label: {
                tile(icon: "person.2.fill", value: "\(vm.passengers.total) pax")
            }
            .buttonStyle(.plain)

            Button { sheet = .date } label: {
                tile(icon: "calendar", value: Self.dateFmt.string(from: vm.departDate))
            }
            .buttonStyle(.plain)
        }
    }

    private func tile(icon: String, value: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.coral)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    private var popularRoutes: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Popular routes")
                .font(.niyamiSerif(20, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.top, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Self.routes, id: \.to) { r in
                        Button {
                            vm.originCode = r.from; vm.destinationCode = r.to
                            vm.startSearch()
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Text(r.from).font(.system(size: 17, weight: .bold))
                                    Image(systemName: "airplane").font(.system(size: 12)).foregroundStyle(Theme.inkFaint)
                                    Text(r.to).font(.system(size: 17, weight: .bold))
                                }
                                .foregroundStyle(Theme.ink)
                                Text("from MVR \(r.price)").font(.niyamiCaption).foregroundStyle(Theme.coral)
                            }
                            .padding(16)
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private var searchBar: some View {
        Button { vm.startSearch() } label: {
            if vm.phase == .searching {
                ProgressView().tint(.white)
            } else {
                Label("Search flights", systemImage: "magnifyingglass")
            }
        }
        .buttonStyle(BeaconButtonStyle(enabled: canSearch))
        .disabled(!canSearch)
        .padding(.horizontal, Theme.Metric.gutter)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private var canSearch: Bool {
        vm.phase != .searching && !vm.originCode.isEmpty && !vm.destinationCode.isEmpty
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(_ which: ActiveSheet) -> some View {
        switch which {
        case .origin:
            AirportSheet(title: "From", options: vm.origins) { vm.originCode = $0; sheet = nil }
        case .destination:
            AirportSheet(title: "To", options: vm.destinations) { vm.destinationCode = $0; sheet = nil }
        case .passengers:
            PassengersSheet(passengers: $vm.passengers, nationality: $vm.nationality) { sheet = nil }
        case .date:
            DateSheet(date: $vm.departDate) { sheet = nil }
        }
    }

    // MARK: - States

    private var loading: some View {
        VStack(spacing: 12) {
            ProgressView().tint(Theme.coral)
            Text("Connecting to Maldivian…").foregroundStyle(Theme.inkDim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SeaBackground())
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(Theme.coral)
            Text(message).multilineTextAlignment(.center).foregroundStyle(Theme.inkDim)
            Button("Try again") { Task { await vm.bootstrap() } }
                .buttonStyle(BeaconButtonStyle()).fixedSize()
        }
        .padding(Theme.Metric.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SeaBackground())
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d MMM"; return f
    }()

    private static let routes: [(from: String, to: String, price: String)] = [
        ("MLE", "GAN", "1,290"), ("MLE", "HAQ", "1,150"),
        ("MLE", "FVM", "1,420"), ("MLE", "KDO", "990"),
    ]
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
                        Text(airport.code)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 44, alignment: .leading)
                        Text(airport.name).foregroundStyle(Theme.ink)
                        Spacer()
                    }
                }
            }
            .searchable(text: $query, prompt: "Search airports")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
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
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
            }
            .navigationTitle("Travellers")
            .navigationBarTitleDisplayMode(.inline)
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
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle("Depart")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

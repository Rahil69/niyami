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
    @State private var sheet: ActiveSheet?
    @Environment(\.formShift) private var formShift
    /// Follows `formShift` a step behind, which is when RTL's form starts to move too.
    @State private var shift: CGFloat = 0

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
            .background(HomeStyle.page.ignoresSafeArea())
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
            HomeStyle.page.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: HomeStyle.gap) {
                    routeCard
                    fields
                    searchButton.padding(.top, 4)
                    ActiveTickets().padding(.top, 14)
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.top, 10)
                .padding(.bottom, 104)
                .offset(y: shift)
                .onChange(of: formShift, initial: true) { withAnimation(HomeStyle.morph) { shift = formShift } }
            }
        }
        .sheet(item: $sheet) { sheetContent($0) }
        .alert("Search", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var routeCard: some View {
        RouteCard(
            from: .init(label: "From", code: vm.originCode, name: vm.cityName(vm.originCode)),
            to: .init(label: "To", code: vm.destinationCode, name: vm.cityName(vm.destinationCode)),
            onFrom: { sheet = .origin },
            onTo: { sheet = .destination },
            onSwap: { let o = vm.originCode; vm.originCode = vm.destinationCode; vm.destinationCode = o }
        )
    }

    /// Trip type and passengers, then one date or two.
    private var fields: some View {
        VStack(spacing: HomeStyle.gap) {
            HStack(spacing: HomeStyle.gap) {
                HomeField(label: "Trip", icon: "arrow.left.arrow.right",
                          value: vm.tripType == .round ? "Return" : "One way", isTurned: vm.tripType == .round) {
                    vm.tripType = vm.tripType == .round ? .oneWay : .round
                }
                HomeField(label: "Passengers", icon: "person.2",
                          value: "\(vm.passengers.total) \(vm.passengers.total == 1 ? "Person" : "People")") { sheet = .passengers }
            }
            HStack(spacing: HomeStyle.gap) {
                HomeField(label: "Departing on", icon: "calendar",
                          value: vm.departPicked ? Self.dateFmt.string(from: vm.departDate) : "Select date",
                          showsArrow: vm.tripType == .oneWay) { sheet = .date }
                if vm.tripType == .round {
                    HomeField(label: "Returning on", icon: "calendar",
                              value: vm.returnPicked ? Self.dateFmt.string(from: vm.returnDate) : "Select date") { sheet = .returnDate }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: vm.tripType)
    }

    private var searchButton: some View {
        Button { vm.startSearch() } label: {
            if vm.phase == .searching { ProgressView().tint(.white) }
            else { Text("Search Flights") }
        }
        .buttonStyle(HomeButtonStyle(enabled: canSearch))
        .disabled(!canSearch)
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
            ProgressView().tint(HomeStyle.ink)
            Text("Connecting to Maldivian…").foregroundStyle(Theme.inkDim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(HomeStyle.page.ignoresSafeArea())
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(HomeStyle.sky)
            Text(message).multilineTextAlignment(.center).foregroundStyle(Theme.inkDim)
            Button("Try again") { Task { await vm.bootstrap() } }.buttonStyle(HomeButtonStyle()).frame(width: 180)
        }
        .padding(Theme.Metric.gutter).frame(maxWidth: .infinity, maxHeight: .infinity).background(HomeStyle.page.ignoresSafeArea())
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d MMM yyyy"; return f
    }()
}

// MARK: - Flight ticket

private struct FlightTicketCard: View {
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
                        Text(ticket.isOver ? "PAST" : "ACTIVE").font(.app(9, .bold)).tracking(0.5)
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
                            TicketDash().stroke(style: .init(lineWidth: 1, dash: [4, 4]))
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
            TicketDash().stroke(style: .init(lineWidth: 1.5, dash: [5, 5]))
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

/// A horizontal line, for the ticket's dashed perforation.
private struct TicketDash: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

// MARK: - Ticket detail sheet

struct TicketSheet: View {
    let ticket: Ticket
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if ticket.rtl == nil { flight } else {
            ScrollView(showsIndicators: false) {
                RtlTicketCodes(id: ticket.id).padding(Theme.Metric.gutter).padding(.top, 16)
            }
            .background(HomeStyle.page.ignoresSafeArea())
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private var flight: some View {
        ZStack {
            SeaBackground()
            VStack(spacing: 20) {
                FlightTicketCard(ticket: ticket) {}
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

struct DateSheet: View {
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

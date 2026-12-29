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

    var body: some View {
        NavigationStack(path: $vm.path) {
            Group {
                switch vm.phase {
                case .loading: loading
                case .error(let message): errorView(message)
                default: form
                }
            }
            .navigationTitle("Book a flight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Home", systemImage: "chevron.left")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task { await vm.resetBrowser() }
                        } label: {
                            Label("Reset browser (clear cookies)", systemImage: "arrow.clockwise")
                        }
                        if BookingViewModel.nativeExperimentEnabled {
                            Button {
                                Task { await vm.runNativeProbe() }
                            } label: {
                                Label("Run native probe (experiment)", systemImage: "flask")
                            }
                            Toggle(isOn: $vm.useNativeEngine) {
                                Label("Native engine (fare + passenger)", systemImage: "bolt")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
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

    private var loading: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Connecting to Maldivian…").foregroundStyle(.secondary)
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(.orange)
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Retry") { Task { await vm.bootstrap() } }.buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private var form: some View {
        Form {
            Section {
                Picker("Trip", selection: $vm.tripType) {
                    ForEach(TripType.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Route") {
                airportPicker("From", selection: $vm.originCode, options: vm.origins)
                airportPicker("To", selection: $vm.destinationCode, options: vm.destinations)
            }

            Section("Dates") {
                DatePicker("Depart", selection: $vm.departDate, in: Date()..., displayedComponents: .date)
                if vm.tripType == .round {
                    DatePicker("Return", selection: $vm.returnDate, in: vm.departDate..., displayedComponents: .date)
                }
            }

            Section("Passengers") {
                stepper("Adults", value: $vm.passengers.adults, range: 1...9)
                stepper("Children", value: $vm.passengers.children, range: 0...8)
                stepper("Infants", value: $vm.passengers.infants, range: 0...vm.passengers.adults)
            }

            Section("Nationality") {
                TextField("ISO code (e.g. MV)", text: $vm.nationality)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
            }

            Section {
                Button {
                    vm.startSearch()
                } label: {
                    HStack {
                        Spacer()
                        if vm.phase == .searching {
                            ProgressView().tint(.white)
                        } else {
                            Label("Search flights", systemImage: "magnifyingglass")
                        }
                        Spacer()
                    }
                }
                .disabled(vm.phase == .searching || vm.originCode.isEmpty || vm.destinationCode.isEmpty)
            }
            .listRowBackground(Color.accentColor)
            .foregroundStyle(.white)
        }
        .alert("Search", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private func airportPicker(_ title: LocalizedStringKey, selection: Binding<String>, options: [Airport]) -> some View {
        Picker(title, selection: selection) {
            ForEach(options) { Text($0.name).tag($0.code) }
        }
    }

    private func stepper(_ title: LocalizedStringKey, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value.wrappedValue)").foregroundStyle(.secondary)
            }
        }
    }
}

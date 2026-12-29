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
            ProgressView().tint(Theme.chart)
            Text("Charting a course to Maldivian…").foregroundStyle(Theme.inkDim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SeaBackground())
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(Theme.beacon)
            Text(message).multilineTextAlignment(.center).foregroundStyle(Theme.inkDim)
            Button("Try again") { Task { await vm.bootstrap() } }
                .buttonStyle(BeaconButtonStyle())
                .fixedSize()
        }
        .padding(Theme.Metric.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SeaBackground())
    }

    private var form: some View {
        Form {
            Section {
                Picker("Trip", selection: $vm.tripType) {
                    ForEach(TripType.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Theme.surface)

            Section {
                airportPicker("From", selection: $vm.originCode, options: vm.origins)
                airportPicker("To", selection: $vm.destinationCode, options: vm.destinations)
            } header: { sectionHeader("Route") }
            .listRowBackground(Theme.surface)

            Section {
                DatePicker("Depart", selection: $vm.departDate, in: Date()..., displayedComponents: .date)
                if vm.tripType == .round {
                    DatePicker("Return", selection: $vm.returnDate, in: vm.departDate..., displayedComponents: .date)
                }
            } header: { sectionHeader("Dates") }
            .listRowBackground(Theme.surface)

            Section {
                stepper("Adults", value: $vm.passengers.adults, range: 1...9)
                stepper("Children", value: $vm.passengers.children, range: 0...8)
                stepper("Infants", value: $vm.passengers.infants, range: 0...vm.passengers.adults)
            } header: { sectionHeader("Passengers") }
            .listRowBackground(Theme.surface)

            Section {
                TextField("ISO code (e.g. MV)", text: $vm.nationality)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
            } header: { sectionHeader("Nationality") }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(SeaBackground())
        .safeAreaInset(edge: .bottom) { searchBar }
        .alert("Search", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var searchBar: some View {
        Button { vm.startSearch() } label: {
            if vm.phase == .searching {
                ProgressView().tint(Theme.seaDeep)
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

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.niyamiCaption)
            .foregroundStyle(Theme.inkDim)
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

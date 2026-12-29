//
//  PassengerDetailsView.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct PassengerDetailsView: View {
    @Bindable var vm: BookingViewModel
    @Bindable private var store = PassengerStore.shared
    @State private var showManage = false

    var body: some View {
        Form {
            ForEach($vm.travellers) { $traveller in
                Section {
                    Picker("Title", selection: $traveller.title) {
                        ForEach(TravellerInput.titles, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("First name", text: $traveller.firstName)
                        .textContentType(.givenName)
                    hint("Use Latin letters.", show: !traveller.firstName.isEmpty && !traveller.firstNameValid)
                    TextField("Last name", text: $traveller.lastName)
                        .textContentType(.familyName)
                    hint("Use Latin letters.", show: !traveller.lastName.isEmpty && !traveller.lastNameValid)
                    isoField("Nationality", text: $traveller.nationality)
                    hint("2-letter country code, e.g. MV.", show: !traveller.nationality.isEmpty && !traveller.nationalityValid)
                    if traveller.needsBirthDate {
                        DatePicker("Date of birth", selection: $traveller.dateOfBirth,
                                   in: ...Date(), displayedComponents: .date)
                    }

                    Picker("Gender", selection: $traveller.gender) {
                        Text("Male").tag("M"); Text("Female").tag("F")
                    }
                    Picker("Document", selection: $traveller.docType) {
                        Text("Passport").tag("P"); Text("ID card").tag("I")
                    }
                    TextField("Document number", text: $traveller.docNumber)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                    hint("At least 4 letters or digits.", show: !traveller.docNumber.isEmpty && !traveller.docNumberValid)
                    isoField("Issuing country", text: $traveller.issuingCountry)
                    hint("2-letter country code, e.g. MV.", show: !traveller.issuingCountry.isEmpty && !traveller.issuingCountryValid)
                    DatePicker("Expiry", selection: $traveller.expiry,
                               in: Date()..., displayedComponents: .date)
                } header: {
                    HStack {
                        Text(traveller.label).font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                        Spacer()
                        savedMenu(for: traveller)
                    }
                }
                .listRowBackground(Theme.surface)
            }

            Section {
                TextField("Email", text: $vm.contact.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                hint("Enter a valid email address.", show: !vm.contact.email.isEmpty && !vm.contact.emailValid)
                HStack {
                    TextField("Code", text: $vm.contact.mobileDialCode)
                        .keyboardType(.numberPad)
                        .frame(width: 70)
                    Divider()
                    TextField("Mobile", text: $vm.contact.mobile)
                        .keyboardType(.phonePad)
                }
                hint("Enter a valid mobile number.", show: !vm.contact.mobile.isEmpty && !vm.contact.mobileValid)
            } header: {
                Text("Contact").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
            }
            .listRowBackground(Theme.surface)
        }
        .niyamiScreen()
        .safeAreaInset(edge: .bottom) {
            Button { Task { await vm.submitPassengerDetails() } } label: {
                Label("Continue to review", systemImage: "arrow.right")
            }
            .buttonStyle(BeaconButtonStyle(enabled: detailsComplete && !vm.booking))
            .disabled(!detailsComplete || vm.booking)
            .padding(.horizontal, Theme.Metric.gutter)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
        }
        .navigationTitle("Passengers")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showManage) { ManagePassengersView(store: store) }
        .overlay { if vm.booking { BusyOverlay(text: "Saving details…") } }
        .alert("Error", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var detailsComplete: Bool {
        vm.travellers.allSatisfy(\.isValid) && vm.contact.isValid
    }

    /// Per-traveller menu: pick a saved passenger to autofill, save the current
    /// details, or open the manage sheet.
    @ViewBuilder
    private func savedMenu(for traveller: TravellerInput) -> some View {
        Menu {
            if !store.passengers.isEmpty {
                Section("Use saved") {
                    ForEach(store.passengers) { p in
                        Button(p.displayName) {
                            vm.applySaved(p, toTravellerID: traveller.engineId)
                        }
                    }
                }
            }
            Button {
                store.save(SavedPassenger(from: traveller, contact: vm.contact))
            } label: {
                Label("Save these details", systemImage: "square.and.arrow.down")
            }
            .disabled(traveller.firstName.isEmpty && traveller.lastName.isEmpty)
            Button {
                showManage = true
            } label: {
                Label("Manage saved…", systemImage: "person.2")
            }
        } label: {
            Image(systemName: "person.crop.circle.badge.plus")
                .imageScale(.large)
        }
    }

    private func isoField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
    }

    @ViewBuilder
    private func hint(_ text: LocalizedStringKey, show: Bool) -> some View {
        if show {
            Text(text).font(.caption).foregroundStyle(.red)
        }
    }
}

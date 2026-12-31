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
    @State private var sheet: SavedSheet?

    private enum SavedSheet: Hashable, Identifiable {
        /// What to do with the saved passengers, for the traveller with this id.
        case options(String), manage
        var id: Self { self }
    }

    var body: some View {
        Form {
            ForEach($vm.travellers) { $traveller in
                Section {
                    ChoiceRow(title: "Title", selection: $traveller.title, choices: TravellerInput.titleChoices)
                    TextField("First name", text: $traveller.firstName)
                        .textContentType(.givenName)
                    hint("Use Latin letters.", show: !traveller.firstName.isEmpty && !traveller.firstNameValid)
                    TextField("Last name", text: $traveller.lastName)
                        .textContentType(.familyName)
                    hint("Use Latin letters.", show: !traveller.lastName.isEmpty && !traveller.lastNameValid)
                    isoField("Nationality", text: $traveller.nationality)
                    hint("2-letter country code, e.g. MV.", show: !traveller.nationality.isEmpty && !traveller.nationalityValid)
                    if traveller.needsBirthDate {
                        DateRow(title: "Date of birth", date: $traveller.dateOfBirth, range: .distantPast...Date())
                    }

                    ChoiceRow(title: "Gender", selection: $traveller.gender, choices: TravellerInput.genderChoices)
                    ChoiceRow(title: "Document", selection: $traveller.docType, choices: TravellerInput.documentChoices)
                    TextField("Document number", text: $traveller.docNumber)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                    hint("At least 4 letters or digits.", show: !traveller.docNumber.isEmpty && !traveller.docNumberValid)
                    isoField("Issuing country", text: $traveller.issuingCountry)
                    hint("2-letter country code, e.g. MV.", show: !traveller.issuingCountry.isEmpty && !traveller.issuingCountryValid)
                    DateRow(title: "Expiry", date: $traveller.expiry, range: Date()...Date.distantFuture)
                } header: {
                    HStack {
                        Text(traveller.label).font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                        Spacer()
                        Button { sheet = .options(traveller.engineId) } label: {
                            Image(systemName: "person.crop.circle.badge.plus").imageScale(.large)
                                .foregroundStyle(HomeStyle.sky)
                                .frame(width: 44, height: 32, alignment: .trailing).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Saved passengers")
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
        .sheet(item: $sheet) { which in
            switch which {
            case .options(let id):
                if let traveller = vm.travellers.first(where: { $0.engineId == id }) { savedOptions(for: traveller) }
            case .manage: ManagePassengersView(store: store)
            }
        }
        .overlay { if vm.booking { BusyOverlay(text: "Saving details…") } }
    }

    private var detailsComplete: Bool {
        vm.travellers.allSatisfy(\.isValid) && vm.contact.isValid
    }

    /// Pick a saved passenger to fill this traveller in, save what's typed, or go
    /// and manage the saved ones.
    private func savedOptions(for traveller: TravellerInput) -> some View {
        let isBlank = traveller.firstName.isEmpty && traveller.lastName.isEmpty
        return HomeSheet(title: "Saved passengers") {
            if !store.passengers.isEmpty {
                ChoiceList(choices: store.passengers.map { Choice(value: $0.id, title: $0.displayName, icon: "person") }) { id in
                    if let p = store.passengers.first(where: { $0.id == id }) { vm.applySaved(p, toTravellerID: traveller.engineId) }
                    sheet = nil
                }
            }
            VStack(spacing: 6) {
                Button("Save these details") {
                    store.save(SavedPassenger(from: traveller, contact: vm.contact))
                    sheet = nil
                }
                .buttonStyle(HomeButtonStyle(enabled: !isBlank)).disabled(isBlank)
                Button { sheet = .manage } label: {
                    Text("Manage saved passengers").font(.app(15, .medium)).foregroundStyle(HomeStyle.sky)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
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

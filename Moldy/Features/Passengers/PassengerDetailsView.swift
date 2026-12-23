//
//  PassengerDetailsView.swift
//  Moldy
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct PassengerDetailsView: View {
    @Bindable var vm: BookingViewModel

    var body: some View {
        Form {
            ForEach($vm.travellers) { $traveller in
                Section(traveller.label) {
                    Picker("Title", selection: $traveller.title) {
                        ForEach(TravellerInput.titles, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("First name", text: $traveller.firstName)
                        .textContentType(.givenName)
                    TextField("Last name", text: $traveller.lastName)
                        .textContentType(.familyName)
                    isoField("Nationality", text: $traveller.nationality)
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
                    isoField("Issuing country", text: $traveller.issuingCountry)
                    DatePicker("Expiry", selection: $traveller.expiry,
                               in: Date()..., displayedComponents: .date)
                }
            }

            Section("Contact") {
                TextField("Email", text: $vm.contact.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack {
                    TextField("Code", text: $vm.contact.mobileDialCode)
                        .keyboardType(.numberPad)
                        .frame(width: 70)
                    Divider()
                    TextField("Mobile", text: $vm.contact.mobile)
                        .keyboardType(.phonePad)
                }
            }

            Section {
                Button {
                    Task { await vm.submitPassengerDetails() }
                } label: {
                    HStack { Spacer(); Label("Continue to review", systemImage: "arrow.right"); Spacer() }
                }
                .disabled(!detailsComplete || vm.booking)
            }
            .listRowBackground(detailsComplete ? Color.accentColor : Color.gray)
            .foregroundStyle(.white)
        }
        .navigationTitle("Passengers")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if vm.booking { BusyOverlay(text: "Saving details…") } }
        .alert("Error", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var detailsComplete: Bool {
        vm.travellers.allSatisfy {
            !$0.firstName.isEmpty && !$0.lastName.isEmpty && !$0.docNumber.isEmpty
        } && !vm.contact.email.isEmpty && !vm.contact.mobile.isEmpty
    }

    private func isoField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
    }
}

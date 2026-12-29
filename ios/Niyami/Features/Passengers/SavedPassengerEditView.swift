//
//  SavedPassengerEditView.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// Add or edit a saved passenger (personal details + optional contact). Saving
/// upserts into the store (an edit keeps the same entry; a matching name +
/// document updates rather than duplicating).
struct SavedPassengerEditView: View {
    @Bindable var store: PassengerStore
    @State private var draft: SavedPassenger
    @Environment(\.dismiss) private var dismiss

    init(store: PassengerStore, passenger: SavedPassenger = SavedPassenger()) {
        self.store = store
        _draft = State(initialValue: passenger)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Passenger") {
                    Picker("Title", selection: $draft.title) {
                        ForEach(TravellerInput.titles, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("First name", text: $draft.firstName).textContentType(.givenName)
                    TextField("Last name", text: $draft.lastName).textContentType(.familyName)
                    isoField("Nationality", text: $draft.nationality)
                    DatePicker("Date of birth", selection: $draft.dateOfBirth,
                               in: ...Date(), displayedComponents: .date)
                    Picker("Gender", selection: $draft.gender) {
                        Text("Male").tag("M"); Text("Female").tag("F")
                    }
                }

                Section("Document") {
                    Picker("Document", selection: $draft.docType) {
                        Text("Passport").tag("P"); Text("ID card").tag("I")
                    }
                    TextField("Document number", text: $draft.docNumber)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                    isoField("Issuing country", text: $draft.issuingCountry)
                    DatePicker("Expiry", selection: $draft.expiry,
                               in: Date()..., displayedComponents: .date)
                }

                Section("Contact (optional)") {
                    TextField("Email", text: $draft.email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        TextField("Code", text: $draft.mobileDialCode)
                            .keyboardType(.numberPad).frame(width: 70)
                        Divider()
                        TextField("Mobile", text: $draft.mobile).keyboardType(.phonePad)
                    }
                }
            }
            .navigationTitle("Saved passenger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { store.save(draft); dismiss() }
                        .disabled(draft.firstName.isEmpty && draft.lastName.isEmpty)
                }
            }
        }
    }

    private func isoField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
    }
}

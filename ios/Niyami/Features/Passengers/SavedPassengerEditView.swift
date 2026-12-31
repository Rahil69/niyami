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
        let isBlank = draft.firstName.isEmpty && draft.lastName.isEmpty
        HomeSheet(title: "Saved passenger", isFull: true) {
            Form {
                Section("Passenger") {
                    ChoiceRow(title: "Title", selection: $draft.title, choices: TravellerInput.titleChoices)
                    TextField("First name", text: $draft.firstName).textContentType(.givenName)
                    TextField("Last name", text: $draft.lastName).textContentType(.familyName)
                    isoField("Nationality", text: $draft.nationality)
                    DateRow(title: "Date of birth", date: $draft.dateOfBirth, range: .distantPast...Date())
                    ChoiceRow(title: "Gender", selection: $draft.gender, choices: TravellerInput.genderChoices)
                }
                .listRowBackground(HomeStyle.wash)

                Section("Document") {
                    ChoiceRow(title: "Document", selection: $draft.docType, choices: TravellerInput.documentChoices)
                    TextField("Document number", text: $draft.docNumber)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                    isoField("Issuing country", text: $draft.issuingCountry)
                    DateRow(title: "Expiry", date: $draft.expiry, range: Date()...Date.distantFuture)
                }
                .listRowBackground(HomeStyle.wash)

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
                .listRowBackground(HomeStyle.wash)
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 0, for: .scrollContent)
            .safeAreaInset(edge: .bottom) {
                Button("Save") { store.save(draft); dismiss() }
                    .buttonStyle(HomeButtonStyle(enabled: !isBlank)).disabled(isBlank)
                    .padding(.horizontal, Theme.Metric.gutter).padding(.vertical, 8).background(HomeStyle.page)
            }
        }
    }

    private func isoField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
    }
}

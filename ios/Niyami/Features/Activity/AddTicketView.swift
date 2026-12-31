//
//  AddTicketView.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// Brings in a ticket bought before: a flight by its reference and last name, a
/// bus or ferry by its booking number.
struct AddTicketView: View {
    let vm: BookingViewModel

    @State private var service: RtlService?
    @State private var booking = ""
    @State private var lastName = ""
    @State private var isAsking = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private var isLooking: Bool { isAsking || vm.lookup == .looking }
    private var canAdd: Bool { !booking.trimmed.isEmpty && (service != nil || !lastName.trimmed.isEmpty) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Ticket", selection: $service) {
                        Text("Flight").tag(RtlService?.none)
                        ForEach(RtlService.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                    TextField(service == nil ? "Booking reference" : "Booking number", text: $booking)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    if service == nil {
                        TextField("Last name", text: $lastName)
                            .textContentType(.familyName).autocorrectionDisabled()
                    }
                } footer: {
                    if let problem { Text(problem).foregroundStyle(Color(hex: 0xC0392B)) } else { Text(hint) }
                }
                .disabled(isLooking)
            }
            .navigationTitle("Add a ticket").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { vm.cancelLookup(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isLooking { ProgressView() } else { Button("Add", action: add).disabled(!canAdd) }
                }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled(isLooking)
        .onChange(of: service) { problem = nil }
        .onChange(of: vm.lookup) { _, now in
            switch now {
            case .found, .needsCheck: dismiss()
            case .failed(let message): problem = message; vm.lookup = .idle
            case .idle, .looking: break
            }
        }
    }

    private var hint: String {
        if vm.lookup == .looking { return "Looking it up with Maldivian. This can take a minute." }
        return service == nil
            ? "The six-character reference and the last name on the booking, as in Maldivian's email."
            : "It's on the page you saw after paying, and at the bottom of RTL's ticket."
    }

    private func add() {
        problem = nil
        guard let service else {
            vm.findBooking(reference: booking.trimmed.uppercased(), lastName: lastName.trimmed)
            return
        }
        Task {
            isAsking = true
            defer { isAsking = false }
            do {
                if try await TicketStore.shared.addBought(service, booking: booking.trimmed) { dismiss() }
                else { problem = "RTL has no ticket with that number. Check it and the service." }
            } catch {
                problem = "Couldn't reach RTL. Check your connection and try again."
            }
        }
    }
}

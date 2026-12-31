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
        HomeSheet(title: "Add a ticket", onClose: { vm.cancelLookup(); dismiss() }) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    tile(nil, "Flight", "airplane")
                    ForEach(RtlService.allCases) { tile($0, $0.title, Self.icon($0)) }
                }
                .padding(.bottom, 4)
                TextField(service.map { "\($0.title) booking number" } ?? "Flight booking reference", text: $booking)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .modifier(HomeBox())
                if service == nil {
                    TextField("Last name", text: $lastName)
                        .textContentType(.familyName).autocorrectionDisabled()
                        .modifier(HomeBox())
                }
                Text(problem ?? hint).font(.app(13)).foregroundStyle(problem == nil ? HomeStyle.dim : HomeStyle.bad)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
            .disabled(isLooking)
            Button(action: add) {
                if isLooking { ProgressView().tint(HomeStyle.dim) } else { Text("Add ticket") }
            }
            .buttonStyle(HomeButtonStyle(enabled: canAdd && !isLooking)).disabled(!canAdd || isLooking)
        }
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

    /// The two ferries need telling apart.
    private static func icon(_ service: RtlService) -> String {
        switch service {
        case .bus:          return "bus"
        case .harbourFerry: return "ferry"
        case .atollFerry:   return "sailboat"
        }
    }

    private func tile(_ value: RtlService?, _ title: String, _ icon: String) -> some View {
        let isOn = service == value
        return Button { service = value } label: {
            Image(systemName: icon).font(.app(20))
                .foregroundStyle(isOn ? .white : HomeStyle.ink)
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(Capsule().fill(isOn ? HomeStyle.sky : HomeStyle.wash))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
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

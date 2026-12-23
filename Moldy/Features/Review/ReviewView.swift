//
//  ReviewView.swift
//  Moldy
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct ReviewView: View {
    @Bindable var vm: BookingViewModel
    @State private var confirming = false

    var body: some View {
        Form {
            Section("Itinerary") {
                LabeledContent("Route", value: vm.selectedFare?.routeLabel ?? "—")
                LabeledContent("Total", value: vm.selectedFare?.priceText ?? "—")
                if let ref = vm.summary?.recLoc, !ref.isEmpty {
                    LabeledContent("Reference", value: ref)
                }
            }

            Section("Passengers") {
                ForEach(vm.travellers) { traveller in
                    LabeledContent(traveller.label,
                                   value: "\(traveller.title) \(traveller.firstName) \(traveller.lastName)")
                }
            }

            Section {
                Toggle("Remember my details", isOn: $vm.rememberDetails)
                Toggle("I accept the Terms & Conditions", isOn: $vm.acceptedTerms)
            }

            Section {
                Label("Continuing holds the seats and opens the airline's secure card page. This can't be undone.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            Section {
                Button(role: .destructive) {
                    confirming = true
                } label: {
                    HStack { Spacer(); Text("Continue to payment"); Spacer() }
                }
                .disabled(vm.booking || !vm.acceptedTerms)
            }
        }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if vm.booking { BusyOverlay(text: "Opening payment…") } }
        .confirmationDialog("Continue to the airline's payment page?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Continue to payment", role: .destructive) {
                Task { await vm.payOnSite() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Seats are held and you'll pay by card on Maldivian's own secure page.")
        }
        .alert("Error", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }
}

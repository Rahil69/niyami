//
//  ReviewView.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct ReviewView: View {
    @Bindable var vm: BookingViewModel
    @State private var confirming = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Route", value: vm.selectedFare?.routeLabel ?? "—")
                LabeledContent("Total", value: vm.selectedFare?.priceText ?? "—")
                if let ref = vm.summary?.recLoc, !ref.isEmpty {
                    LabeledContent("Reference", value: ref)
                }
            } header: { Text("Itinerary").font(.niyamiCaption).foregroundStyle(Theme.inkDim) }
            .listRowBackground(Theme.surface)

            Section {
                ForEach(vm.travellers) { traveller in
                    LabeledContent(traveller.label,
                                   value: "\(traveller.title) \(traveller.firstName) \(traveller.lastName)")
                }
            } header: { Text("Passengers").font(.niyamiCaption).foregroundStyle(Theme.inkDim) }
            .listRowBackground(Theme.surface)

            Section {
                Toggle("Remember my details", isOn: $vm.rememberDetails)
                Toggle("I accept the Terms & Conditions", isOn: $vm.acceptedTerms)
            }
            .listRowBackground(Theme.surface)

            Section {
                Label("Continuing holds the seats and opens the secure card page. This can't be undone.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.beacon)
            }
            .listRowBackground(Theme.beacon.opacity(0.12))
        }
        .niyamiScreen()
        .safeAreaInset(edge: .bottom) {
            Button { confirming = true } label: { Text("Continue to payment") }
                .buttonStyle(BeaconButtonStyle(enabled: !vm.booking && vm.acceptedTerms))
                .disabled(vm.booking || !vm.acceptedTerms)
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
        }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if vm.booking { BusyOverlay(text: "Opening payment…") } }
        .confirmationDialog("Continue to the airline's payment page?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Continue to payment", role: .destructive) {
                vm.startPayment()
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

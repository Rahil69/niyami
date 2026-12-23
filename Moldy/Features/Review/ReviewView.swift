//
//  ReviewView.swift
//  Moldy
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct ReviewView: View {
    let vm: BookingViewModel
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
                Label("Confirming holds the seats and opens card payment. This can't be undone.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            Section {
                Button(role: .destructive) {
                    confirming = true
                } label: {
                    HStack { Spacer(); Text("Hold seats & pay"); Spacer() }
                }
                .disabled(vm.booking)
            }
        }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if vm.booking { BusyOverlay(text: "Holding seats…") } }
        .confirmationDialog("Hold seats and continue to payment?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Hold seats & pay", role: .destructive) {
                Task { await vm.holdSeatsAndPay() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Real seats are held and you'll be charged on the payment page.")
        }
        .alert("Error", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }
}

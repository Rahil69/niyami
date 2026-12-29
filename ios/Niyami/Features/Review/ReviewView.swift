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
        ZStack {
            SeaBackground()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Review your trip")
                        .font(.niyamiDisplay)
                        .foregroundStyle(Theme.ink)
                    itinerary
                    passengers
                    terms
                    Label("Continuing holds the seats and opens the secure card page. This can't be undone.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.coral)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.coral.opacity(0.1)))
                }
                .padding(.horizontal, Theme.Metric.gutter)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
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
        .confirmationDialog("Continue to the secure payment page?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Continue to payment", role: .destructive) { vm.startPayment() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Seats are held and you'll pay by card on the airline's secure page.")
        }
        .alert("Error", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var itinerary: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Circle().fill(Theme.coral.opacity(0.14)).frame(width: 34, height: 34)
                    .overlay(Image(systemName: "airplane").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.coral))
                Text(vm.selectedFare?.airline ?? "Maldivian")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
            }
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.selectedFare?.origin ?? "—").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(vm.selectedFare?.cityFrom ?? "").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                }
                Image(systemName: "airplane").font(.system(size: 14)).foregroundStyle(Theme.inkFaint)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(vm.selectedFare?.destination ?? "—").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(vm.selectedFare?.cityTo ?? "").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                }
            }
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack {
                Text("Total").font(.niyamiBody).foregroundStyle(Theme.inkDim)
                Spacer()
                HStack(spacing: 4) {
                    Text(vm.selectedFare?.currency ?? "").font(.system(size: 13, weight: .semibold))
                    Text(vm.selectedFare?.amountText ?? "—").font(.system(size: 17, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(Theme.ink))
            }
            if let ref = vm.summary?.recLoc, !ref.isEmpty {
                HStack {
                    Text("Reference").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                    Spacer()
                    Text(ref).font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.ink)
                }
            }
        }
        .padding(18)
        .cardStyle()
    }

    private var passengers: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Passengers").font(.niyamiSerif(18, weight: .semibold)).foregroundStyle(Theme.ink)
            ForEach(vm.travellers) { t in
                HStack {
                    Text("\(t.title) \(t.firstName) \(t.lastName)").foregroundStyle(Theme.ink)
                    Spacer()
                    Text(t.label).font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var terms: some View {
        VStack(spacing: 4) {
            Toggle("Remember my details", isOn: $vm.rememberDetails)
            Toggle("I accept the Terms & Conditions", isOn: $vm.acceptedTerms)
        }
        .tint(Theme.coral)
        .padding(18)
        .cardStyle()
    }
}

extension View {
    /// A white rounded card with a hairline border.
    func cardStyle() -> some View {
        self
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 1))
    }
}

//
//  ResultsView.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct ResultsView: View {
    let vm: BookingViewModel

    var body: some View {
        Group {
            if vm.results.isEmpty {
                ContentUnavailableView(
                    "No fares",
                    systemImage: "airplane.departure",
                    description: Text(vm.lastPageId == "FDCT"
                        ? "No flights on that date. Try another day."
                        : "The engine returned \(vm.lastPageId) with no priced offers.\n\(vm.debug)")
                )
            } else {
                List {
                    if !vm.canBook {
                        Section {
                            Label("Round-trip booking isn't wired up yet — these are view-only.",
                                  systemImage: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(Theme.inkDim)
                        }
                        .listRowBackground(Theme.surface)
                    }
                    Section {
                        ForEach(vm.results) { option in
                            Button { Task { await vm.selectFare(option) } } label: {
                                FareRow(option: option)
                            }
                            .buttonStyle(.plain)
                            .disabled(!vm.canBook || vm.booking)
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
                .niyamiScreen()
            }
        }
        .navigationTitle(vm.results.isEmpty ? "Results" : "\(vm.results.count) fares")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if vm.booking { BusyOverlay(text: "Checking fare…") } }
        .alert("Error", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }
}

struct FareRow: View {
    let option: FareOption

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(option.routeLabel).font(.headline).foregroundStyle(Theme.ink)
                if let seats = option.seatsLeft {
                    Text("\(seats) seat\(seats == 1 ? "" : "s") left")
                        .font(.caption)
                        .foregroundStyle(seats <= 3 ? Theme.beacon : Theme.inkDim)
                }
            }
            Spacer()
            Text(option.priceText).font(.headline.monospacedDigit()).foregroundStyle(Theme.ink)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

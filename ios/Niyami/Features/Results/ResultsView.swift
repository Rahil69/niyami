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
        ZStack {
            SeaBackground()

            if vm.results.isEmpty {
                ContentUnavailableView(
                    "No fares",
                    systemImage: "airplane.departure",
                    description: Text(vm.lastPageId == "FDCT"
                        ? "No flights on that date. Try another day."
                        : "The engine returned \(vm.lastPageId) with no priced offers.")
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        if !vm.canBook {
                            roundTripNotice
                        }
                        ForEach(vm.results) { option in
                            Button { Task { await vm.selectFare(option) } } label: {
                                FlightCard(option: option)
                            }
                            .buttonStyle(.plain)
                            .disabled(!vm.canBook || vm.booking)
                        }
                    }
                    .padding(.horizontal, Theme.Metric.gutter)
                    .padding(.vertical, 12)
                }
            }
        }
        .navigationTitle("Ticket reservation")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if vm.booking { BusyOverlay(text: "Checking fare…") } }
        .alert("Error", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: -4) {
                Text("Select")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(Theme.inkDim)
                Text("Flight")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.ink)
            }
            Spacer()
            Text("\(vm.results.count) found")
                .font(.niyamiCaption)
                .foregroundStyle(Theme.inkDim)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(Theme.surface).overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1)))
        }
        .padding(.bottom, 2)
    }

    private var roundTripNotice: some View {
        Label("Round-trip booking isn't wired up yet — these are view-only.",
              systemImage: "info.circle")
            .font(.footnote)
            .foregroundStyle(Theme.inkDim)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surfaceHi))
    }
}

/// A flight offer rendered as a boarding-card: airline, the route with a dashed
/// flight line, seats, and a dark price pill.
private struct FlightCard: View {
    let option: FareOption

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                Circle()
                    .fill(Theme.coral.opacity(0.14))
                    .frame(width: 34, height: 34)
                    .overlay(Image(systemName: "airplane")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.coral))
                Text(option.airline)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if let seats = option.seatsLeft, seats <= 5 {
                    Text("\(seats) left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.coral)
                }
            }

            route

            Rectangle().fill(Theme.line).frame(height: 1)

            HStack {
                Text("Economy")
                    .font(.niyamiCaption)
                    .foregroundStyle(Theme.inkDim)
                Spacer()
                HStack(spacing: 4) {
                    Text(option.currency).font(.system(size: 12, weight: .semibold))
                    Text(option.amountText).font(.system(size: 16, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(Theme.ink))
            }
        }
        .padding(18)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 1)
        )
    }

    private var route: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(option.origin).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink)
                Text(option.cityFrom).font(.niyamiCaption).foregroundStyle(Theme.inkDim).lineLimit(1)
            }
            dashedLine
            VStack(alignment: .trailing, spacing: 2) {
                Text(option.destination).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink)
                Text(option.cityTo).font(.niyamiCaption).foregroundStyle(Theme.inkDim).lineLimit(1)
            }
        }
    }

    private var dashedLine: some View {
        ZStack {
            Line()
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .foregroundStyle(Theme.inkFaint)
                .frame(height: 1)
            Image(systemName: "airplane")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 6)
                .background(Theme.surface)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 26)
    }
}

/// A single horizontal line, for the dashed route.
private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

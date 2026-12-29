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
                    "No flights",
                    systemImage: "airplane.departure",
                    description: Text(vm.lastPageId == "FDCT"
                        ? "No flights on that date. Try another day."
                        : "The engine returned \(vm.lastPageId) with no priced offers."))
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 16) {
                        filters
                        ForEach(Array(vm.results.enumerated()), id: \.element.id) { index, option in
                            Button { Task { await vm.selectFare(option) } } label: {
                                TicketCard(option: option, best: index == 0)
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
        .navigationTitle("Select Flight")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if vm.booking { BusyOverlay(text: "Checking fare…") } }
        .alert("Error", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(["Stops", "Airlines", "Cabin Class", "Times"], id: \.self) { name in
                    HStack(spacing: 6) {
                        Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.inkDim)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Theme.surface).overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1)))
                }
            }
            .padding(.bottom, 2)
        }
        .scrollClipDisabled()
    }
}

/// A flight offer as a boarding-pass ticket: times + route, a perforation, then
/// price + class, with the airline on the stub. The cheapest is highlighted.
private struct TicketCard: View {
    let option: FareOption
    let best: Bool

    private var fg: Color { best ? .white : Theme.ink }
    private var fgDim: Color { best ? Color.white.opacity(0.8) : Theme.inkDim }

    var body: some View {
        HStack(spacing: 0) {
            main
            stub
        }
        .background(ticketBackground)
        .overlay(notches)
        .clipShape(TicketShape())
        .overlay(TicketShape().strokeBorder(best ? Color.clear : Theme.line, lineWidth: 1))
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !option.departTime.isEmpty {
                HStack(alignment: .top) {
                    time(option.departTime, option.origin, align: .leading)
                    Spacer()
                    middle
                    Spacer()
                    time(option.arriveTime, option.destination, align: .trailing)
                }
            } else {
                HStack(alignment: .center) {
                    code(option.origin, option.cityFrom, align: .leading)
                    middle
                    code(option.destination, option.cityTo, align: .trailing)
                }
            }

            Line().stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                .foregroundStyle(best ? Color.white.opacity(0.4) : Theme.line)
                .frame(height: 1)

            HStack {
                labelled("Price", "\(option.currency) \(option.amountText)")
                Spacer()
                labelled("Class", "Economy", align: .trailing)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stub: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().fill(best ? Color.white.opacity(0.22) : Theme.accentWash).frame(width: 40, height: 40)
                Image(systemName: "airplane")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(best ? .white : Theme.accent)
            }
            Text(option.airline)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(fgDim)
                .multilineTextAlignment(.center)
            if let seats = option.seatsLeft, seats <= 5 {
                Text("\(seats) left").font(.system(size: 10, weight: .bold)).foregroundStyle(best ? .white : Theme.accent)
            }
        }
        .frame(width: 92)
        .padding(.vertical, 18)
        .overlay(alignment: .leading) {
            Line(vertical: true).stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                .foregroundStyle(best ? Color.white.opacity(0.4) : Theme.line)
                .frame(width: 1)
                .padding(.vertical, 14)
        }
    }

    private var middle: some View {
        VStack(spacing: 3) {
            Image(systemName: "airplane")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(best ? .white : Theme.accent)
            if !option.duration.isEmpty {
                Text(option.duration).font(.system(size: 11, weight: .medium)).foregroundStyle(fgDim)
            }
        }
    }

    private func time(_ t: String, _ airport: String, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 2) {
            Text(t).font(.system(size: 17, weight: .bold)).foregroundStyle(fg)
            Text(airport).font(.system(size: 13, weight: .medium)).foregroundStyle(fgDim)
        }
    }

    private func code(_ c: String, _ city: String, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 2) {
            Text(c).font(.system(size: 24, weight: .bold)).foregroundStyle(fg)
            Text(city).font(.system(size: 12, weight: .medium)).foregroundStyle(fgDim).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: align == .leading ? .leading : .trailing)
    }

    private func labelled(_ label: String, _ value: String, align: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: align, spacing: 3) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(fgDim)
            Text(value).font(.system(size: 16, weight: .bold)).foregroundStyle(fg)
        }
    }

    @ViewBuilder private var ticketBackground: some View {
        if best {
            LinearGradient(colors: [Theme.accentSoft1, Theme.accentSoft2], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Theme.surface
        }
    }

    /// Carve the two boarding-pass notches at the perforation.
    private var notches: some View {
        GeometryReader { geo in
            let x = geo.size.width - 92
            Circle().fill(Theme.canvas).frame(width: 18, height: 18).position(x: x, y: 0)
            Circle().fill(Theme.canvas).frame(width: 18, height: 18).position(x: x, y: geo.size.height)
        }
        .allowsHitTesting(false)
    }
}

/// Rounded ticket outline (plain rounded rect; notches are overlaid).
private struct TicketShape: InsettableShape {
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerRadius: 22, style: .continuous)
    }
    func inset(by amount: CGFloat) -> some InsettableShape {
        var s = self; s.inset += amount; return s
    }
}

/// A single line (horizontal by default), for dashed perforations.
private struct Line: Shape {
    var vertical = false
    func path(in rect: CGRect) -> Path {
        var p = Path()
        if vertical {
            p.move(to: CGPoint(x: rect.midX, y: 0)); p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        } else {
            p.move(to: CGPoint(x: 0, y: rect.midY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
        return p
    }
}

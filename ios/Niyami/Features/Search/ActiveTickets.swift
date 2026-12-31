//
//  ActiveTickets.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

extension EnvironmentValues {
    @Entry var openActivity: () -> Void = {}
}

/// The tickets that can still be used, under the search: a stack with the soonest
/// on top. Swiping takes the top one off.
struct ActiveTickets: View {
    @State private var store = TicketStore.shared
    @State private var opened: Ticket?
    @Environment(\.openActivity) private var openActivity

    /// How much of each ticket behind sticks out.
    nonisolated private static let edge: CGFloat = 9

    var body: some View {
        let tickets = store.current
        VStack(spacing: 12) {
            HStack {
                Text("Active tickets").font(.app(17, .semibold)).foregroundStyle(HomeStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !store.tickets.isEmpty {
                    Button("See all", action: openActivity)
                        .font(.app(14)).foregroundStyle(HomeStyle.dim)
                        .frame(minHeight: 32).contentShape(Rectangle())
                }
            }
            if tickets.isEmpty {
                Text("Tickets you buy show up here.")
                    .font(.app(14)).foregroundStyle(HomeStyle.dim)
                    .padding(.vertical, 22)
                    .modifier(HomeBox())
            } else {
                stack(tickets)
            }
        }
        .sheet(item: $opened) { TicketSheet(ticket: $0) }
    }

    private func stack(_ tickets: [Ticket]) -> some View {
        let room = Self.edge * CGFloat(min(tickets.count - 1, 2))
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(tickets.enumerated()), id: \.element.id) { index, ticket in
                    Button { opened = ticket } label: { ActiveTicketCard(ticket: ticket) }
                        .buttonStyle(.plain)
                        .padding(.trailing, room)
                        .containerRelativeFrame(.horizontal)
                        .visualEffect { content, card in
                            // Those still to come wait behind the top one.
                            let x = card.frame(in: .scrollView).minX
                            let depth = max(0, x / max(card.size.width, 1))
                            return content
                                .scaleEffect(1 - 0.07 * min(depth, 3), anchor: .trailing)
                                .offset(x: x > 0 ? (Self.edge - 0.07 * room) * min(depth, 2) - x : 0)
                                .opacity(depth > 2.5 ? 0 : 1)
                        }
                        .zIndex(Double(-index))
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollClipDisabled()
        .scrollDisabled(tickets.count < 2)
    }
}

/// One ticket: where it goes, what it cost, and a way to its code.
private struct ActiveTicketCard: View {
    let ticket: Ticket

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(title).font(.app(15, .medium)).foregroundStyle(HomeStyle.ink).lineLimit(1)
                Spacer(minLength: 8)
                Text(ticket.validity).font(.app(12, .medium)).foregroundStyle(HomeStyle.ink).lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(HomeStyle.wash))
            }
            HStack(alignment: .bottom, spacing: 10) {
                end(ticket.origin, ticket.cityFrom, .leading)
                Arc().stroke(HomeStyle.dim.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .frame(height: 16)
                    .overlay(alignment: .bottom) {
                        Image(systemName: ticket.kind.icon).font(.app(14)).foregroundStyle(HomeStyle.dim).offset(y: 10)
                    }
                    .padding(.bottom, 16)
                end(ticket.destination, ticket.cityTo, .trailing)
            }
            Rectangle().fill(HomeStyle.line).frame(height: 1)
            HStack {
                Text(ticket.priceText.isEmpty ? "Booking \(ticket.reference)" : ticket.priceText)
                    .font(.app(17, .semibold)).foregroundStyle(HomeStyle.ink).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                if ticket.rtl != nil {
                    Label("QR code", systemImage: "qrcode")
                        .font(.app(13, .medium)).foregroundStyle(HomeStyle.sky)
                        .padding(.horizontal, 12).frame(height: 34)
                        .overlay(Capsule().strokeBorder(HomeStyle.sky, lineWidth: 1))
                }
                Image(systemName: "arrow.right").font(.app(13, .semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(Circle().fill(HomeStyle.ink))
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(HomeStyle.page)
            .shadow(color: .black.opacity(0.07), radius: 10, y: 3))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(HomeStyle.line, lineWidth: 1))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(name(ticket.cityFrom, ticket.origin)) to \(name(ticket.cityTo, ticket.destination)), \(ticket.validity)")
    }

    private var title: String {
        guard let rtl = ticket.rtl else { return ticket.airline }
        return rtl.line.isEmpty ? rtl.service.title : "\(rtl.service.title) \(rtl.line)"
    }

    private func name(_ city: String, _ code: String) -> String { city.isEmpty ? code : city }

    private func end(_ code: String, _ city: String, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            Text(code).font(.app(22, .medium)).foregroundStyle(HomeStyle.ink)
            Text(city.isEmpty ? " " : city).font(.app(12)).foregroundStyle(HomeStyle.dim)
        }
        .lineLimit(1).fixedSize()
    }
}

/// A shallow hop from one end to the other.
private struct Arc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.minY - rect.height))
        return path
    }
}

//
//  ActivityView.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// Every ticket this phone bought or tried to: those that can still be used, then
/// the rest.
struct ActivityView: View {
    let vm: BookingViewModel
    /// Goes home to a service, to buy something.
    let onStart: (ServiceTab) -> Void

    @State private var log = AttemptLog.shared
    @State private var store = TicketStore.shared
    @State private var opened: Ticket?
    @State private var adding = false
    @State private var filtering = false
    /// What Past is narrowed down to; nil shows all of it.
    @State private var outcome: Outcome?
    @State private var kind: TicketKind?

    enum Outcome: String, CaseIterable, Identifiable {
        case completed = "Completed", notCompleted = "Not completed"
        var id: String { rawValue }
    }

    private struct Item: Identifiable {
        let ticket: Ticket
        var state: Attempt.State = .paid
        let date: Date
        /// It became a ticket, so there's something to open.
        let isTicket: Bool
        var id: UUID { ticket.id }

        /// Still to be used, or still to be sorted out with the bank.
        var isOngoing: Bool {
            switch state {
            case .paid:   return isTicket && !ticket.isOver
            case .unsure: return date > Date().addingTimeInterval(-2 * 24 * 60 * 60)
            default:      return false
            }
        }
    }

    var body: some View {
        let all = items
        // What comes first is on top; of what's over, the latest is.
        let ongoing = all.filter(\.isOngoing).sorted { $0.ticket.date < $1.ticket.date }
        let past = all.filter { !$0.isOngoing }
        ZStack {
            HomeStyle.page.ignoresSafeArea()
            if all.isEmpty {
                nothingOngoing.padding(.horizontal, Theme.Metric.gutter)
                title.frame(maxHeight: .infinity, alignment: .top)
                    .padding(.horizontal, Theme.Metric.gutter).padding(.top, 16)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        title
                        heading("Ongoing").padding(.top, 12)
                        if ongoing.isEmpty { nothingOngoing } else { rows(ongoing).padding(.top, 8) }
                        if !past.isEmpty {
                            pastHeader.padding(.top, 28)
                            pastRows(past)
                        }
                    }
                    .padding(.horizontal, Theme.Metric.gutter).padding(.top, 16).padding(.bottom, 24)
                }
            }
        }
        // Rows scroll away under the clock, not through it.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(HomeStyle.page, ignoresSafeAreaEdges: .top) }
        .task { await log.recheck() }
        .sheet(item: $opened) { TicketSheet(ticket: $0) }
        .homeDialog(adding ? nil : failure.map { .notice("Add a ticket", $0) { vm.lookup = .idle } })
        .sheet(isPresented: $filtering) {
            HomeSheet(title: "Show") {
                ChoiceList(choices: [Choice(value: TicketKind?.none, title: "Everything", icon: "square.grid.2x2")]
                           + TicketKind.allCases.map { Choice(value: Optional($0), title: $0.plural, icon: $0.icon) },
                           selected: .some(kind)) { kind = $0; filtering = false }
            }
        }
        .sheet(isPresented: $adding) { AddTicketView(vm: vm) }
    }

    /// A lookup that ended after its sheet had closed for the check.
    private var failure: String? {
        if case .failed(let message) = vm.lookup { return message }
        return nil
    }

    /// Everything tried, and tickets that were added by number or are older than the log.
    private var items: [Item] {
        let tickets = Dictionary(store.tickets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let tried = log.attempts.map {
            Item(ticket: tickets[$0.id] ?? $0.ticket, state: $0.state, date: $0.startedAt, isTicket: tickets[$0.id] != nil)
        }
        let known = Set(tried.map(\.id))
        let others = store.tickets.filter { !known.contains($0.id) }.map { Item(ticket: $0, date: $0.date, isTicket: true) }
        return (tried + others).sorted { $0.date > $1.date }
    }

    private var title: some View {
        HStack {
            Text("Activity").font(.app(28, .bold)).foregroundStyle(HomeStyle.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Add ticket") { adding = true }
                .font(.app(14, .medium)).foregroundStyle(HomeStyle.sky)
                .frame(minHeight: 44)
                .accessibilityHint("Adds a ticket you already bought")
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.app(19, .semibold)).foregroundStyle(HomeStyle.ink).accessibilityAddTraits(.isHeader)
    }

    // MARK: - Ongoing

    private var nothingOngoing: some View {
        VStack(spacing: 14) {
            ActivityArt().padding(.vertical, 12)
            Text("You don't have any active tickets. Book a trip to get started.")
                .font(.app(14)).foregroundStyle(HomeStyle.dim).multilineTextAlignment(.center)
                .frame(maxWidth: 270)
            HStack(spacing: 14) {
                Button("Flights") { onStart(.flights) }.frame(minHeight: 44)
                Circle().fill(HomeStyle.dim).frame(width: 4, height: 4)
                Button("Bus and ferry") { onStart(.rtl) }.frame(minHeight: 44)
            }
            .font(.app(15, .semibold)).foregroundStyle(HomeStyle.sky)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Past

    private var pastHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                heading("Past")
                Spacer()
                Button { filtering = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.app(17))
                        .foregroundStyle(kind == nil ? HomeStyle.ink : HomeStyle.sky)
                        .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Filter by service")
                .accessibilityValue(kind?.plural ?? "Everything")
            }
            HStack(spacing: 8) { ForEach(Outcome.allCases, content: chip) }
                .padding(.bottom, 14)
        }
    }

    private func chip(_ choice: Outcome) -> some View {
        let isOn = outcome == choice
        return Button { outcome = isOn ? nil : choice } label: {
            Text(choice.rawValue).font(.app(13, .medium)).foregroundStyle(isOn ? .white : HomeStyle.ink)
                .padding(.horizontal, 14).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isOn ? HomeStyle.ink : HomeStyle.page))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isOn ? .clear : HomeStyle.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private func pastRows(_ past: [Item]) -> some View {
        let shown = past.filter { item in
            (outcome == nil || (outcome == .completed) == (item.state == .paid)) && (kind == nil || item.ticket.kind == kind)
        }
        if shown.isEmpty {
            Text("Nothing matches.").font(.app(14)).foregroundStyle(HomeStyle.dim)
        } else {
            rows(shown)
        }
    }

    // MARK: - Rows

    private func rows(_ items: [Item]) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                Rectangle().fill(HomeStyle.line).frame(height: 1)
                row(item)
            }
        }
    }

    private func row(_ item: Item) -> some View {
        let ticket = item.ticket
        return Button { opened = ticket } label: {
            HStack(spacing: 14) {
                picture(ticket.kind)
                VStack(alignment: .leading, spacing: 5) {
                    Text(ticket.trip).font(.app(16, .semibold)).foregroundStyle(HomeStyle.ink).lineLimit(2)
                    Text(item.isOngoing && item.isTicket ? ticket.validity : Self.moment(item.date))
                        .font(.app(13)).foregroundStyle(HomeStyle.dim)
                    if !ticket.priceText.isEmpty {
                        Text(ticket.priceText).font(.app(14, .semibold)).foregroundStyle(HomeStyle.ink)
                    }
                    Label(item.isOngoing && item.isTicket ? "Active" : item.state.title, systemImage: item.state.icon)
                        .labelStyle(TightLabel())
                        .font(.app(13, .medium)).foregroundStyle(item.state.color)
                    // To ask about a payment nobody has confirmed.
                    if item.state == .unsure, !ticket.reference.isEmpty {
                        Text("Booking \(ticket.reference)").font(.app(12)).foregroundStyle(HomeStyle.dim)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if item.isTicket {
                    Image(systemName: "chevron.right").font(.app(14, .medium)).foregroundStyle(HomeStyle.dim)
                }
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(item.isTicket)
        .accessibilityRemoveTraits(item.isTicket ? [] : .isButton)
    }

    private func picture(_ kind: TicketKind) -> some View {
        Image(systemName: kind.icon).font(.app(34)).foregroundStyle(.white)
            .accessibilityLabel(kind.title)
            .frame(width: 92, height: 92)
            .background(HomeStyle.sky)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private static func moment(_ date: Date) -> String {
        let format = DateFormatter()
        format.dateFormat = "d MMM yyyy, HH:mm"
        return format.string(from: date)
    }
}

/// The icon close to its text.
private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon; configuration.title }
    }
}

private extension Attempt.State {
    var title: String {
        switch self {
        case .unpaid: return "Not paid"
        case .paid:   return "Completed"
        case .failed: return "Failed"
        case .unsure: return "Check your bank"
        }
    }

    var icon: String {
        switch self {
        case .unpaid: return "minus.circle.fill"
        case .paid:   return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .unsure: return "exclamationmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .unpaid: return HomeStyle.dim
        case .paid:   return Color(hex: 0x1B7F4B)
        case .failed: return Color(hex: 0xC0392B)
        case .unsure: return Color(hex: 0xA8650A)
        }
    }
}

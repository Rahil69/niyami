//
//  RtlTicketCodes.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import PDFKit
import SwiftUI

/// A bought bus or ferry ticket: the codes to show on board, and what RTL
/// printed with them.
struct RtlTicketCodes: View {
    let id: UUID
    @State private var store = TicketStore.shared
    @State private var brightness: CGFloat?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if let ticket = store.tickets.first(where: { $0.id == id }), let rtl = ticket.rtl {
            VStack(spacing: 16) {
                heading(ticket, rtl)
                codes(ticket, rtl)
                facts(ticket, rtl)
            }
            .task { await store.fetchCodes(id) }
            .onAppear { light(up: !ticket.isOver) }
            .onDisappear { light(up: false) }
            .onChange(of: scenePhase) { _, phase in light(up: phase == .active && !ticket.isOver) }
        }
    }

    /// Codes scan best on a bright screen that stays on.
    private func light(up: Bool) {
        if up, brightness == nil {
            brightness = UIScreen.main.brightness
            UIScreen.main.brightness = 1
        } else if !up, let before = brightness {
            UIScreen.main.brightness = before
            brightness = nil
        }
        UIApplication.shared.isIdleTimerDisabled = up
    }

    private func heading(_ ticket: Ticket, _ rtl: RtlTicket) -> some View {
        HStack(spacing: 12) {
            Group {
                if rtl.line.isEmpty { Image(systemName: ticket.kind.icon) } else { Text(rtl.line) }
            }
            .font(.app(15, .bold)).foregroundStyle(.white)
            .frame(minWidth: 44, minHeight: 40).padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(rtl.color.isEmpty ? HomeStyle.ink : Color(rtlHex: rtl.color)))
            VStack(alignment: .leading, spacing: 2) {
                Text(ticket.cityFrom.isEmpty ? "\(rtl.service.title) ticket" : "\(ticket.cityFrom) → \(ticket.cityTo)")
                    .font(.app(16, .semibold)).foregroundStyle(HomeStyle.ink)
                if ticket.isOver { Text("Expired").font(.app(13)).foregroundStyle(HomeStyle.dim) }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func codes(_ ticket: Ticket, _ rtl: RtlTicket) -> some View {
        if !rtl.passes.isEmpty {
            TabView {
                ForEach(Array(rtl.passes.enumerated()), id: \.offset) { index, pass in
                    VStack(spacing: 10) {
                        if let picture = UIImage(data: pass.code) {
                            Image(uiImage: picture).resizable().interpolation(.none).scaledToFit()
                                .frame(width: 236, height: 236)
                                .opacity(ticket.isOver ? 0.25 : 1)
                                .accessibilityLabel("QR code")
                        }
                        if let number = pass.number {
                            Text(number).font(.app(17, .semibold)).monospacedDigit().foregroundStyle(HomeStyle.ink)
                        }
                        Text(rtl.passes.count > 1 ? "Ticket \(index + 1) of \(rtl.passes.count)" : "Show this code on board")
                            .font(.app(13)).foregroundStyle(HomeStyle.dim)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 20)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 324)
            .modifier(HomeBox())
        } else if let url = store.document(ticket) {
            // Not laid out as expected, so RTL's own page is the ticket.
            RtlDocument(url: url).frame(height: 480).modifier(HomeBox())
        } else {
            VStack(spacing: 12) {
                if store.fetching.contains(id) {
                    ProgressView()
                    Text("Getting your ticket from RTL").font(.app(14)).foregroundStyle(HomeStyle.dim)
                } else {
                    Text("RTL hasn't sent the ticket yet").font(.app(15, .semibold)).foregroundStyle(HomeStyle.ink)
                    Text("It's paid. The code is also in the email from RTL.")
                        .font(.app(13)).foregroundStyle(HomeStyle.dim).multilineTextAlignment(.center)
                    Button("Try again") { Task { await store.fetchCodes(id) } }
                        .font(.app(14, .semibold)).frame(minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 40)
            .modifier(HomeBox())
        }
    }

    private func facts(_ ticket: Ticket, _ rtl: RtlTicket) -> some View {
        let pass = rtl.passes.first
        let all: [(String, String?)] = [
            ("Ticket", pass?.type), ("Trips", pass?.trips),
            ("Valid from", pass?.from.map(Self.moment)), ("Valid to", rtl.until.map(Self.moment)),
            ("Valid on", pass.flatMap { $0.routes.isEmpty ? nil : $0.routes.joined(separator: ", ") }),
            ("Paid", ticket.priceText.isEmpty ? nil : ticket.priceText), ("Booking", ticket.reference),
        ]
        return VStack(spacing: 12) {
            ForEach(all.filter { $0.1 != nil }, id: \.0) { label, value in
                HStack(alignment: .top, spacing: 16) {
                    Text(label).font(.app(14)).foregroundStyle(HomeStyle.dim)
                    Spacer(minLength: 0)
                    Text(value ?? "").font(.app(14, .semibold)).foregroundStyle(HomeStyle.ink).multilineTextAlignment(.trailing)
                }
            }
        }
        .modifier(HomeBox())
    }

    private static func moment(_ date: Date) -> String {
        let format = DateFormatter()
        format.timeZone = TimeZone(identifier: "Indian/Maldives")
        format.dateFormat = "d MMM yyyy, HH:mm"
        return format.string(from: date)
    }
}

/// RTL's PDF as it is.
private struct RtlDocument: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        view.backgroundColor = .white
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

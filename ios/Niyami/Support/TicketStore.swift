//
//  TicketStore.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import Foundation
import Observation

/// On-device store of bought tickets, persisted to a JSON file.
@MainActor
@Observable
final class TicketStore {
    static let shared = TicketStore()

    private(set) var tickets: [Ticket] = []
    /// Tickets whose codes are being asked for.
    private(set) var fetching: Set<UUID> = []
    private let fileURL: URL

    init(fileName: String = "tickets.json") {
        let dir = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)) ?? .temporaryDirectory
        fileURL = dir.appendingPathComponent(fileName)
        load()
    }

    /// What can still be used, the soonest first.
    var current: [Ticket] { tickets.filter { !$0.isOver }.sorted { $0.date < $1.date } }

    /// Keeps a ticket. One that's here already is brought up to date.
    func add(_ ticket: Ticket) {
        if let i = tickets.firstIndex(where: { $0.id == ticket.id }) {
            var ticket = ticket
            if ticket.rtl?.passes.isEmpty == true { ticket.rtl?.passes = tickets[i].rtl?.passes ?? [] }
            tickets[i] = ticket
        } else {
            tickets.insert(ticket, at: 0)
        }
        save()
        Task { await fetchCodes(ticket.id) }
    }

    // MARK: - RTL's codes

    /// RTL can need a moment to make the ticket after a payment.
    private static let waits: [Double] = [0, 2, 4, 8]

    /// Gets a bus or ferry ticket's QR codes from RTL, once.
    func fetchCodes(_ id: UUID) async {
        guard let ticket = tickets.first(where: { $0.id == id }), let rtl = ticket.rtl, rtl.passes.isEmpty,
              document(ticket) == nil, fetching.insert(id).inserted else { return }
        defer { fetching.remove(id) }
        for wait in Self.waits {
            try? await Task.sleep(for: .seconds(wait))
            guard let pdf = try? await RtlTicketPdf.download(rtl.service, booking: ticket.reference) else { continue }
            keep(pdf, for: id)
            return
        }
    }

    /// Adds the flights of a booking made elsewhere. One that's here already stays as it is.
    func addFlights(_ flights: [Ticket]) {
        for flight in flights where !tickets.contains(where: {
            $0.rtl == nil && $0.reference == flight.reference && $0.origin == flight.origin && $0.destination == flight.destination
        }) { tickets.insert(flight, at: 0) }
        save()
    }

    /// Adds a ticket bought before the app kept them. False when RTL has none with that number.
    func addBought(_ service: RtlService, booking: String) async throws -> Bool {
        if tickets.contains(where: { $0.rtl?.service == service && $0.reference == booking }) { return true }
        guard let pdf = try await RtlTicketPdf.download(service, booking: booking) else { return false }
        let ticket = Ticket(origin: service == .bus ? "Bus" : "Ferry", destination: "RTL", cityFrom: "", cityTo: "",
                            airline: "RTL", reference: booking, date: Date(), priceText: "", rtl: RtlTicket(service: service))
        tickets.insert(ticket, at: 0)
        keep(pdf, for: ticket.id)
        return true
    }

    private func keep(_ pdf: Data, for id: UUID) {
        try? pdf.write(to: documentURL(id), options: .atomic)
        guard let i = tickets.firstIndex(where: { $0.id == id }) else { return }
        tickets[i].rtl?.passes = RtlTicketPdf.passes(in: pdf)
        save()
    }

    /// RTL's own PDF, if it's here.
    func document(_ ticket: Ticket) -> URL? {
        let url = documentURL(ticket.id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func documentURL(_ id: UUID) -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("ticket-\(id.uuidString).pdf")
    }

    func remove(_ ticket: Ticket) {
        tickets.removeAll { $0.id == ticket.id }
        try? FileManager.default.removeItem(at: documentURL(ticket.id))
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([Ticket].self, from: data) else { return }
        tickets = list
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tickets) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

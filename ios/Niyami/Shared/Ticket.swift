//
//  Ticket.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import Foundation

/// A ticket bought in the app — a flight, bus or ferry — kept on-device so it
/// shows on the home page and opens without a connection.
struct Ticket: Identifiable, Codable, Equatable {
    var id = UUID()
    var origin: String
    var destination: String
    var cityFrom: String
    var cityTo: String
    var airline: String
    var reference: String
    /// The day of the flight, or when a bus or ferry ticket was bought.
    var date: Date
    var priceText: String
    /// Set for buses and ferries.
    var rtl: RtlTicket?

    var dateText: String {
        let f = DateFormatter(); f.dateFormat = "d MMM yyyy"
        return f.string(from: date)
    }

    /// Nothing says whether a ticket was used, only until when it can be.
    var isOver: Bool {
        if let rtl { return rtl.until.map { $0 < Date() } ?? false }
        return date < Calendar.current.startOfDay(for: Date())
    }

    var kind: TicketKind {
        guard let rtl else { return .flight }
        return rtl.service == .bus ? .bus : .ferry
    }

    /// Where it goes, or just what it is when that isn't known.
    var trip: String {
        if !cityTo.isEmpty { return cityTo }
        return rtl.map { "\($0.service.title) ticket" } ?? destination
    }

    /// The day of a flight; how long a bus or ferry ticket can be used.
    var validity: String {
        guard let rtl else { return dateText }
        let format = DateFormatter()
        format.timeZone = TimeZone(identifier: "Indian/Maldives")
        format.dateFormat = "d MMM"
        return rtl.until.map { "Valid to \(format.string(from: $0))" } ?? "Bought \(format.string(from: date))"
    }
}

//
//  Ticket.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import Foundation

/// A booked flight, kept on-device so it shows in the wallet after purchase.
struct Ticket: Identifiable, Codable, Equatable {
    var id = UUID()
    var origin: String
    var destination: String
    var cityFrom: String
    var cityTo: String
    var airline: String
    var reference: String
    var date: Date
    var priceText: String

    var dateText: String {
        let f = DateFormatter(); f.dateFormat = "d MMM yyyy"
        return f.string(from: date)
    }
}

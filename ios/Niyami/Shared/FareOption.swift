//
//  FareOption.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import Foundation

/// One priced offer from `business.Availability.recommendationList`.
struct FareOption: Identifiable {
    let id = UUID()
    let recoId: String
    let flightId: String?
    let amount: Double
    let currency: String
    let routeLabel: String
    let seatsLeft: Int?
    var origin: String = ""
    var destination: String = ""
    var cityFrom: String = ""
    var cityTo: String = ""
    var airline: String = "Maldivian"
    // Optional, populated when the engine's segment times are parsed.
    var departTime: String = ""
    var arriveTime: String = ""
    var duration: String = ""

    var priceText: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        return "\(currency) \(formatter.string(from: amount as NSNumber) ?? String(amount))"
    }

    /// Just the numeric part, for the price pill (currency shown separately).
    var amountText: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: amount as NSNumber) ?? String(Int(amount))
    }
}

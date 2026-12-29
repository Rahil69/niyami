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

    var priceText: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        return "\(currency) \(formatter.string(from: amount as NSNumber) ?? String(amount))"
    }
}

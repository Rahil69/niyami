//
//  TravelService.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// One service in the Niyami hub. Niyami is a multi-provider travel client, so
/// every way of getting around the Maldives is a service here — air, sea, road.
/// Adding a provider (RTL ferry, Avas, Malé taxi, …) is adding an entry; a
/// `live` service has a working flow, `soon` is a placeholder until it's built.
struct TravelService: Identifiable {
    enum Status { case live, soon }

    let id: String
    let name: String        // what the user picks: "Flights"
    let provider: String    // who runs it: "Maldivian"
    let systemImage: String
    let tint: Color         // element identifier (air / sea / road)
    let status: Status

    static let all: [TravelService] = [
        TravelService(id: "flights", name: "Flights", provider: "Maldivian",
                      systemImage: "airplane", tint: Theme.air, status: .live),
        TravelService(id: "ferry", name: "Ferry", provider: "RTL",
                      systemImage: "ferry.fill", tint: Theme.wave, status: .soon),
        TravelService(id: "taxi", name: "Taxi", provider: "Malé",
                      systemImage: "car.fill", tint: Theme.road, status: .soon),
    ]
}

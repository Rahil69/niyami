//
//  TravelService.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// One service in the Niyami hub. Niyami is a multi-provider travel client, so
/// every way of getting around the Maldives is a service here — air, sea, road.
/// Adding a provider is adding an entry; a `live` service has a working flow,
/// `soon` is a placeholder until it's built.
struct TravelService: Identifiable {
    enum Status { case live, soon }

    let id: String
    let name: String        // what the user picks: "Flights"
    let provider: String    // who runs it: "Maldivian"
    let systemImage: String
    let tint: Color
    let status: Status

    /// Brand logo asset name (drop a PNG/PDF with this name into the asset
    /// catalog and it appears automatically); `monogram` + `brand` are the
    /// fallback shown until the real logo is added.
    let logo: String
    let monogram: String
    let brand: Color

    static let all: [TravelService] = [
        TravelService(id: "flights", name: "Flights", provider: "Maldivian",
                      systemImage: "airplane", tint: Color(hex: 0xD81E05), status: .live,
                      logo: "logo-maldivian", monogram: "Q2", brand: Color(hex: 0xD81E05)),
        TravelService(id: "ferry", name: "Ferry", provider: "RTL",
                      systemImage: "ferry.fill", tint: Color(hex: 0x0B7285), status: .soon,
                      logo: "logo-rtl", monogram: "RTL", brand: Color(hex: 0x0B7285)),
        TravelService(id: "rides", name: "Rides", provider: "Avas",
                      systemImage: "car.fill", tint: Color(hex: 0x5B3DF5), status: .soon,
                      logo: "logo-avas", monogram: "Av", brand: Color(hex: 0x5B3DF5)),
    ]
}

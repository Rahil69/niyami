//
//  Traveller.swift
//  Moldy
//
//  Created by Yazak on 23-12-26.
//

import Foundation

/// One person the engine needs details for (from `business.TravellerList`).
struct TravellerInput: Identifiable {
    let engineId: String
    let typeCode: String   // ADT / CHD / INF
    let label: String      // singularLabel, e.g. "Adult"

    var id: String { engineId }

    // Names & contact (APIS page)
    var title = "MR"
    var firstName = ""
    var lastName = ""
    var nationality = "MV"
    var dateOfBirth = Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now

    // Travel document (DFSR page)
    var docType = "P"      // P passport / I id card
    var docNumber = ""
    var gender = "M"       // M / F
    var issuingCountry = "MV"
    var expiry = Calendar.current.date(byAdding: .year, value: 5, to: .now) ?? .now

    /// Children and infants may also need a birth date on the names page.
    var needsBirthDate: Bool { typeCode != "ADT" }

    static let titles = ["MR", "MRS", "MS", "MSTR", "MISS"]
}

struct ContactInfo {
    var email = ""
    var mobileDialCode = "960"
    var mobile = ""
}

/// What the review (PURC) page tells us before we commit.
struct BookingSummary {
    var recLoc: String
    var priceText: String
}

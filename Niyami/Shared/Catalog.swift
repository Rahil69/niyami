//
//  Catalog.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import Foundation

/// An airport from the home page's network map (see docs/01-search.md).
struct Airport: Identifiable, Hashable {
    let code: String
    let name: String
    let country: String
    var id: String { code }
}

enum TripType: String, CaseIterable, Identifiable {
    case oneWay = "One-way"
    case round = "Return"

    var id: String { rawValue }

    /// The home form's `tid` value.
    var tid: String { self == .round ? "tid_sb" : "tid_ow" }
}

struct PassengerCounts: Equatable {
    var adults = 1
    var children = 0
    var infants = 0

    var total: Int { adults + children + infants }

    var summary: String {
        var parts = ["\(adults) adult\(adults == 1 ? "" : "s")"]
        if children > 0 { parts.append("\(children) child\(children == 1 ? "" : "ren")") }
        if infants > 0 { parts.append("\(infants) infant\(infants == 1 ? "" : "s")") }
        return parts.joined(separator: ", ")
    }
}

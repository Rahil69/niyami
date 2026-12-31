//
//  Traveller.swift
//  Niyami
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

// MARK: - Validation
//
// Baseline validation so malformed details don't reach (and get rejected by)
// the engine. The exact per-market rules will be refined during design.

extension TravellerInput {
    var firstNameValid: Bool { Self.isLatinName(firstName) }
    var lastNameValid: Bool { Self.isLatinName(lastName) }
    var nationalityValid: Bool { Self.isISO2(nationality) }
    var issuingCountryValid: Bool { Self.isISO2(issuingCountry) }
    var docNumberValid: Bool {
        let t = docNumber.trimmingCharacters(in: .whitespaces)
        return t.count >= 4 && t.allSatisfy { ($0.isLetter || $0.isNumber) && $0.isASCII }
    }

    var isValid: Bool {
        firstNameValid && lastNameValid && nationalityValid
            && issuingCountryValid && docNumberValid
    }

    /// Latin letters plus spaces, hyphens and apostrophes (the engine wants
    /// Latin names), at least two characters.
    static func isLatinName(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { return false }
        return t.allSatisfy { ($0.isLetter && $0.isASCII) || $0 == " " || $0 == "-" || $0 == "'" }
    }

    /// ISO alpha-2 country/nationality code: exactly two ASCII letters.
    static func isISO2(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespaces)
        return t.count == 2 && t.allSatisfy { $0.isLetter && $0.isASCII }
    }
}

struct ContactInfo {
    var email = ""
    var mobileDialCode = "960"
    var mobile = ""

    var emailValid: Bool {
        let t = email.trimmingCharacters(in: .whitespaces)
        // Simple shape check: something@something.tld, no spaces.
        guard let at = t.firstIndex(of: "@"), at != t.startIndex else { return false }
        let domain = t[t.index(after: at)...]
        return !domain.isEmpty && domain.contains(".") && !t.contains(" ")
            && domain.last != "." && !domain.hasPrefix(".")
    }
    var dialCodeValid: Bool {
        let d = mobileDialCode.filter(\.isNumber)
        return d.count >= 1 && d.count <= 4 && d == mobileDialCode.trimmingCharacters(in: .whitespaces)
    }
    var mobileValid: Bool {
        let d = mobile.filter(\.isNumber)
        return d.count >= 5 && d.count <= 15
    }

    var isValid: Bool { emailValid && dialCodeValid && mobileValid }
}

/// What the review (PURC) page tells us before we commit.
struct BookingSummary {
    var recLoc: String
    var priceText: String
}

// MARK: - Choices

extension TravellerInput {
    static let titleChoices = titles.map { Choice(value: $0, title: $0) }
    static let genderChoices = [Choice(value: "M", title: "Male"), Choice(value: "F", title: "Female")]
    static let documentChoices = [Choice(value: "P", title: "Passport"), Choice(value: "I", title: "ID card")]
}

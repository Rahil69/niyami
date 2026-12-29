//
//  SavedPassenger.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import Foundation

/// A reusable traveller the user has saved on-device, to autofill the passenger
/// form for people they book for often. Stored locally only — it never leaves
/// the device and is not sent anywhere until it's used to fill a real booking.
struct SavedPassenger: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = "MR"
    var firstName = ""
    var lastName = ""
    var nationality = "MV"
    var dateOfBirth = Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now
    var docType = "P"
    var docNumber = ""
    var gender = "M"
    var issuingCountry = "MV"
    var expiry = Calendar.current.date(byAdding: .year, value: 5, to: .now) ?? .now

    // Optional saved contact (reused to fill the booking's contact section).
    var email = ""
    var mobileDialCode = "960"
    var mobile = ""

    var displayName: String {
        let name = "\(firstName) \(lastName)".trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Unnamed passenger" : name
    }

    /// Two saved passengers are "the same person" when name + document match
    /// (case-insensitive). Used to update instead of adding a duplicate.
    func sameIdentity(as other: SavedPassenger) -> Bool {
        func norm(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespaces).lowercased()
        }
        return norm(firstName) == norm(other.firstName)
            && norm(lastName) == norm(other.lastName)
            && norm(docNumber) == norm(other.docNumber)
    }
}

extension SavedPassenger {
    /// Build a saved passenger from a filled-in traveller (and optionally the
    /// booking contact), dropping the engine-specific identity.
    init(from t: TravellerInput, contact: ContactInfo? = nil) {
        self.init(
            title: t.title, firstName: t.firstName, lastName: t.lastName,
            nationality: t.nationality, dateOfBirth: t.dateOfBirth,
            docType: t.docType, docNumber: t.docNumber, gender: t.gender,
            issuingCountry: t.issuingCountry, expiry: t.expiry,
            email: contact?.email ?? "",
            mobileDialCode: contact?.mobileDialCode ?? "960",
            mobile: contact?.mobile ?? ""
        )
    }
}

extension TravellerInput {
    /// Copy a saved passenger's personal details into this traveller, keeping
    /// the engine identity (engineId / typeCode / label) this booking needs.
    mutating func apply(_ s: SavedPassenger) {
        title = s.title
        firstName = s.firstName
        lastName = s.lastName
        nationality = s.nationality
        dateOfBirth = s.dateOfBirth
        docType = s.docType
        docNumber = s.docNumber
        gender = s.gender
        issuingCountry = s.issuingCountry
        expiry = s.expiry
    }
}

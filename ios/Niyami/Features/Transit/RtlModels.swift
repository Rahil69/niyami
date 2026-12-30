//
//  RtlModels.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//
//  Swift port of the Android `rtl/domain` models (RTL = rtl.mv, the Maldives'
//  public bus and ferry operator). RTL has no public API; these mirror the
//  shapes its website asks for. Kept free of UIKit/engine so it stays testable.
//

import Foundation
import CoreLocation

/// RTL runs three services. `ticketURL` is where its site sells each one.
enum RtlService: String, Codable, CaseIterable, Identifiable {
    case bus = "bus"
    case harbourFerry = "harbour-ferry"
    case atollFerry = "atoll-ferry"

    var id: String { rawValue }

    var ticketURL: URL {
        switch self {
        case .bus:          return URL(string: "https://rtl.mv/#/busticket")!
        case .harbourFerry: return URL(string: "https://rtl.mv/#/ferryticket")!
        case .atollFerry:   return URL(string: "https://rtl.mv/#/ferrytime")!
        }
    }

    var title: String {
        switch self {
        case .bus:          return "Bus"
        case .harbourFerry: return "Harbour ferry"
        case .atollFerry:   return "Atoll ferry"
        }
    }
}

/// RTL's coordinate order is (lng, lat); keep it explicit to avoid swaps.
struct LngLat: Codable, Equatable, Hashable {
    var lng: Double
    var lat: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }

    func meters(to other: LngLat) -> Double {
        CLLocation(latitude: lat, longitude: lng)
            .distance(from: CLLocation(latitude: other.lat, longitude: other.lng))
    }
}

extension CLLocationCoordinate2D {
    var lngLat: LngLat { LngLat(lng: longitude, lat: latitude) }
}

/// A route. Its stops are always loaded with it.
struct TransitLine: Codable, Identifiable, Equatable {
    let id: String
    let service: RtlService
    /// What RTL calls it when asked about it.
    let code: String
    let number: String
    let name: String
    let area: String
    let color: String
    var fare: Double? = nil
    let stops: [LineStop]
    var zoneCode: String? = nil
}

struct LineStop: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let point: LngLat
    /// What's left today, as "19:45".
    let departures: [String]
}

/// The road a route follows, or straight lines between its stops when RTL has none.
struct LinePath: Equatable {
    let segments: [[LngLat]]
    let isApproximate: Bool
}

struct LineDetail: Equatable { let line: TransitLine; let path: LinePath }

struct Vehicle: Identifiable, Equatable { let id: String; let point: LngLat }
struct Arrival: Equatable { let stopId: String; let vehicleId: String; let minutes: Int }
struct LiveLine: Equatable { let vehicles: [Vehicle]; let arrivals: [Arrival] }

struct Stop: Identifiable, Equatable {
    let id: String
    let name: String
    let point: LngLat
    let service: RtlService
    let area: String
    let lineIds: [String]
}

struct StopCall: Equatable { let line: TransitLine; let departures: [String] }
struct StopBoard: Equatable { let stop: Stop; let calls: [StopCall] }

struct Place: Codable, Equatable { let code: String; let name: String }
struct Fare: Codable, Equatable { let from: String; let to: String; let fare: Double }

/// One kind of ticket on a line. Distance-priced tickets carry `places`/`fares`.
struct TicketType: Equatable {
    let code: String
    let name: String
    let fare: Double?
    let places: [Place]
    let fares: [Fare]
}

struct Tickets: Equatable { let maxTickets: Int; let types: [TicketType] }

struct TicketOrder: Equatable {
    let lineId: String
    let ticketType: String
    let count: Int
    let email: String
    var from: String? = nil
    var to: String? = nil
}

/// A placed (real) RTL order and where it's paid — a BML card link, paid
/// natively by `BmlCardPayClient`, exactly like a Maldivian flight.
struct PlacedOrder: Equatable {
    let bookingId: String
    let paymentURL: String
}

// MARK: - Atoll ferry schedules

struct Leg: Codable, Equatable { let from: String; let departs: String; let to: String; let arrives: String }

/// One sailing of an atoll ferry, repeated on each of its days.
struct FerryTrip: Codable, Equatable {
    /// As RTL writes them: "SUN" to "SAT".
    let days: [String]
    /// As "2026-10-01".
    let effectiveFrom: String
    let legs: [Leg]
}

struct FerrySchedules: Equatable { let byLine: [String: [FerryTrip]]; let unavailableAreas: [String] }

struct SailingStop: Equatable {
    let code: String?
    let name: String?
    let point: LngLat?
    let arrival: String?
    let departure: String?
}

struct LiveFerry: Identifiable, Equatable {
    let id: String
    let zone: String?
    let route: String?
    let stops: [SailingStop]
}

struct SailingArrival: Equatable { let stopCode: String; let eta: String }
struct FerryTracking: Equatable { let boats: [Vehicle]; let arrivals: [SailingArrival] }

//
//  FlightTrips.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import Foundation

/// Reads the flights of an existing booking from the airline's page (`RTPL`).
/// That page was never captured, so this looks for flights by what the engine
/// calls them elsewhere rather than by where they are.
enum FlightTrips {
    struct Trip: Equatable {
        var origin: String
        var destination: String
        var departs: Date
        var lands: Date
        var numbers: [String]
    }

    /// One per direction: a connection is one trip, a return is two.
    static func read(_ business: JSONValue?) -> [Trip] {
        guard let business else { return [] }
        var flights: [Trip] = []
        collect(business, into: &flights)
        // The same flight can be listed for each traveller.
        var known: [Trip] = []
        for flight in flights.sorted(by: { $0.departs < $1.departs })
        where !known.contains(where: { $0.origin == flight.origin && $0.destination == flight.destination && $0.departs == flight.departs }) {
            known.append(flight)
        }
        return known.reduce(into: []) { trips, flight in
            if let last = trips.last, last.destination == flight.origin, last.origin != flight.destination,
               flight.departs.timeIntervalSince(last.lands) < 12 * 60 * 60 {
                trips[trips.count - 1].destination = flight.destination
                trips[trips.count - 1].lands = flight.lands
                trips[trips.count - 1].numbers += flight.numbers
            } else {
                trips.append(flight)
            }
        }
    }

    private static func collect(_ value: JSONValue, into flights: inout [Trip]) {
        if let flight = flight(value) { flights.append(flight); return }
        if let list = value.array { for item in list { collect(item, into: &flights) } }
        if let object = value.object { for item in object.values { collect(item, into: &flights) } }
    }

    private static func flight(_ value: JSONValue) -> Trip? {
        guard value["flightNumber"] != nil,
              let from = value["beginLocation"]?["locationCode"]?.string, let to = value["endLocation"]?["locationCode"]?.string,
              let departs = date(value["beginDate"]) else { return nil }
        let number = [value["airline"]?["code"]?.string, value["flightNumber"]?.coercedString].compactMap { $0 }.joined(separator: " ")
        return Trip(origin: from, destination: to, departs: departs, lands: date(value["endDate"]) ?? departs, numbers: [number])
    }

    /// As "Jan 10, 2027, 12:35:00 AM", local to the airport. Kept as that same day
    /// and time wherever the phone is.
    private static func date(_ value: JSONValue?) -> Date? {
        guard let text = value?.string?.replacingOccurrences(of: "\u{202F}", with: " ") else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        for pattern in ["MMM d, yyyy, h:mm:ss a", "MMM d, yyyy h:mm:ss a", "yyyyMMddHHmm"] {
            format.dateFormat = pattern
            if let date = format.date(from: text) { return date }
        }
        return nil
    }

    #if DEBUG
    /// What a page has, by name and without any values, to teach `read` a new layout.
    static func outline(_ value: JSONValue, depth: Int = 0) -> String {
        if let list = value.array { return "[" + (list.first.map { outline($0, depth: depth) } ?? "") + "]" }
        guard let object = value.object else { return "" }
        guard depth < 7 else { return "{…}" }
        return "{" + object.keys.sorted().map { $0 + (object[$0].map { outline($0, depth: depth + 1) } ?? "") }.joined(separator: " ") + "}"
    }
    #endif
}

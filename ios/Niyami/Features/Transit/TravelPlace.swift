//
//  TravelPlace.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import Foundation

/// Somewhere From / To can be: an island, or a single stop where the buses never
/// leave the island. Shown by its three-letter code.
struct TravelPlace: Identifiable, Equatable {
    let id: String
    let code: String
    let name: String
    let stops: [Stop]
    /// The island it is, or is part of; nil for a single stop.
    var island: String? = nil

    func isServed(by line: TransitLine) -> Bool {
        line.stops.contains { s in stops.contains { $0.id == s.id } }
    }

    /// Where to get on `line` here: the closest of its stops to you, leaving out
    /// those on the wrong side of the road, where the bus comes back through here
    /// before it gets to `destination`.
    func boarding(_ line: TransitLine, near here: LngLat, toward destination: TravelPlace?) -> Stop? {
        let mine = Set(stops.map(\.id))
        let theirs = destination == self ? [] : Set(destination?.stops.map(\.id) ?? [])
        let route = line.stops.map(\.id)

        func goesStraight(from start: Int, pastTheEnd: Bool) -> Bool {
            var hasLeft = false
            for step in 1..<max(route.count, 2) {
                if !pastTheEnd, start + step >= route.count { return false }
                let id = route[(start + step) % route.count]
                if theirs.contains(id) { return true }
                if !mine.contains(id) { hasLeft = true } else if hasLeft { return false }
            }
            return false
        }

        let onLine = route.indices.filter { mine.contains(route[$0]) }
        var straight = onLine.filter { goesStraight(from: $0, pastTheEnd: false) }
        // Routes run round and round, but staying on through the end is a last resort.
        if straight.isEmpty { straight = onLine.filter { goesStraight(from: $0, pastTheEnd: true) } }
        let ids = Set((straight.isEmpty ? onLine : straight).map { route[$0] })
        return stops.filter { ids.contains($0.id) }
            .min { $0.point.meters(to: here) < $1.point.meters(to: here) }
    }
}

/// The islands RTL's routes run between. RTL prices some trips by island but never
/// says which island a stop is on, so that's worked out from where the stop is.
struct Island {
    let code: String
    let name: String
    /// Shared by the parts of one island that is listed in parts.
    let island: String
    private let contains: (LngLat) -> Bool

    private init(code: String, name: String, island: String? = nil, contains: @escaping (LngLat) -> Bool) {
        self.code = code
        self.name = name
        self.island = island ?? name
        self.contains = contains
    }

    static func at(_ p: LngLat, area: String) -> Island? { all(in: area).first { $0.contains(p) } }

    /// In travel order. The first that contains a point wins, so each only needs
    /// the edge it shares with the next.
    static func all(in area: String) -> [Island] {
        if area.hasPrefix("Greater Mal") { return greaterMale }   // spelt two ways
        switch area {
        case "Addu City": return addu
        case "Laamu": return laamu
        default: return []
        }
    }

    private static let greaterMale = [
        Island(code: "THL", name: "Thilafushi") { $0.lng < 73.453 },
        Island(code: "GUL", name: "Gulhifalhu") { $0.lng < 73.470 },
        Island(code: "VML", name: "Villimalé") { $0.lng < 73.495 },
        Island(code: "MLE", name: "Malé") { $0.lat < 4.1805 && $0.lng < 73.5205 },
        Island(code: "VIA", name: "Hulhulé (Airport)") { $0.lat < 4.2065 },
        // Different routes at different fares; no stop is within 100 m of the line.
        Island(code: "HM1", name: "Hulhumalé Phase 1", island: "Hulhumalé") { $0.lat < 4.2222 },
        Island(code: "HM2", name: "Hulhumalé Phase 2", island: "Hulhumalé") { _ in true },
    ]

    // One road joins these five from east to west. Hulhumeedhoo is across the lagoon.
    private static let addu = [
        Island(code: "GAN", name: "Gan") { $0.lng > 73.1435 && $0.lng < 73.18 },
        Island(code: "FEY", name: "Feydhoo") { $0.lng > 73.1325 && $0.lng < 73.18 },
        Island(code: "MFE", name: "M-Feydhoo") { $0.lng > 73.1240 && $0.lng < 73.18 },
        Island(code: "MAR", name: "Maradhoo") { $0.lng > 73.1000 && $0.lng < 73.18 },
        Island(code: "HIT", name: "Hithadhoo") { $0.lng <= 73.1000 },
    ]

    // Likewise from north to south; Isdhoo and Kalaidhoo, further north, are apart.
    private static let laamu = [
        Island(code: "GAN", name: "Gan") { $0.lat > 1.89 && $0.lat < 2.0 },
        Island(code: "MND", name: "Maandhoo") { $0.lat > 1.867 && $0.lat < 2.0 },
        Island(code: "KDO", name: "Kadhdhoo (Airport)") { $0.lat > 1.850 && $0.lat < 2.0 },
        Island(code: "FON", name: "Fonadhoo") { $0.lat <= 1.850 },
    ]

    /// "S.Maradhoofeydhoo" and "M-Feydhoo" are the same place.
    static func key(_ name: String) -> String {
        var s = name
        if let dot = s.firstIndex(of: "."), s.distance(from: s.startIndex, to: dot) <= 2 {
            s = String(s[s.index(after: dot)...])
        }
        if let bracket = s.firstIndex(of: "(") { s = String(s[..<bracket]) }
        let key = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .filter(\.isLetter).lowercased()
        return key == "mfeydhoo" ? "maradhoofeydhoo" : key
    }
}

enum TravelPlaces {
    /// Everywhere the routes from your nearest stop lead, directly or by changing.
    static func reachable(from here: LngLat, lines all: [TransitLine]) -> [TravelPlace] {
        let nearest = all.flatMap { line in line.stops.map { (line: line, meters: $0.point.meters(to: here)) } }
            .min { $0.meters < $1.meters }
        guard let area = nearest?.line.area, let first = nearest?.line else { return [] }
        let local = all.filter { $0.area == area }

        // Grow from the nearest route through every route that shares a place with it.
        func nodes(_ line: TransitLine) -> Set<String> {
            Set(line.stops.map { Island.at($0.point, area: area)?.code ?? $0.id })
        }
        var reached = nodes(first)
        var grew = true
        while grew {
            grew = false
            for line in local {
                let n = nodes(line)
                if !n.isDisjoint(with: reached), !n.isSubset(of: reached) { reached.formUnion(n); grew = true }
            }
        }

        let stops = RtlReply.stops(of: local.filter { !nodes($0).isDisjoint(with: reached) })
        let islands = Island.all(in: area).filter { reached.contains($0.code) }
        if islands.count > 1, islands.count == reached.count {
            return islands.map { island in
                TravelPlace(id: "\(area)-\(island.code)", code: island.code, name: island.name,
                            stops: stops.filter { Island.at($0.point, area: area)?.code == island.code },
                            island: island.island)
            }
        }
        let codes = StopCodes.assign(to: stops)
        return stops.map { TravelPlace(id: $0.id, code: codes[$0.id] ?? "", name: $0.name, stops: [$0]) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

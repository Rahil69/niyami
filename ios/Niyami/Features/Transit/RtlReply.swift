//
//  RtlReply.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//
//  Reads RTL's JSON replies (bus slice). Port of the Android `RtlReplies`.
//  RTL returns numbers as strings in some fields and as numbers in others, so
//  every numeric read accepts both. Anything required but missing is dropped.
//

import Foundation

enum RtlReply {
    private static let defaultColor = "#0b57d0"

    // MARK: - Field helpers (lenient, like the Kotlin JsonElement helpers)

    private static func obj(_ v: Any?) -> [String: Any]? { v as? [String: Any] }
    private static func array(_ v: Any?) -> [Any] { v as? [Any] ?? [] }

    private static func str(_ d: [String: Any], _ key: String) -> String? {
        if let s = d[key] as? String { return s }
        if let n = d[key] as? NSNumber { return n.stringValue }
        return nil
    }

    private static func dbl(_ d: [String: Any], _ key: String) -> Double? {
        if let n = d[key] as? NSNumber { return n.doubleValue }
        if let s = d[key] as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func point(_ d: [String: Any]) -> LngLat? {
        guard let lat = dbl(d, "latitude"), let lng = dbl(d, "longitude") else { return nil }
        return LngLat(lng: lng, lat: lat)
    }

    private static func isHexColor(_ s: String) -> Bool {
        s.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil
    }

    /// Sorts "R2" before "R10": digit runs compare as numbers, letters as text.
    static func naturalLess(_ a: String, _ b: String) -> Bool {
        func parts(_ s: String) -> [String] {
            var out: [String] = []
            var cur = ""
            var curDigit: Bool? = nil
            for ch in s {
                let d = ch.isNumber
                if curDigit == nil || curDigit == d { cur.append(ch) }
                else { out.append(cur); cur = String(ch) }
                curDigit = d
            }
            if !cur.isEmpty { out.append(cur) }
            return out
        }
        let (l, r) = (parts(a), parts(b))
        for i in 0..<min(l.count, r.count) {
            let x = l[i], y = r[i]
            if let xn = Int(x), let yn = Int(y) {
                if xn != yn { return xn < yn }
            } else if Int(x) != nil {
                return true
            } else if Int(y) != nil {
                return false
            } else if x.lowercased() != y.lowercased() {
                return x.lowercased() < y.lowercased()
            }
        }
        return l.count < r.count
    }

    // MARK: - Lines

    private static func lineStop(_ service: RtlService, _ s: [String: Any]) -> LineStop? {
        guard let p = point(s), let code = str(s, "code") else { return nil }
        let departures = array(s["timings"]).compactMap(obj)
            .sorted { (dbl($0, "order") ?? 0) < (dbl($1, "order") ?? 0) }
            .compactMap { t -> String? in
                guard let timing = str(t, "timing"), !timing.isEmpty else { return nil }
                return String(timing.prefix(5))
            }
        return LineStop(id: "\(service.rawValue)-\(code)", name: (str(s, "name") ?? "").trimmed, point: p, departures: departures)
    }

    private static func makeLine(_ service: RtlService, _ route: [String: Any],
                                 stopsKey: String, area: String?) -> TransitLine? {
        guard let code = str(route, "code") else { return nil }
        let stops = array(route[stopsKey]).compactMap(obj)
            .sorted { (dbl($0, "order") ?? 0) < (dbl($1, "order") ?? 0) }
            .compactMap { lineStop(service, $0) }
        let color = str(route, "color").flatMap { isHexColor($0) ? $0 : nil } ?? defaultColor
        return TransitLine(
            id: "\(service.rawValue)-\(code)",
            service: service,
            code: code,
            number: (str(route, "routeNumber") ?? "").trimmed,
            name: (str(route, "name") ?? "").trimmed,
            area: (area ?? str(route, "depotName") ?? "").trimmed,
            color: color,
            fare: dbl(route, "fare"),
            stops: stops,
            zoneCode: nil
        )
    }

    private static func sortLines(_ lines: [TransitLine]) -> [TransitLine] {
        lines.filter { !$0.stops.isEmpty }.sorted { naturalLess($0.number, $1.number) }
    }

    static func buses(_ data: [String: Any]) -> [TransitLine] {
        var groups: [[Any]] = [array(data["routeResponse"])]
        for g in array(data["atollRouteResponse"]).compactMap(obj) {
            groups.append(array(g["routeResponse"]))
        }
        return groups.flatMap { group in
            sortLines(group.compactMap(obj).compactMap { makeLine(.bus, $0, stopsKey: "busRouteStopList", area: nil) })
        }
    }

    /// Harbour ferries — the endpoint returns a bare array of routes.
    static func harbourFerries(_ data: Any) -> [TransitLine] {
        sortLines(array(data).compactMap(obj).compactMap {
            makeLine(.harbourFerry, $0, stopsKey: "stopList", area: "Greater Malé")
        })
    }

    // MARK: - Road shape, live buses, arrivals

    static func shape(_ data: [String: Any]) -> [[LngLat]] {
        guard let road = obj(data["roadShape"]) else { return [] }
        func round6(_ v: Any?) -> Double {
            let d = (v as? NSNumber)?.doubleValue ?? Double((v as? String) ?? "") ?? 0
            return (d * 1e6).rounded() / 1e6
        }
        func part(_ coords: Any?) -> [LngLat] {
            array(coords).compactMap { pair in
                let p = array(pair)
                guard p.count >= 2 else { return nil }
                return LngLat(lng: round6(p[0]), lat: round6(p[1]))
            }
        }
        return array(road["features"]).compactMap(obj).flatMap { feature -> [[LngLat]] in
            guard let geometry = obj(feature["geometry"]) else { return [] }
            switch str(geometry, "type") {
            case "LineString":      return [part(geometry["coordinates"])]
            case "MultiLineString": return array(geometry["coordinates"]).map(part)
            default:                return []
            }
        }
    }

    static func vehicles(_ data: [String: Any]) -> [Vehicle] {
        array(data["busList"]).compactMap(obj).compactMap { bus in
            guard let p = point(bus), let code = str(bus, "busCode") else { return nil }
            return Vehicle(id: code, point: p)
        }
    }

    static func arrivals(_ data: [String: Any]) -> [Arrival] {
        array(data["eta"]).compactMap(obj).compactMap { item -> Arrival? in
            guard let eta = str(item, "eta")?.trimmed, let stopCode = str(item, "stopCode"),
                  let busCode = str(item, "busCode") else { return nil }
            let minutes: Int
            if let m = eta.range(of: "^(\\d+)\\s*min", options: [.regularExpression, .caseInsensitive]) {
                minutes = Int(eta[m].filter(\.isNumber)) ?? 0
            } else if eta.lowercased().hasPrefix("entering") {
                minutes = 0
            } else {
                return nil
            }
            return Arrival(stopId: "bus-\(stopCode)", vehicleId: busCode, minutes: minutes)
        }.sorted { $0.minutes < $1.minutes }
    }

    // MARK: - Tickets & order

    static func tickets(_ data: [String: Any]) -> Tickets {
        let types = array(data["products"]).compactMap(obj).compactMap { product -> TicketType? in
            let byDistance = obj(product["distanceFareComponent"]) ?? [:]
            let fares = array(byDistance["distanceFareMapping"]).compactMap(obj).compactMap { m -> Fare? in
                guard let from = str(m, "sourceCode"), let to = str(m, "destinationCode"),
                      let fare = dbl(m, "fare") else { return nil }
                return Fare(from: from, to: to, fare: fare)
            }
            let fare = dbl(product, "fare")
            guard fare != nil || !fares.isEmpty, let code = str(product, "code") else { return nil }
            let places = array(byDistance["islandList"]).compactMap(obj).compactMap { p -> Place? in
                guard let code = str(p, "code"), let label = str(p, "label") else { return nil }
                return Place(code: code, name: label.trimmed)
            }
            return TicketType(code: code, name: (str(product, "label") ?? "").trimmed,
                              fare: fare, places: places, fares: fares)
        }
        let most = Int(dbl(obj(data["afcConstants"]) ?? [:], "maxNoOfPasngrsPerBooking") ?? 0)
        return Tickets(maxTickets: most, types: types)
    }

    /// RTL's booking id, raw (it comes back as a number or a string). Pass this
    /// same value back when asking for the payment page.
    static func bookingId(_ data: [String: Any]) -> Any? {
        guard let v = data["bookingId"], !(v is NSNull) else { return nil }
        return v
    }

    static func paymentURL(_ data: [String: Any]) -> String? {
        guard let url = str(data, "url"), let parsed = URL(string: url),
              parsed.scheme == "https", !(parsed.host ?? "").isEmpty else { return nil }
        return url
    }

    static func stringValue(_ raw: Any?) -> String {
        if let n = raw as? NSNumber { return n.stringValue }
        if let s = raw as? String { return s }
        return raw.map { "\($0)" } ?? ""
    }

    // MARK: - Stops derived from lines

    static func stops(of lines: [TransitLine]) -> [Stop] {
        var order: [String] = []
        var byId: [String: (stop: LineStop, line: TransitLine, lineIds: [String])] = [:]
        for line in lines {
            for s in line.stops {
                if var e = byId[s.id] {
                    if !e.lineIds.contains(line.id) { e.lineIds.append(line.id) }
                    byId[s.id] = e
                } else {
                    byId[s.id] = (s, line, [line.id])
                    order.append(s.id)
                }
            }
        }
        return order.compactMap { id in
            guard let e = byId[id] else { return nil }
            return Stop(id: e.stop.id, name: e.stop.name, point: e.stop.point,
                        service: e.line.service, area: e.line.area, lineIds: e.lineIds)
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

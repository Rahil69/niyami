//
//  RtlClient.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//
//  Swift port of the Android `rtl/data` client, for the bus slice: routes,
//  road shapes, live buses and stop boards from rtl.mv's booking backend.
//  RTL has no public API; the app talks to it directly. Values arrive as
//  strings or numbers interchangeably, so the readers accept both.
//

import Foundation

enum TransportError: LocalizedError, Equatable {
    case offline, unexpected, noRoute, noStop

    var errorDescription: String? {
        switch self {
        case .offline:    return "Can't reach RTL. Check your connection and try again."
        case .unexpected: return "RTL sent back something we couldn't read."
        case .noRoute:    return "That route couldn't be found."
        case .noStop:     return "That stop couldn't be found."
        }
    }
}

/// What the RTL screens depend on. A fake conforming to this is injected in tests
/// so they never hit the live backend.
protocol RtlTransport: Sendable {
    func busLines() async throws -> [TransitLine]
    func ferryLines() async throws -> [TransitLine]
    func line(_ id: String) async throws -> LineDetail
    func liveLine(_ id: String) async throws -> LiveLine
    func stop(_ id: String) async throws -> StopBoard
    func tickets(_ lineId: String) async throws -> Tickets
    /// Places a REAL order with RTL and returns its BML payment link. Never retried.
    func buy(_ order: TicketOrder) async throws -> PlacedOrder
    /// Live bus positions for several routes at once (best effort; empty on failure).
    func liveBuses(_ lineIds: [String]) async -> [String: [Vehicle]]
}

actor RtlClient: RtlTransport {
    private static let base = "https://bo.rtl.mv:4455/maldives/api/booking"
    private let session: URLSession

    private var linesCache: (value: [TransitLine], at: Date)?
    private var ferryCache: (value: [TransitLine], at: Date)?
    private static let linesTTL: TimeInterval = 120

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
    }

    // MARK: - HTTP

    /// GET when `body` is nil, POST JSON otherwise — mirroring the Android `Http`.
    private func request(_ path: String, body: [String: Any]? = nil, timeout: TimeInterval = 15) async throws -> Any {
        let urlString = path.hasPrefix("https:") ? path : Self.base + path
        guard let url = URL(string: urlString) else { throw TransportError.unexpected }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw TransportError.offline
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw TransportError.offline
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw TransportError.unexpected
        }
        return json
    }

    // MARK: - Transport

    func busLines() async throws -> [TransitLine] {
        if let c = linesCache, Date().timeIntervalSince(c.at) < Self.linesTTL { return c.value }
        let root = try await request("/v2/bus/routedetails")
        guard let obj = root as? [String: Any] else { throw TransportError.unexpected }
        let lines = RtlReply.buses(obj)
        linesCache = (lines, Date())
        return lines
    }

    func ferryLines() async throws -> [TransitLine] {
        if let c = ferryCache, Date().timeIntervalSince(c.at) < Self.linesTTL { return c.value }
        let root = try await request("/v1/vessel/routedetails")
        let lines = RtlReply.harbourFerries(root)
        ferryCache = (lines, Date())
        return lines
    }

    private func findLine(_ id: String) async throws -> TransitLine {
        let pool = id.hasPrefix("harbour-ferry-") ? try await ferryLines() : try await busLines()
        guard let line = pool.first(where: { $0.id == id }) else { throw TransportError.noRoute }
        return line
    }

    func line(_ id: String) async throws -> LineDetail {
        let line = try await findLine(id)
        var segments: [[LngLat]] = []
        if line.service == .bus,
           let shape = try? await request("/v2/bus/roadshape", body: ["routeCode": line.code]) as? [String: Any] {
            segments = RtlReply.shape(shape)
        }
        if segments.isEmpty {
            return LineDetail(line: line, path: LinePath(segments: [line.stops.map(\.point)], isApproximate: true))
        }
        return LineDetail(line: line, path: LinePath(segments: segments, isApproximate: false))
    }

    func liveLine(_ id: String) async throws -> LiveLine {
        let line = try await findLine(id)
        let body = ["routeCode": line.code]
        async let vehiclesTask = positions(body: body)
        async let arrivalsTask = arrivals(body: body)
        let vehicles = (try? await vehiclesTask) ?? []
        let arrivals = (try? await arrivalsTask) ?? []
        return LiveLine(vehicles: vehicles, arrivals: arrivals)
    }

    private func positions(body: [String: Any]) async throws -> [Vehicle] {
        // The endpoint RTL's own app uses, with its website's as a fallback.
        if let a = try? await request("/v3/bus/livedata", body: body, timeout: 5) as? [String: Any] {
            return RtlReply.vehicles(a)
        }
        guard let b = try await request("/v1/bus/livecoordinates", body: body, timeout: 5) as? [String: Any] else {
            return []
        }
        return RtlReply.vehicles(b)
    }

    private func arrivals(body: [String: Any]) async throws -> [Arrival] {
        guard let a = try await request("/v1/bus/eta", body: body, timeout: 5) as? [String: Any] else { return [] }
        return RtlReply.arrivals(a)
    }

    func stop(_ id: String) async throws -> StopBoard {
        let lines = try await busLines()
        guard let stop = RtlReply.stops(of: lines).first(where: { $0.id == id }) else { throw TransportError.noStop }
        let calls = lines.compactMap { line -> StopCall? in
            let here = line.stops.filter { $0.id == id }
            guard !here.isEmpty else { return nil }
            let departures = Array(Set(here.flatMap(\.departures))).sorted()
            return StopCall(line: line, departures: departures)
        }
        return StopBoard(stop: stop, calls: calls)
    }

    func tickets(_ lineId: String) async throws -> Tickets {
        let line = try await findLine(lineId)
        let body: [String: Any] = ["routeCode": line.code, "deviceType": 1]
        guard let obj = try await request("/v1/bus/productdetails", body: body) as? [String: Any] else {
            throw TransportError.unexpected
        }
        return RtlReply.tickets(obj)
    }

    func buy(_ order: TicketOrder) async throws -> PlacedOrder {
        let line = try await findLine(order.lineId)
        var booking: [String: Any] = [
            "routeCode": line.code, "productCode": order.ticketType,
            "ticketCount": order.count, "email": order.email, "deviceType": 1,
        ]
        if let from = order.from, let to = order.to {
            booking["sourceCode"] = from
            booking["destinationCode"] = to
        }
        guard let b = try await request("/v2/bus/bookticket", body: booking) as? [String: Any],
              let rawId = RtlReply.bookingId(b) else { throw TransportError.unexpected }

        // A new card that isn't saved — what RTL's site sends for a guest.
        let payment: [String: Any] = ["bookingId": rawId, "tokenize": 0, "cardId": NSNull(), "paymentType": 1]
        guard let p = try await request("/v2/bus/payment", body: payment) as? [String: Any],
              let url = RtlReply.paymentURL(p) else { throw TransportError.unexpected }

        return PlacedOrder(bookingId: RtlReply.stringValue(rawId), paymentURL: url)
    }

    func liveBuses(_ lineIds: [String]) async -> [String: [Vehicle]] {
        let lines = ((try? await busLines()) ?? []).filter { lineIds.contains($0.id) }
        return await withTaskGroup(of: (String, [Vehicle]).self) { group in
            for line in lines {
                group.addTask {
                    let v = (try? await self.positions(body: ["routeCode": line.code])) ?? []
                    return (line.id, v)
                }
            }
            var out: [String: [Vehicle]] = [:]
            for await (id, vehicles) in group where !vehicles.isEmpty { out[id] = vehicles }
            return out
        }
    }
}

//
//  RtlStore.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import Observation
import CoreLocation

/// Holds RTL's routes for the UI. One per app; every screen shares what's loaded.
@MainActor
@Observable
final class RtlStore {
    static let shared = RtlStore()

    enum Phase: Equatable { case idle, loading, loaded, failed(String) }

    private let transport: RtlTransport
    private(set) var lines: [TransitLine] = []
    private(set) var phase: Phase = .idle
    private(set) var ferries: [TransitLine] = []
    private(set) var ferryPhase: Phase = .idle
    @ObservationIgnored private var ticketsByLine: [String: Tickets] = [:]

    private let busCache = LineCache(name: "buses")
    private let ferryCache = LineCache(name: "ferries")
    @ObservationIgnored private var refreshedAt: Date?

    init(transport: RtlTransport = RtlClient()) {
        self.transport = transport
        // Last time's routes stand in until this time's arrive.
        lines = busCache.read()
        ferries = ferryCache.read()
        if !lines.isEmpty { phase = .loaded }
        if !ferries.isEmpty { ferryPhase = .loaded }
    }

    var busLines: [TransitLine] { lines.filter { $0.service == .bus } }

    /// Called at launch and whenever RTL is opened, so timetables don't go stale.
    func refresh() async {
        if let refreshedAt, refreshedAt.timeIntervalSinceNow > -600 { return }
        refreshedAt = .now
        async let buses: Void = load()
        async let ferries: Void = loadFerries()
        _ = await (buses, ferries)
        if phase != .loaded || ferryPhase != .loaded { refreshedAt = nil }
    }

    /// Routes already there stay up while new ones load, and if they can't.
    func load() async {
        if lines.isEmpty { phase = .loading }
        do {
            lines = try await transport.busLines()
            phase = .loaded
            busCache.write(lines)
        } catch {
            guard lines.isEmpty else { return }
            phase = .failed((error as? TransportError)?.errorDescription ?? "Couldn't load RTL routes.")
        }
    }

    func loadFerries() async {
        if ferries.isEmpty { ferryPhase = .loading }
        do {
            ferries = try await transport.ferryLines()
            ferryPhase = .loaded
            ferryCache.write(ferries)
        } catch {
            guard ferries.isEmpty else { return }
            ferryPhase = .failed((error as? TransportError)?.errorDescription ?? "Couldn't load RTL ferries.")
        }
    }

    func line(_ id: String) async throws -> LineDetail { try await transport.line(id) }
    func liveLine(_ id: String) async throws -> LiveLine { try await transport.liveLine(id) }
    func stop(_ id: String) async throws -> StopBoard { try await transport.stop(id) }
    /// What's sold on a route. Kept once asked for, so a search can have it ready.
    @discardableResult
    func tickets(_ id: String) async throws -> Tickets {
        if let known = ticketsByLine[id] { return known }
        let tickets = try await transport.tickets(id)
        ticketsByLine[id] = tickets
        return tickets
    }
    func knownTickets(_ id: String) -> Tickets? { ticketsByLine[id] }
    func buy(_ order: TicketOrder) async throws -> PlacedOrder { try await transport.buy(order) }
    /// Several routes at once; any that don't answer are left out.
    func liveLines(_ ids: [String]) async -> [String: LiveLine] {
        await withTaskGroup(of: (String, LiveLine?).self) { [transport] group in
            for id in ids { group.addTask { (id, try? await transport.liveLine(id)) } }
            var live: [String: LiveLine] = [:]
            for await (id, line) in group { live[id] = line }
            return live
        }
    }

    // MARK: - Where you are

    /// Further than this from every stop means the service doesn't run where you
    /// are. Wide enough to span one area (Hulhumalé to Thilafushi), far too short
    /// to reach the next atoll.
    private static let reach: Double = 15_000

    func lines(_ mode: RtlMode) -> [TransitLine] { mode == .bus ? busLines : ferries }
    func phase(_ mode: RtlMode) -> Phase { mode == .bus ? phase : ferryPhase }
    func load(_ mode: RtlMode) async { if mode == .bus { await load() } else { await loadFerries() } }

    /// Whether ferries run where you are.
    func hasFerries(near coord: CLLocationCoordinate2D) -> Bool {
        let here = coord.lngLat
        return ferries.contains { $0.stops.contains { $0.point.meters(to: here) <= Self.reach } }
    }

    /// Where you can go from here, by RTL's own network. Greater Malé until there's
    /// a location.
    func places(_ mode: RtlMode, near coord: CLLocationCoordinate2D?) -> [TravelPlace] {
        TravelPlaces.reachable(from: (coord ?? maleCity).lngLat, lines: lines(mode))
    }

    /// Routes calling at both places. For a trip within one island, those that never
    /// leave it: they cost less than the ones passing through.
    func routes(_ mode: RtlMode, from: TravelPlace, to: TravelPlace) -> [TransitLine] {
        let both = lines(mode).filter { from.isServed(by: $0) && to.isServed(by: $0) }
        guard let island = from.island, island == to.island else { return both }
        let staying = both.filter { line in
            line.stops.allSatisfy { Island.at($0.point, area: line.area)?.island == island }
        }
        return staying.isEmpty ? both : staying
    }

    /// The place you're in, and a random one some route goes to from there.
    func suggestedTrip(_ mode: RtlMode, among places: [TravelPlace], near coord: CLLocationCoordinate2D?) -> (from: TravelPlace, to: TravelPlace)? {
        let here = (coord ?? maleCity).lngLat
        func distance(_ p: TravelPlace) -> Double { p.stops.map { $0.point.meters(to: here) }.min() ?? .infinity }
        guard let from = places.min(by: { distance($0) < distance($1) }) else { return nil }
        let reachable = places.filter { $0 != from && !routes(mode, from: from, to: $0).isEmpty }
        // Not just the stop across the road, when there's a choice.
        let further = reachable.filter { to in
            guard let a = from.stops.first?.point, let b = to.stops.first?.point else { return false }
            return a.meters(to: b) > 300
        }
        guard let to = further.randomElement() ?? reachable.randomElement() else { return nil }
        return (from, to)
    }
}

extension Color {
    /// RTL hands colours as "#rrggbb".
    init(rtlHex: String) {
        let s = rtlHex.hasPrefix("#") ? String(rtlHex.dropFirst()) : rtlHex
        self.init(hex: UInt(s, radix: 16) ?? 0x0B57D0)
    }
}

extension RtlStore {
    /// Without a location everything falls back to Greater Malé, which has them.
    var hasFerriesHere: Bool {
        if let here = LocationProvider.shared.coordinate { return hasFerries(near: here) }
        return !ferries.isEmpty
    }

    /// How much lower RTL's form sits than the flight one: its handle, and the
    /// Bus / Ferry switch when there is one.
    var formDrop: CGFloat { hasFerriesHere ? 56 : 14 }
}

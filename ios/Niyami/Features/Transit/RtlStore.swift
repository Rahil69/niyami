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

    init(transport: RtlTransport = RtlClient()) { self.transport = transport }

    var busLines: [TransitLine] { lines.filter { $0.service == .bus } }

    func loadIfNeeded() async {
        if phase == .loaded || phase == .loading { return }
        await load()
    }

    func load() async {
        phase = .loading
        do {
            lines = try await transport.busLines()
            phase = .loaded
        } catch {
            let message = (error as? TransportError)?.errorDescription ?? "Couldn't load RTL routes."
            phase = .failed(message)
        }
    }

    func loadFerriesIfNeeded() async {
        if ferryPhase == .loaded || ferryPhase == .loading { return }
        await loadFerries()
    }

    func loadFerries() async {
        ferryPhase = .loading
        do {
            ferries = try await transport.ferryLines()
            ferryPhase = .loaded
        } catch {
            let message = (error as? TransportError)?.errorDescription ?? "Couldn't load RTL ferries."
            ferryPhase = .failed(message)
        }
    }

    func line(_ id: String) async throws -> LineDetail { try await transport.line(id) }
    func liveLine(_ id: String) async throws -> LiveLine { try await transport.liveLine(id) }
    func stop(_ id: String) async throws -> StopBoard { try await transport.stop(id) }
    func tickets(_ id: String) async throws -> Tickets { try await transport.tickets(id) }
    func buy(_ order: TicketOrder) async throws -> PlacedOrder { try await transport.buy(order) }
    func liveBuses(_ ids: [String]) async -> [String: [Vehicle]] { await transport.liveBuses(ids) }

    /// Routes near a coordinate, nearest first. Those with a stop within `within`
    /// metres; if none, the nearest `limit` routes anyway.
    private func routesNear(_ pool: [TransitLine], _ coord: CLLocationCoordinate2D?, limit: Int, within: Double) -> [TransitLine] {
        guard let coord else { return pool }
        let here = coord.lngLat
        func nearestStop(_ l: TransitLine) -> Double {
            l.stops.map { $0.point.meters(to: here) }.min() ?? .greatestFiniteMagnitude
        }
        let sorted = pool.sorted { nearestStop($0) < nearestStop($1) }
        let near = sorted.filter { nearestStop($0) <= within }
        return near.isEmpty ? Array(sorted.prefix(limit)) : near
    }

    func routesNear(_ coord: CLLocationCoordinate2D?, limit: Int = 8, within: Double = 2500) -> [TransitLine] {
        routesNear(busLines, coord, limit: limit, within: within)
    }

    /// Ferry terminals are sparse, so use a wider radius.
    func ferryRoutesNear(_ coord: CLLocationCoordinate2D?, limit: Int = 6, within: Double = 5000) -> [TransitLine] {
        routesNear(ferries, coord, limit: limit, within: within)
    }
}

extension Color {
    /// RTL hands colours as "#rrggbb".
    init(rtlHex: String) {
        let s = rtlHex.hasPrefix("#") ? String(rtlHex.dropFirst()) : rtlHex
        self.init(hex: UInt(s, radix: 16) ?? 0x0B57D0)
    }
}

//
//  RtlStore.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import Observation

/// Holds RTL's routes for the UI. One per app; every screen shares what's loaded.
@MainActor
@Observable
final class RtlStore {
    static let shared = RtlStore()

    enum Phase: Equatable { case idle, loading, loaded, failed(String) }

    private let transport: RtlTransport
    private(set) var lines: [TransitLine] = []
    private(set) var phase: Phase = .idle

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

    func line(_ id: String) async throws -> LineDetail { try await transport.line(id) }
    func liveLine(_ id: String) async throws -> LiveLine { try await transport.liveLine(id) }
    func stop(_ id: String) async throws -> StopBoard { try await transport.stop(id) }
    func tickets(_ id: String) async throws -> Tickets { try await transport.tickets(id) }
    func buy(_ order: TicketOrder) async throws -> PlacedOrder { try await transport.buy(order) }
}

extension Color {
    /// RTL hands colours as "#rrggbb".
    init(rtlHex: String) {
        let s = rtlHex.hasPrefix("#") ? String(rtlHex.dropFirst()) : rtlHex
        self.init(hex: UInt(s, radix: 16) ?? 0x0B57D0)
    }
}

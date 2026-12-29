//
//  TicketStore.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import Foundation
import Observation

/// On-device store of booked tickets (the wallet), persisted to a JSON file.
@MainActor
@Observable
final class TicketStore {
    static let shared = TicketStore()

    private(set) var tickets: [Ticket] = []
    private let fileURL: URL

    init(fileName: String = "tickets.json") {
        let dir = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)) ?? .temporaryDirectory
        fileURL = dir.appendingPathComponent(fileName)
        load()
    }

    func add(_ ticket: Ticket) {
        tickets.insert(ticket, at: 0)
        save()
    }

    func remove(_ ticket: Ticket) {
        tickets.removeAll { $0.id == ticket.id }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([Ticket].self, from: data) else { return }
        tickets = list
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tickets) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

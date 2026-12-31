//
//  AttemptLog.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import Foundation
import Observation

/// Every ticket this phone tried to buy, newest first, persisted to a JSON file.
@MainActor
@Observable
final class AttemptLog {
    static let shared = AttemptLog()

    private(set) var attempts: [Attempt] = []
    private let fileURL: URL
    private static let limit = 200

    init(fileName: String = "attempts.json") {
        let dir = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)) ?? .temporaryDirectory
        fileURL = dir.appendingPathComponent(fileName)
        if let data = try? Data(contentsOf: fileURL), let list = try? JSONDecoder().decode([Attempt].self, from: data) {
            attempts = list
        }
    }

    func begin(_ ticket: Ticket) {
        attempts.insert(Attempt(ticket: ticket), at: 0)
        attempts = Array(attempts.prefix(Self.limit))
        save()
    }

    /// A paid ticket stays paid, whatever comes after.
    func update(_ id: UUID?, _ state: Attempt.State, note: String? = nil) {
        change(id) {
            guard $0.state != .paid || state == .paid else { return }
            $0.state = state
            $0.note = note
        }
    }

    func setReference(_ id: UUID?, _ reference: String) { change(id) { $0.ticket.reference = reference } }
    func setPrice(_ id: UUID?, _ priceText: String) { change(id) { $0.ticket.priceText = priceText } }
    func setTransaction(_ id: UUID?, _ transactionId: String) { change(id) { $0.transactionId = transactionId } }

    /// The bank has the money, so it's a ticket now.
    func paid(_ id: UUID?, note: String? = nil) {
        update(id, .paid, note: note)
        guard let attempt = attempts.first(where: { $0.id == id }) else { return }
        TicketStore.shared.add(attempt.ticket)
    }

    /// Asks the bank about payments the app never saw the end of, such as when it
    /// was closed halfway. Charges nothing.
    func recheck() async {
        let recent = Date().addingTimeInterval(-2 * 24 * 60 * 60)
        for attempt in attempts where attempt.state != .paid && attempt.startedAt > recent {
            guard let transaction = attempt.transactionId else { continue }
            let bank = BmlCardPayClient()
            guard case .ready(let page) = await bank.fetchPayPage(transactionId: transaction), page.isPaid else { continue }
            if attempt.ticket.rtl != nil {
                _ = await bank.returnToMerchant(transaction)
                paid(attempt.id)
            } else {
                paid(attempt.id, note: "Paid, but Maldivian hasn't confirmed it here. If no e-ticket comes, call them.")
            }
        }
    }

    private func change(_ id: UUID?, _ edit: (inout Attempt) -> Void) {
        guard let i = attempts.firstIndex(where: { $0.id == id }) else { return }
        edit(&attempts[i])
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(attempts) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

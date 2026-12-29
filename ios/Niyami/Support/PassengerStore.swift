//
//  PassengerStore.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import Foundation
import Observation

/// On-device store of saved passengers, persisted to a JSON file in Application
/// Support. Local only — nothing is uploaded. Observable so the passenger form
/// and the manage sheet update as the list changes.
@MainActor
@Observable
final class PassengerStore {
    static let shared = PassengerStore()

    private(set) var passengers: [SavedPassenger] = []
    private let fileURL: URL

    init(fileName: String = "saved-passengers.json") {
        let dir = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)) ?? .temporaryDirectory
        fileURL = dir.appendingPathComponent(fileName)
        load()
    }

    func add(_ p: SavedPassenger) {
        passengers.append(p)
        save()
    }

    /// Add, or replace an existing entry with the same id.
    func upsert(_ p: SavedPassenger) {
        if let i = passengers.firstIndex(where: { $0.id == p.id }) {
            passengers[i] = p
        } else {
            passengers.append(p)
        }
        save()
    }

    func remove(_ p: SavedPassenger) {
        passengers.removeAll { $0.id == p.id }
        save()
    }

    func remove(at offsets: IndexSet) {
        passengers.remove(atOffsets: offsets)
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([SavedPassenger].self, from: data) else { return }
        passengers = list
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(passengers) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

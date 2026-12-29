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

    /// Save a passenger: update the one with the same id (an edit), else update
    /// one that's the same person (same name + document) to avoid duplicates,
    /// else add it.
    func save(_ p: SavedPassenger) {
        if let i = passengers.firstIndex(where: { $0.id == p.id }) {
            passengers[i] = p
        } else if let i = passengers.firstIndex(where: { $0.sameIdentity(as: p) }) {
            var merged = p
            merged.id = passengers[i].id   // keep the existing entry's identity
            passengers[i] = merged
        } else {
            passengers.append(p)
        }
        persist()
    }

    func remove(_ p: SavedPassenger) {
        passengers.removeAll { $0.id == p.id }
        persist()
    }

    func remove(at offsets: IndexSet) {
        passengers.remove(atOffsets: offsets)
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([SavedPassenger].self, from: data) else { return }
        passengers = list
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(passengers) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

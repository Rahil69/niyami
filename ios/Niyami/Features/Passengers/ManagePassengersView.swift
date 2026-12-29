//
//  ManagePassengersView.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// A sheet listing the saved passengers, with swipe-to-delete. Reached from the
/// passenger form's per-traveller menu.
struct ManagePassengersView: View {
    @Bindable var store: PassengerStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if store.passengers.isEmpty {
                    ContentUnavailableView(
                        "No saved passengers",
                        systemImage: "person.crop.circle.badge.plus",
                        description: Text("Save a traveller's details from the passenger form to reuse them next time.")
                    )
                } else {
                    List {
                        ForEach(store.passengers) { p in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.displayName).font(.body)
                                Text("\(p.nationality) · doc \(p.docNumber)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { store.remove(at: $0) }
                    }
                }
            }
            .navigationTitle("Saved passengers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

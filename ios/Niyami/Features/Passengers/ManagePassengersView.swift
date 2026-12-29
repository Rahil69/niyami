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
    @State private var editing: SavedPassenger?
    @State private var addingNew = false

    var body: some View {
        NavigationStack {
            Group {
                if store.passengers.isEmpty {
                    ContentUnavailableView(
                        "No saved passengers",
                        systemImage: "person.crop.circle.badge.plus",
                        description: Text("Save a traveller's details from the passenger form, or add one here, to reuse them next time.")
                    )
                } else {
                    List {
                        ForEach(store.passengers) { p in
                            Button {
                                editing = p
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.displayName).font(.body).foregroundStyle(.primary)
                                        Text("\(p.nationality) · doc \(p.docNumber)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .onDelete { store.remove(at: $0) }
                    }
                }
            }
            .navigationTitle("Saved passengers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { addingNew = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $editing) { SavedPassengerEditView(store: store, passenger: $0) }
            .sheet(isPresented: $addingNew) { SavedPassengerEditView(store: store) }
        }
    }
}

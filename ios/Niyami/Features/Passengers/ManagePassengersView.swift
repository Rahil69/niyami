//
//  ManagePassengersView.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import SwiftUI

/// A sheet listing the saved passengers, with swipe-to-delete. Reached from the
/// passenger form.
struct ManagePassengersView: View {
    @Bindable var store: PassengerStore
    @State private var editing: SavedPassenger?
    @State private var addingNew = false

    var body: some View {
        HomeSheet(title: "Saved passengers", isFull: true) {
            Group {
                if store.passengers.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.plus").font(.app(34)).foregroundStyle(HomeStyle.sky)
                        Text("Save a traveller's details here, or from the passenger form, to use them again.")
                            .font(.app(14)).foregroundStyle(HomeStyle.dim).multilineTextAlignment(.center).frame(maxWidth: 270)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(store.passengers) { row($0) }.onDelete { store.remove(at: $0) }
                    }
                    .listStyle(.plain)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button("Add passenger") { addingNew = true }.buttonStyle(HomeButtonStyle())
                    .padding(.horizontal, Theme.Metric.gutter).padding(.vertical, 8).background(HomeStyle.page)
            }
        }
        .sheet(item: $editing) { SavedPassengerEditView(store: store, passenger: $0) }
        .sheet(isPresented: $addingNew) { SavedPassengerEditView(store: store) }
    }

    private func row(_ p: SavedPassenger) -> some View {
        Button { editing = p } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.displayName).font(.app(15, .medium)).foregroundStyle(HomeStyle.ink)
                    Text("\(p.nationality), document \(p.docNumber)").font(.app(13)).foregroundStyle(HomeStyle.dim)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.app(13, .medium)).foregroundStyle(HomeStyle.dim)
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(HomeStyle.page)
        .listRowSeparatorTint(HomeStyle.line)
        .listRowInsets(EdgeInsets(top: 8, leading: Theme.Metric.gutter, bottom: 8, trailing: Theme.Metric.gutter))
    }
}

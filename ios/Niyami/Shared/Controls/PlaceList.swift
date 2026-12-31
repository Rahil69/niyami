//
//  PlaceList.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// An airport, island or stop to choose.
struct PlaceOption: Identifiable {
    let id: String
    let code: String
    let name: String
}

/// Places by code and name, with a search box on top.
struct PlaceList: View {
    let options: [PlaceOption]
    var selected: String?
    let onPick: (String) -> Void
    @State private var query = ""

    private var filtered: [PlaceOption] {
        let q = query.trimmed.lowercased()
        guard !q.isEmpty else { return options }
        return options.filter { $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.app(15)).foregroundStyle(HomeStyle.dim)
                TextField("Search", text: $query).font(.app(15)).autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.app(15)).foregroundStyle(HomeStyle.dim)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Clear")
                }
            }
            .modifier(HomeBox())
            .padding(.horizontal, Theme.Metric.gutter)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { row($0) }
                        if filtered.isEmpty {
                            Text("Nothing matches.").font(.app(14)).foregroundStyle(HomeStyle.dim).padding(.top, 28)
                        }
                    }
                    .padding(.horizontal, Theme.Metric.gutter).padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.immediately)
                .onAppear { if let selected { scroll.scrollTo(selected, anchor: .center) } }
            }
        }
    }

    private func row(_ place: PlaceOption) -> some View {
        let isOn = place.id == selected
        return Button { onPick(place.id) } label: {
            HStack(spacing: 14) {
                Text(place.code).font(.app(14, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(isOn ? .white : HomeStyle.ink)
                    .padding(.horizontal, 4).frame(width: 56, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isOn ? HomeStyle.sky : HomeStyle.wash))
                Text(place.name).font(.app(15, .medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").font(.app(14, .semibold)).foregroundStyle(HomeStyle.sky) }
            }
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(HomeStyle.line).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

//
//  RouteCard.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// From and To side by side, with a swap button where they meet. Flights, buses
/// and ferries all use this one.
struct RouteCard: View {
    struct End {
        var label: String
        var code: String
        var name: String
        /// Off, the name is only read out by VoiceOver.
        var showsName = true
    }

    let from: End
    let to: End
    let onFrom: () -> Void
    let onTo: () -> Void
    let onSwap: () -> Void

    var body: some View {
        HStack(spacing: HomeStyle.gap) {
            box(from, align: .leading, tap: onFrom)
            box(to, align: .trailing, tap: onTo)
        }
        .overlay {
            Button(action: onSwap) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.app(14)).foregroundStyle(HomeStyle.ink)
                    .rotationEffect(.degrees(-35))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(HomeStyle.page))
                    .overlay(Circle().strokeBorder(HomeStyle.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Swap from and to")
        }
    }

    private func box(_ end: End, align: HorizontalAlignment, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(alignment: align, spacing: 5) {
                Text(end.label).font(.app(14)).foregroundStyle(HomeStyle.dim)
                Text(end.code.isEmpty ? "–––" : end.code.uppercased())
                    .font(.app(24, .semibold))
                    .foregroundStyle(end.code.isEmpty ? Theme.inkFaint : HomeStyle.ink)
                if end.showsName {
                    Text(end.name.isEmpty ? " " : end.name).font(.app(12)).foregroundStyle(HomeStyle.dim)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: align, vertical: .center))
            .modifier(HomeBox())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(end.label), \(end.name.isEmpty ? "not chosen" : end.name)")
    }
}

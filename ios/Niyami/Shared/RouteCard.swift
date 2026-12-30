//
//  RouteCard.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// The From → To card: two three-letter codes joined by a travel arc, with a
/// swap button between them. Flights, buses and ferries all use this one.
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

    /// Without a name below them the tiles sit lower than the card's middle, by
    /// half the label above; the arc and swap button follow them down.
    private var tileShift: CGFloat { from.showsName || to.showsName ? 0 : 12 }

    var body: some View {
        ZStack {
            routeLines.offset(y: tileShift)

            HStack(alignment: .top, spacing: 0) {
                codeGroup(from, align: .leading, tap: onFrom)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 108, height: 1)
                codeGroup(to, align: .trailing, tap: onTo)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Button(action: onSwap) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.app(15, .regular)).foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.accent))
            }
            .buttonStyle(.plain)
            .offset(y: tileShift)
            .accessibilityLabel("Swap from and to")
        }
        .padding(.vertical, 18)
    }

    /// Gray travel path: a dashed arc with a solid line beneath, both fading out
    /// before they reach the letter tiles.
    private var routeLines: some View {
        ZStack {
            RouteArc()
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                .foregroundStyle(Theme.inkFaint)
            RouteArc()
                .stroke(lineWidth: 1.5)
                .foregroundStyle(Theme.inkFaint.opacity(0.7))
                .offset(y: 8)
        }
        .frame(width: 140, height: 22)
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.24),
                .init(color: .black, location: 0.76),
                .init(color: .clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing)
        )
    }

    private func codeGroup(_ end: End, align: HorizontalAlignment, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(alignment: align, spacing: 8) {
                Text(end.label).font(.app(13, .medium)).foregroundStyle(Theme.inkDim)
                letterTiles(end.code)
                if end.showsName, !end.name.isEmpty {
                    Text(end.name).font(.app(14, .medium)).foregroundStyle(Theme.inkDim)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(end.label), \(end.name.isEmpty ? "not chosen" : end.name)")
    }

    private func letterTiles(_ code: String) -> some View {
        let chars = Array(code.uppercased().prefix(3))
        return HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Text(i < chars.count ? String(chars[i]) : "–")
                    .font(.app(22, .semibold))
                    .foregroundStyle(i < chars.count ? Theme.ink : Theme.inkFaint)
                    .frame(width: 30, height: 44)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.surface))
            }
        }
    }
}

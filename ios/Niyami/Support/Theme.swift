//
//  Theme.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//
//  The single source of truth for Niyami's look — the "Chart & Beacon" system:
//  a navigator's instrument. Deep night-sea surfaces, cyan chart hairlines, and
//  ONE warm "beacon" accent reserved for the live/active action. A real designer
//  will replace these tokens later; keep all color/type/metric choices here so a
//  new palette is a one-file swap.
//

import SwiftUI

enum Theme {
    // MARK: - Color tokens (dark-first; semantic names, not literals elsewhere)

    static let sea       = Color(hex: 0x0B1A2B)   // base background (night sea)
    static let seaDeep   = Color(hex: 0x071320)   // deepest, for depth gradients
    static let surface   = Color(hex: 0x13273E)   // cards / grouped surfaces
    static let surfaceHi = Color(hex: 0x1B3351)   // elevated / pressed

    static let line      = Color(hex: 0x2B4C66)   // hairline borders (chart grid)
    static let chart     = Color(hex: 0x4FC4E6)   // structural cyan (edges, rules)

    static let ink       = Color(hex: 0xEAF2F8)   // primary text
    static let inkDim    = Color(hex: 0x93A9BE)   // secondary text
    static let inkFaint  = Color(hex: 0x5E7488)   // tertiary / disabled

    static let beacon    = Color(hex: 0xFF9F45)   // THE accent: live + primary CTA

    // Per-element service tints — small identifiers (glyph + edge), never fills.
    static let air  = Color(hex: 0x5CC8E8)        // flights
    static let wave = Color(hex: 0x37D3A6)        // ferry / sea
    static let road = Color(hex: 0xFFC24B)        // taxi / road

    // MARK: - Metrics

    enum Metric {
        static let gutter: CGFloat = 20
        static let cardRadius: CGFloat = 18
        static let chipRadius: CGFloat = 8
        static let hairline: CGFloat = 1
    }
}

// MARK: - Type scale
//
// One family (the system face), used with an intentional scale and weights. The
// wordmark and numeric readouts take the rounded design — a nod to buoys and
// instrument dials — everything else stays in the default design for legibility.

extension Font {
    static let niyamiWordmark = Font.system(size: 24, weight: .heavy, design: .rounded)
    static let niyamiDisplay  = Font.system(size: 34, weight: .bold)
    static let niyamiTitle    = Font.system(size: 20, weight: .semibold)
    static let niyamiBody     = Font.system(size: 17, weight: .regular)
    static let niyamiCaption  = Font.system(size: 13, weight: .medium)
    /// Instrument readout (the compass heading) — monospaced digits, used once.
    static let niyamiReadout  = Font.system(size: 13, weight: .semibold, design: .monospaced)
}

// MARK: - Backgrounds

/// The base sea background with a faint chart grid — the recurring motif. Put it
/// behind a screen with `.background()` or as the first layer in a ZStack.
struct SeaBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.sea, Theme.seaDeep],
                           startPoint: .top, endPoint: .bottom)
            ChartGrid()
        }
        .ignoresSafeArea()
    }
}

/// Very faint cyan grid lines, like a nautical chart under the content.
private struct ChartGrid: View {
    var body: some View {
        GeometryReader { geo in
            let step: CGFloat = 44
            Path { p in
                var x: CGFloat = 0
                while x <= geo.size.width { p.move(to: .init(x: x, y: 0)); p.addLine(to: .init(x: x, y: geo.size.height)); x += step }
                var y: CGFloat = 0
                while y <= geo.size.height { p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: geo.size.width, y: y)); y += step }
            }
            .stroke(Theme.chart.opacity(0.05), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Components

/// A small status pill — "live" (beacon) or "soon" (muted).
struct StatusChip: View {
    enum Kind { case live, soon }
    let kind: Kind

    var body: some View {
        HStack(spacing: 6) {
            if kind == .live {
                Circle().fill(Theme.beacon).frame(width: 7, height: 7)
                    .shadow(color: Theme.beacon.opacity(0.8), radius: 4)
            }
            Text(kind == .live ? "live" : "soon")
                .font(.niyamiCaption)
                .foregroundStyle(kind == .live ? Theme.beacon : Theme.inkFaint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule().fill((kind == .live ? Theme.beacon : Theme.inkFaint).opacity(0.12))
        )
    }
}

/// Primary "beacon" button style — the one loud action on a screen.
struct BeaconButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.niyamiTitle)
            .foregroundStyle(enabled ? Theme.seaDeep : Theme.inkFaint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(enabled ? Theme.beacon : Theme.surfaceHi)
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
    }
}

// MARK: - Screen helper

extension View {
    /// The standard dark "Chart & Beacon" background for a scrolling container
    /// (Form / List / ScrollView): hides the system grouped background and lays
    /// the sea + chart grid behind.
    func niyamiScreen() -> some View {
        scrollContentBackground(.hidden).background(SeaBackground())
    }
}

// MARK: - Color(hex:)

extension Color {
    init(hex: UInt, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

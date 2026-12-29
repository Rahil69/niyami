//
//  Theme.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//
//  The single source of truth for Niyami's look — a warm, editorial travel
//  aesthetic: cream paper, serif display type, a coral accent, and soft pastel
//  surfaces. A real designer will replace these tokens later; keep all choices
//  here so a new palette/typeface is a one-file swap. Token names are semantic
//  (ink / surface / accent …) so every screen re-skins from this file.
//

import SwiftUI

enum Theme {
    // MARK: - Color tokens (light-first; warm)

    static let paper     = Color(hex: 0xF5F0E8)   // app background (warm cream)
    static let paperDeep = Color(hex: 0xEFE7DC)   // gradient foot / insets
    static let surface   = Color(hex: 0xFFFFFF)   // cards
    static let surfaceHi = Color(hex: 0xF7F2EA)   // pressed / subtle fills

    static let line      = Color(hex: 0xE6DDD0)   // hairline borders

    static let ink       = Color(hex: 0x241F1B)   // primary text (warm near-black)
    static let inkDim    = Color(hex: 0x6E665E)   // secondary text
    static let inkFaint  = Color(hex: 0xA99F94)   // tertiary / placeholder

    static let coral     = Color(hex: 0xFF6F61)   // THE accent: CTAs, active, prices
    static let lavender  = Color(hex: 0xE7E3F7)   // soft panel (service grid)
    static let mint      = Color(hex: 0xBFE9DD)   // price chip
    static let lilac     = Color(hex: 0xE2DCF5)   // duration chip

    // Per-element service tints (muted, for the service glyphs).
    static let air  = Color(hex: 0x4F7FB3)        // flights
    static let wave = Color(hex: 0x3B9E8A)        // ferry / sea
    static let road = Color(hex: 0xE0953A)        // taxi / road

    // Back-compat aliases so the flight-flow screens keep compiling while they
    // re-skin from the same tokens. (sea→paper, beacon→coral, chart→coral.)
    static let sea = paper
    static let seaDeep = paperDeep
    static let beacon = coral
    static let chart = coral

    // MARK: - Metrics

    enum Metric {
        static let gutter: CGFloat = 20
        static let cardRadius: CGFloat = 22
        static let chipRadius: CGFloat = 10
        static let hairline: CGFloat = 1
    }
}

// MARK: - Type scale
//
// A serif display face (the system "New York" serif) carries the editorial,
// travel-brochure personality; body and labels stay in the system sans for
// legibility. Two clearly distinct roles, one idea.

extension Font {
    static let niyamiWordmark = Font.system(size: 24, weight: .bold, design: .serif)
    static let niyamiDisplay  = Font.system(size: 32, weight: .bold, design: .serif)
    static let niyamiTitle    = Font.system(size: 20, weight: .semibold)
    static let niyamiBody     = Font.system(size: 16, weight: .regular)
    static let niyamiCaption  = Font.system(size: 13, weight: .medium)
    static let niyamiReadout  = Font.system(size: 13, weight: .semibold, design: .monospaced)

    /// A serif heading at an arbitrary size (section titles, card titles).
    static func niyamiSerif(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

// MARK: - Backgrounds

/// The warm paper background. (Named `SeaBackground` historically; it's the app
/// background now.)
struct SeaBackground: View {
    var body: some View {
        LinearGradient(colors: [Theme.paper, Theme.paperDeep],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

extension View {
    /// Standard app background for a scrolling container (hides the system
    /// grouped background and lays the warm paper behind).
    func niyamiScreen() -> some View {
        scrollContentBackground(.hidden).background(SeaBackground())
    }
}

// MARK: - Components

/// Primary coral button — the one loud action on a screen.
struct BeaconButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(enabled ? .white : Theme.inkFaint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(enabled ? Theme.coral : Theme.surfaceHi)
            )
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}

/// A small pill chip (tags, price, duration).
struct Chip: View {
    let text: String
    var fill: Color = Theme.surfaceHi
    var textColor: Color = Theme.ink
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(textColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(fill))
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

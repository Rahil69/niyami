//
//  Theme.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//
//  The single source of truth for Niyami's look. A clean, modern travel UI:
//  cool light-grey canvas, white cards, a confident blue accent, and a sans type
//  scale. A real designer swaps these tokens later; names stay semantic so every
//  screen re-skins from this one file.
//

import SwiftUI

enum Theme {
    // MARK: - Color tokens

    static let canvas    = Color(hex: 0xEEF0F5)   // app background (cool grey)
    static let canvasDeep = Color(hex: 0xE7E9EF)  // gradient foot
    static let surface   = Color(hex: 0xFFFFFF)   // cards
    static let surfaceHi = Color(hex: 0xF3F4F8)   // pressed / subtle fills

    static let line      = Color(hex: 0xE3E6EC)   // hairline borders

    static let ink       = Color(hex: 0x16161F)   // primary text (near-black)
    static let inkDim    = Color(hex: 0x868C98)   // secondary text
    static let inkFaint  = Color(hex: 0xB4B9C4)   // tertiary / placeholder

    static let accent      = Color(hex: 0x4B57D6) // THE accent: CTAs, active, links
    static let accentSoft1 = Color(hex: 0x8E95F2) // ticket gradient (top)
    static let accentSoft2 = Color(hex: 0x6670EC) // ticket gradient (bottom)
    static let accentWash  = Color(hex: 0xECEEFB) // very light accent fill

    // Per-brand service tints.
    static let air  = Color(hex: 0xD81E05)        // Maldivian red
    static let wave = Color(hex: 0x0B7285)        // RTL
    static let road = Color(hex: 0x5B3DF5)        // Avas

    // Back-compat aliases so screens keep compiling as they re-skin.
    static let paper = canvas
    static let paperDeep = canvasDeep
    static let sea = canvas
    static let seaDeep = canvasDeep
    static let coral = accent
    static let beacon = accent
    static let chart = accent
    static let lavender = accentWash
    static let mint = Color(hex: 0xDFF3EA)
    static let lilac = accentWash

    // MARK: - Metrics

    enum Metric {
        static let gutter: CGFloat = 20
        static let cardRadius: CGFloat = 22
        static let chipRadius: CGFloat = 12
        static let hairline: CGFloat = 1
    }
}

// MARK: - Type scale (Urbanist; strong weights carry the hierarchy)

extension Font {
    /// The app typeface — Plus Jakarta Sans (registered at launch). One place to
    /// swap the whole app's font.
    static let appFamily = "Plus Jakarta Sans"
    static func app(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(appFamily, size: size).weight(weight)
    }

    static let niyamiWordmark = Font.app(22, .heavy)
    static let niyamiDisplay  = Font.app(30, .bold)
    static let niyamiTitle    = Font.app(20, .semibold)
    static let niyamiBody     = Font.app(16, .regular)
    static let niyamiCaption  = Font.app(13, .medium)
    static let niyamiReadout  = Font.system(size: 13, weight: .semibold, design: .monospaced)

    /// Heading at an arbitrary size.
    static func niyamiSerif(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .app(size, weight)
    }
}

// MARK: - Backgrounds

/// The app background — a quiet cool-grey gradient.
struct SeaBackground: View {
    var body: some View {
        LinearGradient(colors: [Theme.canvas, Theme.canvasDeep],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

extension View {
    func niyamiScreen() -> some View {
        font(.app(16)).scrollContentBackground(.hidden).background(SeaBackground())
    }

    /// A white rounded card with a hairline border.
    func cardStyle(radius: CGFloat = Theme.Metric.cardRadius) -> some View {
        self
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 1))
    }
}

// MARK: - Components

/// Primary blue button — the one loud action on a screen.
struct BeaconButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(17, .semibold))
            .foregroundStyle(enabled ? .white : Theme.inkFaint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(Capsule().fill(enabled ? Theme.accent : Theme.surfaceHi))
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
            .font(.app(13, .semibold))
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

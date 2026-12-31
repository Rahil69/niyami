//
//  HomeKit.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// The home screens' look, shared by Flights, RTL and Taxi: a white page, thin
/// outlined boxes, sky blue for the chosen service and black for the main action.
enum HomeStyle {
    static let page = Color.white
    static let ink  = Color(hex: 0x111A2C)
    static let dim  = Color(hex: 0x7F8590)
    static let line = Color(hex: 0xE3E6EA)
    static let sky  = Color(hex: 0x1DA5F2)
    static let wash = Color(hex: 0xEDF7FE)
    static let bad  = Color(hex: 0xC0392B)
    static let gap: CGFloat = 12
    /// Going from one service to another.
    static let morph = Animation.smooth(duration: 0.38)
    /// Its text and icons changing, done well before the boxes stop moving.
    static let blend = Animation.easeInOut(duration: 0.22)
}

/// A thin rounded outline around one thing you can choose.
struct HomeBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HomeStyle.page))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HomeStyle.line, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

/// A labelled choice: what it is, and what's chosen.
struct HomeField: View {
    let label: String
    let icon: String
    let value: String
    var isTurned = false
    /// Set on a field that fills the row by itself.
    var showsArrow = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(label).font(.app(13)).foregroundStyle(HomeStyle.dim)
                    HStack(spacing: 8) {
                        Image(systemName: icon).font(.app(14))
                            .rotationEffect(.degrees(isTurned ? 180 : 0))
                            .frame(width: 18)
                        Text(value).font(.app(15, .medium)).lineLimit(1).minimumScaleFactor(0.8)
                            .contentTransition(.opacity)
                    }
                    .foregroundStyle(HomeStyle.ink)
                }
                Spacer(minLength: 0)
                if showsArrow {
                    Image(systemName: "arrow.right").font(.app(14)).foregroundStyle(HomeStyle.ink)
                        .frame(width: 38, height: 38)
                        .overlay(Circle().strokeBorder(HomeStyle.line, lineWidth: 1))
                }
            }
            .modifier(HomeBox())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(value)")
    }
}

/// The black Search button.
struct HomeButtonStyle: ButtonStyle {
    var enabled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(16, .medium))
            .foregroundStyle(enabled ? .white : HomeStyle.dim)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(Capsule().fill(enabled ? HomeStyle.ink : HomeStyle.line))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

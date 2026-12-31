//
//  ActivityArt.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// The picture for when there are no active tickets: a blank ticket with a plane,
/// a bus and a ferry around it.
struct ActivityArt: View {
    var body: some View {
        ZStack {
            Circle().fill(HomeStyle.wash).frame(width: 176, height: 176)
            blank.rotationEffect(.degrees(-8))
            tile(.flight, size: 60).rotationEffect(.degrees(10)).offset(x: 72, y: -58)
            tile(.bus, size: 66).rotationEffect(.degrees(-10)).offset(x: -80, y: 38)
            tile(.ferry, size: 54).rotationEffect(.degrees(8)).offset(x: 74, y: 56)
        }
        .frame(width: 240, height: 184)
        .accessibilityHidden(true)
    }

    private var blank: some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule().frame(width: 54, height: 8)
            Capsule().frame(width: 82, height: 8).opacity(0.6)
            Line().stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).frame(height: 1).opacity(0.8).padding(.vertical, 5)
            Image(systemName: "qrcode").font(.system(size: 42)).frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(width: 122, height: 142)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x46BAF9), Color(hex: 0x1287D3)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Color(hex: 0x1287D3).opacity(0.3), radius: 14, y: 8)
        )
    }

    private func tile(_ kind: TicketKind, size: CGFloat) -> some View {
        Image(systemName: kind.icon).font(.system(size: size * 0.44)).foregroundStyle(HomeStyle.sky)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(.white)
                .shadow(color: .black.opacity(0.12), radius: 9, y: 5))
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

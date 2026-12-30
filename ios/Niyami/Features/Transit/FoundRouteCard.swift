//
//  FoundRouteCard.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// One route a search found: when it comes, where to get on, and its ticket.
/// Pressing it follows the nearest bus on the map.
struct FoundRouteCard: View {
    let line: TransitLine
    let timing: String
    let stop: String
    let isFollowing: Bool
    let canFollow: Bool
    let ticket: TicketRequest
    let onFollow: () -> Void

    static let height: CGFloat = 80

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onFollow) {
                HStack(spacing: 14) {
                    Text(line.number).font(.app(15, .bold)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 6).frame(width: 52, height: 52)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(rtlHex: line.color)))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(timing).font(.app(17, .bold)).foregroundStyle(Theme.ink)
                                .contentTransition(.numericText())
                            if isFollowing {
                                Image(systemName: "location.fill").font(.app(11)).foregroundStyle(Theme.accent)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        Text(stop).font(.app(13, .medium)).foregroundStyle(Theme.inkDim)
                    }
                    .lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isFollowing ? "Following" : "")
            .accessibilityHint(!canFollow ? "" : isFollowing ? "Stops following the bus" : "Follows the nearest bus")

            NavigationLink(value: TransitDestination.ticket(ticket)) {
                Text("Ticket").font(.app(14, .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(height: 44)
                    .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.surface))
        .shadow(color: .black.opacity(0.10), radius: 14, y: 5)
        .animation(.easeOut(duration: 0.2), value: isFollowing)
        .animation(.easeOut(duration: 0.2), value: timing)
    }
}

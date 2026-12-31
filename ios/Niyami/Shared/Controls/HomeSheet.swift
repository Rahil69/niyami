//
//  HomeSheet.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// Every sheet's look: white, a title, a round close button, and only as tall as
/// what's in it unless it fills the screen.
struct HomeSheet<Content: View>: View {
    let title: String
    var isFull = false
    /// For sheets that need to know they were closed; the others just close.
    var onClose: (() -> Void)?
    @ViewBuilder let content: Content

    @State private var height: CGFloat = 360
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if isFull {
                VStack(spacing: 0) {
                    header.padding(.horizontal, Theme.Metric.gutter).padding(.top, 20).padding(.bottom, 14)
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .presentationDetents([.large])
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) { header; content }
                        .padding(.horizontal, Theme.Metric.gutter).padding(.top, 20).padding(.bottom, 12)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .presentationDetents([.height(height)])
            }
        }
        .font(.app(16)).foregroundStyle(HomeStyle.ink)
        .tint(HomeStyle.sky)
        .presentationBackground(HomeStyle.page)
        .presentationCornerRadius(28)
        .presentationDragIndicator(.hidden)
    }

    private var header: some View {
        HStack {
            Text(title).font(.app(21, .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { if let onClose { onClose() } else { dismiss() } } label: {
                Image(systemName: "xmark").font(.app(13, .semibold)).foregroundStyle(HomeStyle.ink)
                    .frame(width: 36, height: 36).background(Circle().fill(HomeStyle.wash))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -4)
            .accessibilityLabel("Close")
        }
    }
}

//
//  InboxView.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// News about the app, latest first. Opening it counts as reading it.
struct InboxView: View {
    @AppStorage(ChangeLog.seenKey) private var seen = 0
    /// What was new when it was opened keeps its dot until it's left.
    @State private var seenBefore = 0

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Inbox").font(.app(28, .bold)).foregroundStyle(HomeStyle.ink)
                    .frame(minHeight: 44).padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(ChangeLog.all) { row($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Metric.gutter).padding(.top, 16).padding(.bottom, 24)
        }
        .background(HomeStyle.page.ignoresSafeArea())
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(HomeStyle.page, ignoresSafeAreaEdges: .top) }
        .onAppear { seenBefore = seen; seen = ChangeLog.latest }
    }

    private func row(_ change: ChangeLog) -> some View {
        let isNew = change.id > seenBefore
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: change.icon).font(.app(18)).foregroundStyle(HomeStyle.sky)
                .frame(width: 46, height: 46)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HomeStyle.wash))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(change.title).font(.app(16, .semibold)).foregroundStyle(HomeStyle.ink)
                        if isNew { Circle().fill(HomeStyle.sky).frame(width: 8, height: 8).accessibilityLabel("New") }
                    }
                    Text(change.date).font(.app(13)).foregroundStyle(HomeStyle.dim)
                }
                ForEach(change.points, id: \.self) { point in
                    Text(point).font(.app(14)).foregroundStyle(HomeStyle.ink.opacity(0.8)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 18)
        .overlay(alignment: .top) { Rectangle().fill(HomeStyle.line).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

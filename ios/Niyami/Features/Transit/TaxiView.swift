//
//  TaxiView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// Taxi is a placeholder for now — no taxi operator (Avas and others) is wired up
/// yet. The page says so plainly rather than pretending to work.
struct TaxiView: View {
    @Binding var service: ServiceTab

    var body: some View {
        ZStack {
            HomeStyle.page.ignoresSafeArea()
            VStack(spacing: 10) {
                ServiceTabBar(selection: $service)
                    .padding(.horizontal, Theme.Metric.gutter)
                    .padding(.top, 8)
                Spacer()
                VStack(spacing: 12) {
                    Circle()
                        .fill(HomeStyle.wash)
                        .frame(width: 72, height: 72)
                        .overlay(Image(systemName: "car").font(.app(26)).foregroundStyle(HomeStyle.sky))
                    Text("Taxis aren't here yet")
                        .font(.app(18, .semibold)).foregroundStyle(HomeStyle.ink)
                    Text("No taxi operator is connected. Avas and other rides are on the way.")
                        .font(.app(14)).foregroundStyle(HomeStyle.dim)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }
                Spacer()
                Spacer()
            }
        }
    }
}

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
            SeaBackground()
            VStack(spacing: 10) {
                ServiceTabBar(selection: $service)
                    .padding(.horizontal, Theme.Metric.gutter)
                    .padding(.top, 8)
                Spacer()
                VStack(spacing: 12) {
                    Circle()
                        .fill(Theme.surface)
                        .frame(width: 72, height: 72)
                        .overlay(Image(systemName: "car.fill").font(.app(28)).foregroundStyle(Theme.inkFaint))
                        .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                    Text("Taxis aren't here yet")
                        .font(.app(20, .bold)).foregroundStyle(Theme.ink)
                    Text("No taxi operator is connected. Avas and other rides are on the way.")
                        .font(.niyamiBody).foregroundStyle(Theme.inkDim)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }
                Spacer()
                Spacer()
            }
        }
    }
}

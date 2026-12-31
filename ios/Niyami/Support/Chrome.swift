//
//  Chrome.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

/// A dimming spinner shown while a step runs.
struct BusyOverlay: View {
    let text: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.15).ignoresSafeArea()
            VStack(spacing: 10) {
                ProgressView().tint(HomeStyle.sky)
                Text(text).font(.app(14, .medium)).foregroundStyle(HomeStyle.ink)
            }
            .padding(24)
            .background(HomeStyle.page, in: .rect(cornerRadius: 20, style: .continuous))
        }
    }
}

/// Shown over the (now visible) WebView for Turnstile or the BML payment page.
struct WebViewOverlayBanner: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.app(17, .bold)).foregroundStyle(HomeStyle.ink)
            Text(message)
                .font(.app(14))
                .foregroundStyle(HomeStyle.dim)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(HomeStyle.page)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}

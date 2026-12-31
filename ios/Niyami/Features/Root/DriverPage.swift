//
//  DriverPage.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// What's laid over the airline's page while it's in view, for its human check or
/// its payment: what to do, and a way out.
struct DriverPage: View {
    let vm: BookingViewModel

    var body: some View {
        VStack {
            WebViewOverlayBanner(
                title: vm.showPayment ? "Secure payment" : "Quick check",
                message: vm.showPayment
                    ? "Review the page below, then tap its Pay button to continue to Bank of Maldives. Don't close the app."
                    : LocalizedStringKey(vm.verifyHint.isEmpty
                        ? "Complete the check below. Your results load automatically."
                        : vm.verifyHint)
            )
            Spacer()
            HStack(spacing: 12) {
                if vm.showPayment {
                    Button("Copy page info") { Task { await vm.copyWebViewDebug() } }
                        .buttonStyle(HomeButtonStyle())
                }
                Button("Cancel") { if vm.showPayment { vm.cancelPayment() } else { vm.cancelSearch() } }
                    .buttonStyle(HomeButtonStyle())
            }
            .padding(.horizontal, Theme.Metric.gutter).padding(.bottom, 12)
        }
    }
}

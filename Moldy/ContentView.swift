//
//  ContentView.swift
//  Moldy
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct ContentView: View {
    @State private var vm = BookingViewModel(session: BookingSession(driver: WebViewDriver()))

    var body: some View {
        ZStack {
            // The engine WebView lives full-screen but stays covered by the
            // native UI, except for a Turnstile tap or the BML payment page.
            DriverWebView(webView: vm.session.driver.webView)
                .ignoresSafeArea()

            if vm.webViewVisible {
                WebViewOverlayBanner(
                    title: vm.showPayment ? "Payment" : "Quick check",
                    message: vm.showPayment
                        ? "Complete your card payment below. Don't close the app."
                        : "Complete the verification below to continue."
                )
            } else {
                Color(.systemGroupedBackground).ignoresSafeArea()
                SearchView(vm: vm)
            }
        }
        .task { await vm.bootstrap() }
    }
}

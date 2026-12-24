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
                VStack {
                    WebViewOverlayBanner(
                        title: vm.showPayment ? "Secure payment" : "Quick check",
                        message: vm.showPayment
                            ? "Confirm and pay by card on Maldivian's own page below. Don't close the app."
                            : LocalizedStringKey(vm.verifyHint.isEmpty
                                ? "Complete the check below. Your results load automatically."
                                : vm.verifyHint)
                    )
                    Spacer()
                    if !vm.showPayment {
                        Button("Cancel search") { vm.cancelSearch() }
                            .buttonStyle(.bordered)
                            .padding(.bottom, 32)
                    }
                }
            } else {
                Color(.systemGroupedBackground).ignoresSafeArea()
                SearchView(vm: vm)
            }
        }
        .task { await vm.bootstrap() }
    }
}

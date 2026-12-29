//
//  DriverWebView.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI
import WebKit

/// Hosts the driver's single WKWebView instance. The driver keeps it hidden by
/// default; showing it (for a Turnstile tap or the BML payment page) is the
/// UI's job.
struct DriverWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView.isHidden = false
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

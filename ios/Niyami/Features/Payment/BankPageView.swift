//
//  BankPageView.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI
import SafariServices

/// Bank of Maldives' own payment page, in Safari inside the app.
struct BankPageView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ page: SFSafariViewController, context: Context) {}
}

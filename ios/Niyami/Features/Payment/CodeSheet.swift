//
//  CodeSheet.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// Asks for the one-time code the bank sent to confirm a payment.
struct CodeSheet: View {
    @Binding var code: String
    /// The last one was turned down.
    let isRetry: Bool
    /// nil when it's given up.
    let onSubmit: (String?) -> Void
    @FocusState private var isTyping: Bool

    var body: some View {
        let canSubmit = code.filter(\.isNumber).count >= 4
        HomeSheet(title: "Confirm payment", onClose: { onSubmit(nil) }) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Code", text: $code)
                    .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    .font(.app(22, .semibold)).monospacedDigit()
                    .focused($isTyping)
                    .modifier(HomeBox())
                Text(isRetry
                     ? "That code wasn't accepted. Check it, or wait for a new one, and try again."
                     : "Your bank just sent a one-time code to confirm this payment.")
                    .font(.app(13)).foregroundStyle(isRetry ? HomeStyle.bad : HomeStyle.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Submit") { onSubmit(code) }
                .buttonStyle(HomeButtonStyle(enabled: canSubmit)).disabled(!canSubmit)
        }
        .interactiveDismissDisabled()
        .onAppear { isTyping = true }
    }
}

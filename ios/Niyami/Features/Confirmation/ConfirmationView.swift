//
//  ConfirmationView.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

struct ConfirmationView: View {
    let vm: BookingViewModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("Booking confirmed").font(.title2.bold())
            if let code = vm.confirmationCode, !code.isEmpty {
                Text("Reference \(code)").font(.headline.monospaced())
            }
            Text("Your e-ticket is sent to \(vm.contact.email).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Done") { vm.path.removeAll() }
                .buttonStyle(.borderedProminent)
                .padding(.top)
        }
        .padding()
        .navigationTitle("Confirmed")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }
}

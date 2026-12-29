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
                .foregroundStyle(Theme.wave)
            Text("Booking confirmed").font(.title2.bold()).foregroundStyle(Theme.ink)
            if let code = vm.confirmationCode, !code.isEmpty {
                Text("Reference \(code)").font(.headline.monospaced()).foregroundStyle(Theme.chart)
            }
            Text("Your e-ticket is sent to \(vm.contact.email).")
                .font(.subheadline)
                .foregroundStyle(Theme.inkDim)
                .multilineTextAlignment(.center)
            Button("Done") { vm.path.removeAll() }
                .buttonStyle(BeaconButtonStyle())
                .padding(.top)
                .padding(.horizontal, 40)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SeaBackground())
        .navigationTitle("Confirmed")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }
}

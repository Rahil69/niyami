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
        ZStack {
            SeaBackground()
            VStack(spacing: 18) {
                Spacer()
                ZStack {
                    Circle().fill(Theme.coral.opacity(0.12)).frame(width: 108, height: 108)
                    Image(systemName: "checkmark")
                        .font(.app(44, .bold))
                        .foregroundStyle(Theme.coral)
                }
                Text(vm.isTicketed ? "You're booked" : "You've paid")
                    .font(.niyamiDisplay)
                    .foregroundStyle(Theme.ink)
                if let code = vm.confirmationCode, !code.isEmpty {
                    HStack(spacing: 6) {
                        Text("Reference").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                        Text(code).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(Theme.ink)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Theme.surface).overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1)))
                }
                Text(vm.isTicketed
                     ? "Your e-ticket is on its way to \(vm.contact.email)."
                     : "The bank took your payment, but Maldivian hasn't confirmed the ticket yet. Don't pay again. If no e-ticket reaches \(vm.contact.email) soon, call Maldivian with this reference.")
                    .font(.niyamiBody)
                    .foregroundStyle(Theme.inkDim)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Spacer()
                Button("Done") { vm.path.removeAll() }
                    .buttonStyle(BeaconButtonStyle())
                    .padding(.horizontal, Theme.Metric.gutter)
            }
            .padding(.bottom, 24)
        }
        .navigationTitle(vm.isTicketed ? "Confirmed" : "Paid")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }
}

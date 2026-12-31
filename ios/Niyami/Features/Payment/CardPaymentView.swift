//
//  CardPaymentView.swift
//  Niyami
//
//  Created by Yazak on 24-12-26.
//

import SwiftUI

/// Native card entry for the BML merchant payment (Option B). Card details are
/// held only in memory and encrypted by `BmlCardPayClient` before they leave the
/// device; the 3-D Secure code is entered in a sheet when the bank sends it.
struct CardPaymentView: View {
    @Bindable var vm: BookingViewModel
    @State private var showsBankPage = false

    var body: some View {
        Form {
            summary
            cardSection
        }
        .niyamiScreen()
        .safeAreaInset(edge: .bottom) { payBar }
        .navigationTitle("Payment")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(vm.booking)
        .overlay { if vm.booking { BusyOverlay(text: "Contacting your bank…") } }
        .alert("Payment", isPresented: .constant(vm.bookingError != nil)) {
            Button("OK") { vm.clearBookingError() }
        } message: { Text(vm.bookingError ?? "") }
        .confirmationDialog(
            "Where should the bank send your code?",
            isPresented: channelDialog,
            titleVisibility: .visible
        ) { channelButtons }
        .sheet(isPresented: $vm.showOTP) { OTPSheet(vm: vm) }
        .fullScreenCover(item: $vm.check) { BankCheckView(page: $0, onEnd: vm.endCheck) }
        .sheet(isPresented: $showsBankPage, onDismiss: { Task { await vm.leftBankPage() } }) {
            if let url = vm.bankPageURL { BankPageView(url: url).ignoresSafeArea() }
        }
    }

    @ViewBuilder
    private var summary: some View {
        if let page = vm.payPage {
            Section {
                row("Pay to", page.merchantName.isEmpty ? "Maldivian" : page.merchantName)
                row("Amount", "\(page.currency) \(String(format: "%.2f", page.amount))")
            }
            .listRowBackground(Theme.surface)
        }
    }

    private var cardSection: some View {
        Section {
            TextField("Card number", text: $vm.cardNumber)
                .keyboardType(.numberPad)
                .textContentType(.creditCardNumber)
            HStack {
                TextField("MM/YY", text: $vm.cardExpiry)
                    .keyboardType(.numbersAndPunctuation)
                Divider()
                TextField("CVV", text: $vm.cardCVV)
                    .keyboardType(.numberPad)
            }
            TextField("Name on card", text: $vm.cardName)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
        } header: {
            Text("Card").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
        } footer: {
            Label("Your card details are encrypted on this device and sent straight to Bank of Maldives. Nothing is stored.",
                  systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(Theme.inkDim)
        }
        .listRowBackground(Theme.surface)
    }

    private var payBar: some View {
        VStack(spacing: 8) {
            Button { Task { await vm.payByCard() } } label: { payLabel }
                .buttonStyle(BeaconButtonStyle(enabled: !vm.booking && vm.cardFormValid))
                .disabled(vm.booking || !vm.cardFormValid)
            Button("Pay on the bank's page instead") { showsBankPage = true }
                .font(.app(14, .semibold)).frame(minHeight: 32)
                .disabled(vm.booking)
        }
            .padding(.horizontal, Theme.Metric.gutter)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
    }

    @ViewBuilder
    private var payLabel: some View {
        if vm.booking {
            ProgressView().tint(Theme.seaDeep)
        } else {
            Label("Pay now", systemImage: "creditcard.fill")
        }
    }

    private var channelDialog: Binding<Bool> {
        Binding(get: { vm.pendingChannels != nil }, set: { if !$0 { vm.submitChannel(nil) } })
    }

    @ViewBuilder
    private var channelButtons: some View {
        ForEach(vm.pendingChannels ?? []) { channel in
            Button(channel.label) { vm.submitChannel(channel.value) }
        }
        Button("Cancel", role: .cancel) { vm.submitChannel(nil) }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.inkDim)
            Spacer()
            Text(value).fontWeight(.medium).foregroundStyle(Theme.ink)
        }
    }
}

/// Prompts for the one-time code the bank sent by SMS / email / authenticator.
private struct OTPSheet: View {
    @Bindable var vm: BookingViewModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Code", text: $vm.otpCode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .font(.title2.monospacedDigit())
                } header: {
                    Text("Enter the code").font(.niyamiCaption).foregroundStyle(Theme.inkDim)
                } footer: {
                    Text(footerText).foregroundStyle(vm.otpRetry ? Theme.beacon : Theme.inkDim)
                }
                .listRowBackground(Theme.surface)
            }
            .niyamiScreen()
            .navigationTitle("Confirm payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { vm.submitOTP(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") { vm.submitOTP(vm.otpCode) }
                        .disabled(vm.otpCode.filter(\.isNumber).count < 4)
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private var footerText: String {
        vm.otpRetry
            ? "That code wasn't accepted. Check it (or wait for a new one) and try again."
            : "Your bank just sent a one-time code to confirm this payment. Enter it to continue."
    }
}

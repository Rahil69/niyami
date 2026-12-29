//
//  RtlTicketView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// Buy a bus ticket: choose it, place a real order, pay by card natively.
struct RtlTicketView: View {
    let lineId: String
    @State private var model: RtlCheckoutModel
    @State private var confirming = false
    @Environment(\.dismiss) private var dismiss

    init(lineId: String) {
        self.lineId = lineId
        _model = State(initialValue: RtlCheckoutModel(lineId: lineId))
    }

    var body: some View {
        Group {
            switch model.phase {
            case .choosing: chooseStep
            case .paying:   payStep
            case .done:     doneStep
            }
        }
        .niyamiScreen()
        .navigationTitle("Bus ticket")
        .navigationBarTitleDisplayMode(.inline)
        .task { if model.tickets == nil { await model.load() } }
        .overlay { if model.busy { BusyOverlay(text: model.phase == .paying ? "Contacting your bank…" : "Placing your order…") } }
        .alert("Payment", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .confirmationDialog("Where should the bank send your code?",
                            isPresented: Binding(get: { model.pendingChannels != nil }, set: { if !$0 { model.submitChannel(nil) } }),
                            titleVisibility: .visible) {
            ForEach(model.pendingChannels ?? []) { channel in
                Button(channel.label) { model.submitChannel(channel.value) }
            }
            Button("Cancel", role: .cancel) { model.submitChannel(nil) }
        }
        .sheet(isPresented: $model.showOTP) { RtlOTPSheet(model: model) }
    }

    // MARK: - Choose

    @ViewBuilder private var chooseStep: some View {
        if model.tickets == nil, let error = model.loadError {
            Failure(message: error) { Task { await model.load() } }
        } else if model.tickets == nil {
            ProgressView().tint(Theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if (model.tickets?.types.isEmpty ?? true) {
            notSold
        } else {
            Form {
                if let line = model.line {
                    Section {
                        HStack(spacing: 12) {
                            Text(line.number).font(.app(14, .bold)).foregroundStyle(.white)
                                .frame(minWidth: 44, minHeight: 32).padding(.horizontal, 8)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color(rtlHex: line.color)))
                            Text(line.name).font(.app(15, .semibold)).foregroundStyle(Theme.ink)
                        }
                    }.listRowBackground(Theme.surface)
                }

                Section("Ticket") {
                    if (model.tickets?.types.count ?? 0) > 1 {
                        Picker("Type", selection: $model.selectedCode) {
                            ForEach(model.tickets?.types ?? [], id: \.code) { t in
                                Text(t.name).tag(Optional(t.code))
                            }
                        }
                    } else if let t = model.selectedType {
                        LabeledContent("Type", value: t.name)
                    }
                    if let fare = model.selectedType?.fare, !model.isDistance {
                        LabeledContent("Fare", value: "MVR \(fare.clean)")
                    }
                }.listRowBackground(Theme.surface)

                if model.isDistance {
                    Section("Journey") {
                        placePicker("From", selection: $model.fromCode)
                        placePicker("To", selection: $model.toCode)
                    }.listRowBackground(Theme.surface)
                }

                Section("Passengers") {
                    Stepper("\(model.count) passenger\(model.count == 1 ? "" : "s")", value: $model.count, in: 1...model.maxTickets)
                }.listRowBackground(Theme.surface)

                Section {
                    TextField("Email for the ticket", text: $model.email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Contact") } footer: {
                    Text("RTL emails your ticket and its QR code here.")
                }.listRowBackground(Theme.surface)
            }
            .safeAreaInset(edge: .bottom) { continueBar }
        }
    }

    private func placePicker(_ title: String, selection: Binding<String?>) -> some View {
        Picker(title, selection: selection) {
            Text("Select").tag(String?.none)
            ForEach(model.places, id: \.code) { p in Text(p.name).tag(Optional(p.code)) }
        }
    }

    private var continueBar: some View {
        Button { confirming = true } label: {
            Text(model.total.map { "Continue · MVR \($0.clean)" } ?? "Continue to payment")
        }
        .buttonStyle(BeaconButtonStyle(enabled: model.canOrder))
        .disabled(!model.canOrder)
        .padding(.horizontal, Theme.Metric.gutter).padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .confirmationDialog("Place this order with RTL?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Place order & pay", role: .destructive) { Task { await model.placeOrderAndPay() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This books a real ticket with RTL. You pay by card next — nothing is charged until then.")
        }
    }

    private var notSold: some View {
        VStack(spacing: 10) {
            Image(systemName: "ticket").font(.app(26)).foregroundStyle(Theme.inkFaint)
            Text("Not sold in the app").font(.app(16, .semibold)).foregroundStyle(Theme.inkDim)
            Text("RTL only sells this route's tickets on its own site.")
                .font(.niyamiCaption).foregroundStyle(Theme.inkFaint).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(Theme.Metric.gutter)
    }

    // MARK: - Pay (native BML card — same as Maldivian)

    private var payStep: some View {
        Form {
            if let page = model.payPage {
                Section {
                    LabeledContent("Pay to", value: page.merchantName.isEmpty ? "RTL" : page.merchantName)
                    LabeledContent("Amount", value: "\(page.currency) \(String(format: "%.2f", page.amount))")
                }.listRowBackground(Theme.surface)
            }
            Section {
                TextField("Card number", text: $model.cardNumber).keyboardType(.numberPad).textContentType(.creditCardNumber)
                HStack {
                    TextField("MM/YY", text: $model.cardExpiry).keyboardType(.numbersAndPunctuation)
                    Divider()
                    TextField("CVV", text: $model.cardCVV).keyboardType(.numberPad)
                }
                TextField("Name on card", text: $model.cardName).textInputAutocapitalization(.characters).autocorrectionDisabled()
            } header: { Text("Card") } footer: {
                Label("Your card is encrypted on this device and sent straight to Bank of Maldives. Nothing is stored.",
                      systemImage: "lock.fill").font(.caption).foregroundStyle(Theme.inkDim)
            }.listRowBackground(Theme.surface)
        }
        .safeAreaInset(edge: .bottom) {
            Button { Task { await model.payByCard() } } label: { Label("Pay now", systemImage: "creditcard.fill") }
                .buttonStyle(BeaconButtonStyle(enabled: model.cardFormValid && !model.busy))
                .disabled(!model.cardFormValid || model.busy)
                .padding(.horizontal, Theme.Metric.gutter).padding(.vertical, 12)
                .background(.ultraThinMaterial)
        }
    }

    // MARK: - Done

    private var doneStep: some View {
        VStack(spacing: 16) {
            Spacer()
            Circle().fill(Theme.accent.opacity(0.12)).frame(width: 84, height: 84)
                .overlay(Image(systemName: "checkmark").font(.app(34, .bold)).foregroundStyle(Theme.accent))
            Text("Paid").font(.niyamiDisplay).foregroundStyle(Theme.ink)
            Text("RTL has emailed your ticket and its QR code to \(model.email).")
                .font(.niyamiBody).foregroundStyle(Theme.inkDim).multilineTextAlignment(.center).frame(maxWidth: 300)
            if let ref = model.reference {
                Text("Booking \(ref)").font(.niyamiReadout).foregroundStyle(Theme.inkDim)
            }
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(BeaconButtonStyle())
                .padding(.horizontal, Theme.Metric.gutter).padding(.bottom, 12)
        }
        .padding(Theme.Metric.gutter)
    }
}

/// One-time code entry for the bus payment's 3-D Secure step.
private struct RtlOTPSheet: View {
    @Bindable var model: RtlCheckoutModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Code", text: $model.otpCode)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode)
                        .font(.title2.monospacedDigit())
                } header: { Text("Enter the code") } footer: {
                    Text(model.otpRetry
                         ? "That code wasn't accepted. Check it (or wait for a new one) and try again."
                         : "Your bank just sent a one-time code to confirm this payment.")
                        .foregroundStyle(model.otpRetry ? Theme.accent : Theme.inkDim)
                }.listRowBackground(Theme.surface)
            }
            .niyamiScreen()
            .navigationTitle("Confirm payment").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.submitOTP(nil) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") { model.submitOTP(model.otpCode) }
                        .disabled(model.otpCode.filter(\.isNumber).count < 4)
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

extension Double {
    /// "10" not "10.0", "7.5" kept.
    var clean: String {
        self == rounded() ? String(Int(self)) : String(format: "%.2f", self)
    }
}

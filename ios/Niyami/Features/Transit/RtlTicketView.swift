//
//  RtlTicketView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// Pay for a bus or ferry ticket. The search already settled the trip, so this is
/// one page: check it, add an email and a card, pay.
struct RtlTicketView: View {
    let order: TicketRequest
    @State private var model: RtlCheckoutModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTyping: Bool

    init(order: TicketRequest) {
        self.order = order
        _model = State(initialValue: RtlCheckoutModel(order))
    }

    var body: some View {
        Group {
            if model.isPaid { doneStep } else { payStep }
        }
        .niyamiScreen()
        .navigationTitle(order.lineId.hasPrefix(RtlService.bus.rawValue) ? "Bus ticket" : "Ferry ticket")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.busy)
        .task { if model.tickets == nil { await model.load() } }
        .overlay { if model.busy { BusyOverlay(text: model.payPage == nil ? "Placing your order…" : "Contacting your bank…") } }
        .alert("Payment", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .confirmationDialog("Where should the bank send your code?",
                            isPresented: Binding(get: { model.pendingChannels != nil }, set: { _ in }),
                            titleVisibility: .visible) {
            ForEach(model.pendingChannels ?? []) { channel in
                Button(channel.label) { model.submitChannel(channel.value) }
            }
            Button("Cancel", role: .cancel) { model.submitChannel(nil) }
        }
        .sheet(isPresented: $model.showOTP) { RtlOTPSheet(model: model) }
        .sheet(isPresented: $model.showsBankPage, onDismiss: { Task { await model.leftBankPage() } }) {
            if let url = model.bankPage { BankPageView(url: url).ignoresSafeArea() }
        }
        .fullScreenCover(item: $model.check) { BankCheckView(page: $0, onEnd: model.endCheck) }
    }

    // MARK: - Pay

    @ViewBuilder private var payStep: some View {
        if model.tickets == nil, let error = model.loadError {
            Failure(message: error) { Task { await model.load() } }
        } else if model.tickets == nil {
            ProgressView().tint(Theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if (model.tickets?.types.isEmpty ?? true) {
            notSold
        } else {
            Form {
                tripSection
                Section {
                    TextField("Email for the ticket", text: $model.email)
                        .keyboardType(.emailAddress).textContentType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($isTyping)
                        .disabled(model.isOrdered)
                } footer: {
                    Text("RTL emails your ticket and its QR code here.")
                }.listRowBackground(Theme.surface)
                cardSection
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { payBar }
        }
    }

    private var tripSection: some View {
        Section {
            if let line = model.line {
                HStack(spacing: 12) {
                    Text(line.number).font(.app(14, .bold)).foregroundStyle(.white)
                        .frame(minWidth: 44, minHeight: 32).padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color(rtlHex: line.color)))
                    Text(order.from.isEmpty ? line.name : "\(order.from) → \(order.to)")
                        .font(.app(15, .semibold)).foregroundStyle(Theme.ink)
                }
            }
            Group {
                if (model.tickets?.types.count ?? 0) > 1 {
                    Picker("Ticket", selection: $model.selectedCode) {
                        ForEach(model.tickets?.types ?? [], id: \.code) { t in
                            Text(t.name).tag(Optional(t.code))
                        }
                    }
                } else if let t = model.selectedType {
                    LabeledContent("Ticket", value: t.name)
                }
                if model.needsJourney {
                    placePicker("From", selection: $model.fromCode)
                    placePicker("To", selection: $model.toCode)
                }
                Stepper("\(model.count) passenger\(model.count == 1 ? "" : "s")", value: $model.count, in: 1...model.maxTickets)
            }
            .disabled(model.isOrdered)
        } footer: {
            if model.lacksReturn {
                Text("RTL only sells single tickets here. This is for one way; buy another for the way back.")
            }
        }.listRowBackground(Theme.surface)
    }

    private func placePicker(_ title: String, selection: Binding<String?>) -> some View {
        Picker(title, selection: selection) {
            Text("Select").tag(String?.none)
            ForEach(model.places, id: \.code) { p in Text(p.name).tag(Optional(p.code)) }
        }
    }

    private var cardSection: some View {
        Section {
            TextField("Card number", text: $model.cardNumber).keyboardType(.numberPad).textContentType(.creditCardNumber).focused($isTyping)
            HStack {
                TextField("MM/YY", text: $model.cardExpiry).keyboardType(.numbersAndPunctuation).focused($isTyping)
                Divider()
                TextField("CVV", text: $model.cardCVV).keyboardType(.numberPad).focused($isTyping)
            }
            TextField("Name on card", text: $model.cardName).textInputAutocapitalization(.characters).autocorrectionDisabled()
                .focused($isTyping)
        } header: { Text("Card") } footer: {
            Label("Your card is encrypted on this device and sent straight to Bank of Maldives. Nothing is stored.",
                  systemImage: "lock.fill").font(.caption).foregroundStyle(Theme.inkDim)
        }.listRowBackground(Theme.surface)
    }

    private var payBar: some View {
        VStack(spacing: 8) {
            Button { Task { await model.pay() } } label: {
                Label(model.amount.map { "Pay MVR \($0.clean)" } ?? "Pay", systemImage: "creditcard.fill")
            }
            .buttonStyle(BeaconButtonStyle(enabled: model.canPay))
            .disabled(!model.canPay)
            // Out of the way of the fields while the keyboard is up.
            if !isTyping {
                Button("Pay on the bank's page instead") { Task { await model.openBankPage() } }
                    .font(.app(14, .semibold)).frame(minHeight: 32)
                    .disabled(!model.canOrder)
                Text("Either one places a real order with RTL.")
                    .font(.niyamiCaption).foregroundStyle(Theme.inkDim)
            }
        }
        .padding(.horizontal, Theme.Metric.gutter).padding(.vertical, 12)
        .background(.ultraThinMaterial)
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

    // MARK: - Done

    private var doneStep: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                Label("Paid", systemImage: "checkmark.circle.fill")
                    .font(.app(22, .semibold)).foregroundStyle(Theme.ink)
                Text(model.isUntold
                     ? "Your payment went through, but RTL hasn't confirmed it yet. If no ticket shows up here or at \(model.email), give RTL the booking number below."
                     : "Your ticket is also on the home page. RTL also emails it to \(model.email).")
                    .font(.niyamiBody).foregroundStyle(Theme.inkDim).multilineTextAlignment(.center).frame(maxWidth: 320)
                if let id = model.ticketID { RtlTicketCodes(id: id) }
            }
            .padding(Theme.Metric.gutter)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Done") { dismiss() }
                .buttonStyle(BeaconButtonStyle())
                .padding(.horizontal, Theme.Metric.gutter).padding(.vertical, 12)
                .background(.ultraThinMaterial)
        }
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

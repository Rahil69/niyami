//
//  RtlCheckoutModel.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import Observation

/// Drives one RTL bus-ticket purchase: pick a ticket, place a real order, then
/// pay by card **natively** through Bank of Maldives — the same `BmlCardPayClient`
/// the Maldivian flight payment uses. No webview.
@MainActor
@Observable
final class RtlCheckoutModel {
    enum Phase: Equatable { case choosing, paying, done }

    let lineId: String
    private let store = RtlStore.shared
    private let bank = BmlCardPayClient()

    private(set) var line: TransitLine?
    private(set) var tickets: Tickets?
    private(set) var loadError: String?

    // Selection
    var selectedCode: String?
    var count = 1
    var email = ""
    var fromCode: String?
    var toCode: String?

    // Flow
    var phase: Phase = .choosing
    var busy = false
    var error: String?
    private(set) var reference: String?

    // Payment
    private(set) var payPage: BmlCardPayClient.PayPage?
    var cardNumber = ""
    var cardExpiry = ""
    var cardCVV = ""
    var cardName = ""
    var pendingChannels: [BmlCardPayClient.Channel]?
    var showOTP = false
    var otpRetry = false
    var otpCode = ""
    private var channelCont: CheckedContinuation<String?, Never>?
    private var otpCont: CheckedContinuation<String?, Never>?

    init(lineId: String) { self.lineId = lineId }

    // MARK: - Derived

    var selectedType: TicketType? { tickets?.types.first { $0.code == selectedCode } }
    var isDistance: Bool { selectedType.map { !$0.fares.isEmpty } ?? false }
    var places: [Place] { selectedType?.places ?? [] }
    var maxTickets: Int { max(1, tickets?.maxTickets ?? 1) }

    var unitFare: Double? {
        guard let type = selectedType else { return nil }
        if type.fares.isEmpty { return type.fare }
        guard let from = fromCode, let to = toCode else { return nil }
        return type.fares.first { $0.from == from && $0.to == to }?.fare
    }

    var total: Double? { unitFare.map { $0 * Double(count) } }

    var canOrder: Bool {
        selectedType != nil && Self.isEmail(email) && (1...maxTickets).contains(count)
            && (!isDistance || unitFare != nil)
    }

    var cardFormValid: Bool { buildCard() != nil }

    // MARK: - Load

    func load() async {
        loadError = nil
        do {
            await store.loadIfNeeded()
            line = store.busLines.first { $0.id == lineId }
            let t = try await store.tickets(lineId)
            tickets = t
            selectedCode = t.types.first?.code
        } catch {
            loadError = (error as? TransportError)?.errorDescription ?? "Couldn't load tickets for this route."
        }
    }

    // MARK: - Order + pay

    /// Places the REAL order and opens its BML payment page. Called only after the
    /// user confirms.
    func placeOrderAndPay() async {
        guard let type = selectedType else { return }
        busy = true
        defer { busy = false }
        do {
            let order = TicketOrder(
                lineId: lineId, ticketType: type.code, count: count, email: email.trimmed,
                from: isDistance ? fromCode : nil, to: isDistance ? toCode : nil
            )
            let placed = try await store.buy(order)
            reference = placed.bookingId
            guard let id = BmlCardPayClient.transactionId(from: placed.paymentURL) else {
                error = "Your order was placed, but the payment page couldn't be opened. It's released if unpaid."
                return
            }
            switch await bank.fetchPayPage(transactionId: id) {
            case .ready(let page):
                payPage = page
                phase = .paying
            case .blocked:
                error = "The bank's page needs a browser right now. Your unpaid order is released shortly."
            case .error(let message):
                error = message
            }
        } catch {
            self.error = (error as? TransportError)?.errorDescription ?? "Couldn't place the order."
        }
    }

    func payByCard() async {
        guard let page = payPage, let card = buildCard() else { return }
        busy = true
        defer { busy = false }
        switch await bank.pay(page: page, card: card, delegate: self) {
        case .success:
            phase = .done
        case .failure(let message):
            error = message
        case .cloudflareBlocked:
            error = "This card needs a browser step the app can't do yet. Try another card, or pay on RTL's site."
        case .cancelled:
            break
        }
    }

    func submitChannel(_ value: String?) {
        pendingChannels = nil
        channelCont?.resume(returning: value)
        channelCont = nil
    }

    func submitOTP(_ code: String?) {
        showOTP = false
        otpCont?.resume(returning: code)
        otpCont = nil
    }

    // MARK: - Helpers

    private func buildCard() -> BmlCardPayClient.Card? {
        let pan = cardNumber.filter(\.isNumber)
        let digits = cardExpiry.filter(\.isNumber)
        let cvv = cardCVV.filter(\.isNumber)
        guard pan.count >= 12, digits.count == 4, cvv.count >= 3, !cardName.trimmed.isEmpty else { return nil }
        let mm = String(digits.prefix(2)), yy = String(digits.suffix(2))
        guard (1...12).contains(Int(mm) ?? 0) else { return nil }
        return .init(pan: pan, expiryMonth: mm, expiryYear: yy, cvv: cvv, holderName: cardName.trimmed)
    }

    static func isEmail(_ s: String) -> Bool {
        s.range(of: "^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", options: .regularExpression) != nil
    }
}

extension RtlCheckoutModel: BmlThreeDSDelegate {
    func chooseChannel(_ options: [BmlCardPayClient.Channel]) async -> String? {
        await withCheckedContinuation { cont in
            channelCont = cont
            pendingChannels = options
        }
    }

    func enterOTP(retry: Bool) async -> String? {
        await withCheckedContinuation { cont in
            otpCont = cont
            otpRetry = retry
            otpCode = ""
            showOTP = true
        }
    }
}

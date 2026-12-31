//
//  RtlCheckoutModel.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import Observation

/// The trip a search settled on, as the ticket page needs it.
struct TicketRequest: Hashable {
    let lineId: String
    var from = ""
    var to = ""
    /// Their short codes, as "MLE".
    var shortFrom = ""
    var shortTo = ""
    var count = 1
    var isReturn = false
}

/// Drives one RTL bus or ferry ticket purchase: place a real order and pay it
/// by card **natively** through Bank of Maldives — the same `BmlCardPayClient`
/// the Maldivian flight payment uses. No webview.
@MainActor
@Observable
final class RtlCheckoutModel {
    private let request: TicketRequest
    private var lineId: String { request.lineId }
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
    private(set) var isPaid = false
    var busy = false
    var error: String?
    private(set) var reference: String?
    /// The order RTL is holding. Once there is one it's paid, never placed again.
    private var placed: PlacedOrder?
    /// This purchase in the log, and the ticket it becomes.
    private(set) var ticketID: UUID?
    private let log = AttemptLog.shared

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
    /// The bank's own page, when its check has to run in a browser.
    var check: BmlCardPayClient.CheckPage?
    /// The bank's page, for paying there instead of with the card form.
    var bankPage: URL?
    var showsBankPage = false
    /// Paid, but RTL's site couldn't be told, so its email may not come.
    private(set) var isUntold = false
    /// The card was sent and the bank never said how it ended.
    private var isUnsure = false
    private var channelCont: CheckedContinuation<String?, Never>?
    private var otpCont: CheckedContinuation<String?, Never>?
    private var checkCont: CheckedContinuation<BmlCardPayClient.CheckEnd, Never>?

    init(_ request: TicketRequest) {
        self.request = request
        count = request.count
        email = UserDefaults.standard.string(forKey: Self.emailKey)
            ?? PassengerStore.shared.passengers.first { !$0.email.isEmpty }?.email ?? ""
        // The search usually has these already, so the page opens complete.
        if let known = store.knownTickets(request.lineId) { use(known) }
    }

    private static let emailKey = "rtl.ticketEmail"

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

    /// What the button says: the bank's figure once it has one.
    var amount: Double? { payPage?.amount ?? total }

    var isOrdered: Bool { placed != nil }

    /// Island-priced, but the search's places aren't among RTL's: ask.
    private(set) var needsJourney = false

    /// A return was asked for and RTL has none on this route.
    var lacksReturn: Bool {
        request.isReturn && !(tickets?.types.contains { Self.isReturn($0) } ?? true)
    }

    /// Everything but the card is filled in.
    var canOrder: Bool {
        !busy && selectedType != nil && total != nil && Self.isEmail(email) && (1...maxTickets).contains(count)
    }

    var canPay: Bool { canOrder && buildCard() != nil }

    // MARK: - Load

    func load() async {
        loadError = nil
        do {
            use(try await store.tickets(lineId))
        } catch {
            loadError = (error as? TransportError)?.errorDescription ?? "Couldn't load tickets for this route."
        }
    }

    private func use(_ found: Tickets) {
        line = (store.busLines + store.ferries).first { $0.id == lineId }
        tickets = found
        let single = found.types.first { $0.name.lowercased().contains("single") }
        let wanted = request.isReturn ? found.types.first(where: Self.isReturn) ?? single : single
        selectedCode = (wanted ?? found.types.first)?.code
        count = min(max(count, 1), maxTickets)
        let code = { (name: String) in self.places.first { Island.key($0.name) == Island.key(name) }?.code }
        fromCode = code(request.from)
        toCode = code(request.to)
        needsJourney = isDistance && (fromCode == nil || toCode == nil)
    }

    private static func isReturn(_ type: TicketType) -> Bool { type.name.lowercased().contains("return") }

    // MARK: - Order + pay

    /// Places the REAL order, then pays it. Only ever called from the Pay button.
    /// Trying again after a failure pays the same order rather than placing another.
    func pay() async {
        guard canPay, let card = buildCard() else { return }
        busy = true
        defer { busy = false; logOutcome() }

        if payPage == nil {
            guard let page = await openOrder() else { return }
            payPage = page
            if page.isPaid { return await finish(page) }
            // Never charge a figure that wasn't on the button.
            if let total, page.currency != "MVR" || abs(page.amount - total) > 0.005 {
                error = "The bank is asking for \(page.currency) \(page.amount.clean), not MVR \(total.clean). Press Pay again if that's all right."
                return
            }
        } else if let known = payPage {
            // Never send a card for something that is paid.
            guard case .ready(let now) = await bank.fetchPayPage(transactionId: known.transactionId) else {
                error = isUnsure ? Self.unsure : "Couldn't reach the bank. Your card wasn't used."
                return
            }
            if now.isPaid { return await finish(now) }
            if isUnsure {
                isUnsure = false
                error = "The bank has no payment for this order. Press Pay to try again."
                return
            }
            payPage = now
        }
        guard let page = payPage else { return }
        guard page.supportsCard else {
            error = "This order can't be paid by card in the app. Your card wasn't used."
            return
        }
        switch await bank.pay(page: page, card: card, delegate: self) {
        case .success(let merchantNotified):
            settle(told: merchantNotified)
        case .failure(let message, unknown: false):
            error = message
        case .failure(_, unknown: true):
            await askHowItEnded(page)
        case .cloudflareBlocked:
            error = "This card needs a browser step the app can't do yet. Try another card, or pay on RTL's site."
        case .cancelled:
            break
        }
    }

    /// Places the REAL order if there isn't one yet, and opens the bank's page for it.
    func openBankPage() async {
        guard canOrder else { return }
        busy = true
        defer { busy = false; logOutcome() }
        if payPage == nil { payPage = await openOrder() }
        if let page = payPage, page.isPaid { return await finish(page) }
        // The app being turned away from the page doesn't stop Safari.
        guard let url = placed?.paymentURL, let id = BmlCardPayClient.transactionId(from: url) else { return }
        error = nil
        bankPage = BmlCardPayClient.pageURL(id)
        showsBankPage = bankPage != nil
    }

    /// Back from the bank's page: see whether it was paid there.
    func leftBankPage() async {
        guard let url = placed?.paymentURL, let id = BmlCardPayClient.transactionId(from: url) else { return }
        busy = true
        defer { busy = false }
        if case .ready(let page) = await bank.fetchPayPage(transactionId: id) {
            payPage = page
            if page.isPaid { await finish(page) }
        } else {
            error = "Couldn't check with the bank. If you paid, RTL emails your ticket."
        }
    }

    private static let unsure = "Your card was sent, but the bank hasn't said whether it was charged. Check your bank before anything else. Pressing Pay looks it up again first."

    private func finish(_ page: BmlCardPayClient.PayPage) async {
        settle(told: await bank.returnToMerchant(page.transactionId))
    }

    private func settle(told: Bool) {
        isUntold = !told
        isPaid = true
        // What the bank took, which can differ from RTL's list.
        if let page = payPage { log.setPrice(ticketID, "\(page.currency) \(page.amount.clean)") }
        log.paid(ticketID)
    }

    /// What the log says about a try that wasn't paid.
    private func logOutcome() {
        guard !isPaid, let error else { return }
        log.update(ticketID, isUnsure ? .unsure : .failed, note: error)
    }

    private func logOrder(_ type: TicketType) {
        guard let line else { return }
        let isTrip = !request.from.isEmpty && !request.to.isEmpty
        let ticket = Ticket(
            origin: isTrip ? request.shortFrom : line.number, destination: isTrip ? request.shortTo : "RTL",
            cityFrom: request.from, cityTo: request.to, airline: "RTL", reference: "", date: Date(),
            priceText: total.map { "MVR \($0.clean)" } ?? "",
            rtl: RtlTicket(service: line.service, line: line.number, color: line.color)
        )
        ticketID = ticket.id
        log.begin(ticket)
    }

    private func askHowItEnded(_ page: BmlCardPayClient.PayPage) async {
        if await bank.turnedOutPaid(page.transactionId) { return await finish(page) }
        isUnsure = true
        error = Self.unsure
    }

    private func openOrder() async -> BmlCardPayClient.PayPage? {
        if placed == nil {
            guard let type = selectedType else { return nil }
            UserDefaults.standard.set(email.trimmed, forKey: Self.emailKey)
            logOrder(type)
            do {
                let order = try await store.buy(TicketOrder(
                    lineId: lineId, ticketType: type.code, count: count, email: email.trimmed,
                    from: isDistance ? fromCode : nil, to: isDistance ? toCode : nil
                ))
                placed = order
                reference = order.bookingId
                log.setReference(ticketID, order.bookingId)
                if let id = BmlCardPayClient.transactionId(from: order.paymentURL) { log.setTransaction(ticketID, id) }
            } catch {
                self.error = (error as? TransportError)?.errorDescription ?? "Couldn't place the order."
                return nil
            }
        }
        guard let placed, let id = BmlCardPayClient.transactionId(from: placed.paymentURL) else {
            error = "Your order was placed, but the payment page couldn't be opened. It's released if unpaid."
            return nil
        }
        switch await bank.fetchPayPage(transactionId: id) {
        case .ready(let page):
            return page
        case .blocked:
            error = "The bank's page needs a browser right now. Your unpaid order is released shortly."
        case .error(let message):
            error = message
        }
        return nil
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

    func endCheck(_ end: BmlCardPayClient.CheckEnd) {
        check = nil
        checkCont?.resume(returning: end)
        checkCont = nil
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

    func finishCheck(_ page: BmlCardPayClient.CheckPage) async -> BmlCardPayClient.CheckEnd {
        await withCheckedContinuation { cont in
            checkCont = cont
            check = page
        }
    }
}

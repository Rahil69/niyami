//
//  Attempt.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import Foundation

/// One try at buying a ticket, as the Activity page lists it. It has everything the
/// ticket needs, so a payment that is only found out later still becomes one.
struct Attempt: Identifiable, Codable, Equatable {
    enum State: String, Codable { case unpaid, paid, failed, unsure }

    var ticket: Ticket
    var state: State = .unpaid
    /// What went wrong, or is still to come.
    var note: String?
    /// The bank's number for the payment, once there is one.
    var transactionId: String?
    var startedAt = Date()

    var id: UUID { ticket.id }
}

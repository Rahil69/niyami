//
//  RtlPass.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import Foundation

/// What a bus or ferry ticket has beyond a flight's.
struct RtlTicket: Codable, Equatable {
    var service: RtlService
    /// The route it was bought for, as "R2".
    var line = ""
    var color = ""
    var passes: [RtlPass] = []

    /// When the last of its codes stops working, if RTL said.
    var until: Date? { passes.compactMap(\.until).max() }
}

/// One code to show on board, with what RTL printed beside it.
struct RtlPass: Codable, Equatable {
    var number: String?
    /// The picture of the QR code, as a PNG.
    var code: Data
    var type: String?
    var trips: String?
    var from: Date?
    var until: Date?
    var routes: [String] = []
}

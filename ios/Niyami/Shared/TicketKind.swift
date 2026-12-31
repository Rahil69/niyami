//
//  TicketKind.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import Foundation

/// What a ticket is for.
enum TicketKind: String, CaseIterable, Identifiable {
    case flight, bus, ferry
    var id: String { rawValue }

    var title: String {
        switch self {
        case .flight: return "Flight"
        case .bus:    return "Bus"
        case .ferry:  return "Ferry"
        }
    }

    var plural: String {
        switch self {
        case .flight: return "Flights"
        case .bus:    return "Buses"
        case .ferry:  return "Ferries"
        }
    }

    var icon: String {
        switch self {
        case .flight: return "airplane"
        case .bus:    return "bus"
        case .ferry:  return "ferry"
        }
    }
}

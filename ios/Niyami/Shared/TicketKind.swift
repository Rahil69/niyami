//
//  TicketKind.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// What a ticket is for, with its colour: red for flights, blue for RTL.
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

    var color: Color {
        switch self {
        case .flight:      return Color(hex: 0xD4483B)
        case .bus, .ferry: return Color(hex: 0x1583CB)
        }
    }
}

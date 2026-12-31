//
//  ChangeLog.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import Foundation

/// What's new in the app, for the Inbox. Add to the top when something ships, with
/// the next number: that's what puts the badge on the tab.
struct ChangeLog: Identifiable {
    let id: Int
    let date: String
    let title: String
    let icon: String
    let points: [String]

    static let all: [ChangeLog] = [
        ChangeLog(id: 4, date: "31 Dec 2026", title: "A fresh look", icon: "sparkles", points: [
            "A new home screen, and new menus and messages to match.",
            "A new bar at the bottom, with an Inbox for news like this.",
        ]),
        ChangeLog(id: 3, date: "31 Dec 2026", title: "Your tickets, in the app", icon: "ticket", points: [
            "Bus and ferry tickets stay here with their QR codes.",
            "Activity lists your trips and payments.",
            "Add a ticket you already bought with its booking number, or a flight with its reference and last name.",
            "Pay for Maldivian flights by card without leaving the app.",
        ]),
        ChangeLog(id: 2, date: "30 Dec 2026", title: "Buses and ferries", icon: "bus", points: [
            "Find RTL buses and ferries between islands and stops, starting near you.",
            "Pull the page down for the map, and follow a bus as it moves.",
            "Buy your ticket by card.",
        ]),
        ChangeLog(id: 1, date: "29 Dec 2026", title: "Flights", icon: "airplane", points: [
            "Search Maldivian flights and book them here.",
        ]),
    ]

    static var latest: Int { all.first?.id ?? 0 }
    /// Where the number of the last one that was read is kept.
    static let seenKey = "changeLogSeen"
}

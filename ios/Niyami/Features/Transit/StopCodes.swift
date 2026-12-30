//
//  StopCodes.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import Foundation

/// Airport-style three-letter codes for stops. RTL only numbers its stops, so
/// these are ours: read out of the stop's name, and unique within the list given.
enum StopCodes {
    /// Words that say nothing about which stop it is.
    private static let filler: Set<String> = ["BUS", "STOP", "OPP", "OP", "NO", "THE"]

    /// Codes by stop id.
    static func assign(to stops: [Stop]) -> [String: String] {
        var taken: Set<String> = []
        var codes: [String: String] = [:]
        // In RTL's own numbering, so a newly added stop doesn't reshuffle the rest.
        for stop in stops.sorted(by: { RtlReply.naturalLess($0.id, $1.id) }) {
            let code = code(for: stop.name, taken: taken)
            taken.insert(code)
            codes[stop.id] = code
        }
        return codes
    }

    private static func code(for name: String, taken: Set<String>) -> String {
        let all = words(in: name)
        var words = all.filter { !filler.contains($0) }
        if words.joined().count < 3 { words = all }
        let letters = Array(words.joined())

        var natural: [String] = []
        if words.count >= 3 { natural.append(String(words.prefix(3).compactMap(\.first))) }
        if words.count == 2, words[1].count >= 2 { natural.append(String(words[0].prefix(1) + words[1].prefix(2))) }
        if letters.count >= 3 { natural.append(String(letters.prefix(3))) }
        if let free = natural.first(where: { !taken.contains($0) }) { return free }

        // The first letter, then any two later ones in the order they're written.
        if letters.count >= 3 {
            for i in 1..<(letters.count - 1) {
                for j in (i + 1)..<letters.count {
                    let code = String([letters[0], letters[i], letters[j]])
                    if !taken.contains(code) { return code }
                }
            }
        }

        // Too short, or every spelling is used: take the next free code.
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        for first in [letters.first ?? "X"] + alphabet {
            for second in alphabet {
                for third in alphabet {
                    let code = String([first, second, third])
                    if !taken.contains(code) { return code }
                }
            }
        }
        return "XXX"
    }

    /// Plain A–Z words: accents folded, apostrophes closed up, digits dropped.
    private static func words(in name: String) -> [String] {
        name.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .uppercased()
            .filter { $0 != "'" && $0 != "’" }
            .split { !("A"..."Z").contains($0) }
            .map(String.init)
    }
}

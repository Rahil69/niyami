//
//  LineCache.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import Foundation

/// RTL's routes from last time, so the page opens filled in while today's load.
/// Departures are left out: yesterday's would be wrong.
struct LineCache {
    let name: String

    private var url: URL {
        URL.cachesDirectory.appending(path: "rtl-\(name).json")
    }

    func read() -> [TransitLine] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([TransitLine].self, from: data)) ?? []
    }

    func write(_ lines: [TransitLine]) {
        let url = url
        Task.detached(priority: .utility) {
            let bare = lines.map { line in
                TransitLine(id: line.id, service: line.service, code: line.code, number: line.number,
                            name: line.name, area: line.area, color: line.color, fare: line.fare,
                            stops: line.stops.map { LineStop(id: $0.id, name: $0.name, point: $0.point, departures: []) },
                            zoneCode: line.zoneCode)
            }
            try? JSONEncoder().encode(bare).write(to: url, options: .atomic)
        }
    }
}

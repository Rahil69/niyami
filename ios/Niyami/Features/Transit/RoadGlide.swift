//
//  RoadGlide.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import Foundation

/// A point in metres east and north of the road's first point.
struct RoadPoint: Equatable {
    var x: Double
    var y: Double

    func distance(to o: RoadPoint) -> Double { hypot(o.x - x, o.y - y) }
}

/// The road a route follows, for moving buses along it rather than through
/// buildings. RTL draws it as one line, in the direction the bus drives it.
struct Road {
    private let origin: LngLat
    private let lngScale: Double
    private static let latScale = 110_574.0
    private var lines: [(points: [RoadPoint], along: [Double])] = []

    init(segments: [[LngLat]]) {
        origin = segments.first?.first ?? LngLat(lng: 73.5, lat: 4.2)
        lngScale = 111_320 * cos(origin.lat * .pi / 180)
        for segment in segments where segment.count > 1 {
            let points = segment.map(point)
            var along = [0.0]
            for (a, b) in zip(points, points.dropFirst()) { along.append(along[along.count - 1] + a.distance(to: b)) }
            lines.append((points, along))
        }
    }

    func point(_ p: LngLat) -> RoadPoint {
        RoadPoint(x: (p.lng - origin.lng) * lngScale, y: (p.lat - origin.lat) * Self.latScale)
    }

    func lngLat(_ p: RoadPoint) -> LngLat {
        LngLat(lng: origin.lng + p.x / lngScale, lat: origin.lat + p.y / Self.latScale)
    }

    /// The way along the road from `a` to `b`; straight there when the road doesn't
    /// plausibly explain the move.
    func way(from a: RoadPoint, to b: RoadPoint) -> [RoadPoint] {
        let straight = a.distance(to: b)
        guard straight > 6 else { return [a, b] }
        var best: (score: Double, way: [RoadPoint])?
        for line in lines {
            let starts = spots(near: a, on: line), ends = spots(near: b, on: line)
            for s in starts {
                for e in ends {
                    let length = e.along - s.along
                    guard length > 0, length < straight * 2.5 + 80 else { continue }
                    let score = s.off + e.off + (length - straight) * 0.2
                    if best == nil || score < best!.score {
                        let between = line.points.indices
                            .filter { line.along[$0] > s.along && line.along[$0] < e.along }
                            .map { line.points[$0] }
                        best = (score, [a] + between + [e.point])
                    }
                }
            }
        }
        return best?.way ?? [a, b]
    }

    /// The road's direction beside a point, as a compass heading.
    func heading(at p: RoadPoint) -> Double? {
        lines.flatMap { spots(near: p, on: $0) }.min { $0.off < $1.off }?.heading
    }

    private struct Spot { let along: Double; let off: Double; let point: RoadPoint; let heading: Double }

    /// Everywhere the road passes close by: a street driven both ways gives two.
    private func spots(near p: RoadPoint, on line: (points: [RoadPoint], along: [Double])) -> [Spot] {
        var out: [Spot] = []
        var run: Spot?
        for i in 0..<(line.points.count - 1) {
            let a = line.points[i], b = line.points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let squared = dx * dx + dy * dy
            guard squared > 0 else { continue }
            let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / squared, 0), 1)
            let q = RoadPoint(x: a.x + dx * t, y: a.y + dy * t)
            let off = q.distance(to: p)
            if off < 40 {
                if run == nil || off < run!.off {
                    run = Spot(along: line.along[i] + squared.squareRoot() * t, off: off, point: q,
                               heading: compass(dx, dy))
                }
            } else if let r = run {
                out.append(r)
                run = nil
            }
        }
        if let run { out.append(run) }
        return out
    }
}

/// Degrees clockwise from north.
func compass(_ dx: Double, _ dy: Double) -> Double {
    let d = atan2(dx, dy) * 180 / .pi
    return d < 0 ? d + 360 : d
}

/// One bus gliding between the positions RTL reports. They come about every ten
/// seconds, so each move is spread over the time the last one took: the bus keeps
/// rolling at the speed it's really doing, one report behind.
struct RoadGlide {
    private(set) var position: RoadPoint
    private(set) var heading: Double
    private var way: [RoadPoint]
    private var along: [Double] = [0]
    private var started: TimeInterval
    private var duration: TimeInterval = 0
    private var reported: RoadPoint
    private var reportedAt: TimeInterval
    private var turnedAt: TimeInterval

    init(at p: RoadPoint, heading: Double, now: TimeInterval) {
        position = p; self.heading = heading; way = [p]
        started = now; reported = p; reportedAt = now; turnedAt = now
    }

    var isMoving: Bool { way.count > 1 }

    mutating func report(_ p: RoadPoint, on road: Road, now: TimeInterval) {
        guard p != reported else { return }
        let gap = now - reportedAt
        reported = p; reportedAt = now
        if position.distance(to: p) > 1500 {          // lost for a while: just be there
            self = RoadGlide(at: p, heading: road.heading(at: p) ?? heading, now: now)
            return
        }
        way = road.way(from: position, to: p)
        along = [0]
        for (a, b) in zip(way, way.dropFirst()) { along.append(along[along.count - 1] + a.distance(to: b)) }
        started = now
        turnedAt = now
        duration = min(max(gap, 4), 12)
    }

    mutating func advance(to now: TimeInterval) {
        guard isMoving, let length = along.last else { return }
        let progress = min((now - started) / duration, 1)
        let target = length * progress
        let i = min(max((along.firstIndex { $0 >= target } ?? along.count - 1), 1), way.count - 1)
        let a = way[i - 1], b = way[i], step = along[i] - along[i - 1]
        let t = step > 0 ? (target - along[i - 1]) / step : 1
        position = RoadPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)

        // Ease into turns. A few metres is GPS noise, not a turn.
        if length > 8, step > 0 {
            let turn = (compass(b.x - a.x, b.y - a.y) - heading + 540).truncatingRemainder(dividingBy: 360) - 180
            heading = (heading + turn * (1 - exp(-(now - turnedAt) * 5)) + 360).truncatingRemainder(dividingBy: 360)
        }
        turnedAt = now
        if progress >= 1 { way = [position] }
    }
}

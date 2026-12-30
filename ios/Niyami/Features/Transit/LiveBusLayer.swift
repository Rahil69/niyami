//
//  LiveBusLayer.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import MapLibre
import UIKit

/// The live buses on a map: keeps one marker per bus and moves it every frame
/// while there's somewhere to go. Idle, it does no work at all.
@MainActor
final class LiveBusLayer: NSObject {
    private weak var map: MLNMapView?
    private var road = Road(segments: [])
    private var buses: [String: (marker: BusAnnotation, glide: RoadGlide)] = [:]
    private var link: CADisplayLink?

    /// The bus the camera stays on, and where the camera is on its way there.
    private(set) var followed: String?
    private var camera: RoadPoint?
    private var lastTick: TimeInterval = 0
    /// Two fingers are zooming; the camera waits for them.
    var isZooming = false

    init(map: MLNMapView) { self.map = map }

    /// A different route: start over on its road.
    func setRoad(_ segments: [[LngLat]]) {
        road = Road(segments: segments)
        camera = nil
        show([])
    }

    func show(_ pins: [VehiclePin]) {
        guard let map else { return }
        let now = CACurrentMediaTime()
        let ids = Set(pins.map(\.id))
        for (id, bus) in buses where !ids.contains(id) {
            map.removeAnnotation(bus.marker)
            buses[id] = nil
        }
        for pin in pins {
            let point = road.point(pin.coordinate.lngLat)
            if var bus = buses[pin.id] {
                bus.glide.report(point, on: road, now: now)
                buses[pin.id] = bus
            } else {
                let marker = BusAnnotation()
                marker.id = pin.id
                marker.coordinate = pin.coordinate
                marker.color = pin.color
                marker.heading = road.heading(at: point) ?? 0
                buses[pin.id] = (marker, RoadGlide(at: point, heading: marker.heading, now: now))
                map.addAnnotation(marker)
            }
        }
        if followed != nil || buses.values.contains(where: { $0.glide.isMoving }) { start() }
    }

    func follow(_ id: String?) {
        guard id != followed else { return }
        followed = id
        camera = nil
        if id != nil { start() }
    }

    func zoomEnded() {
        isZooming = false
        camera = nil
        if followed != nil { start() }
    }

    /// Eases onto the bus, then stays with it. True until it has caught up.
    private func moveCamera(now: TimeInterval) -> Bool {
        guard let map, !isZooming, let followed, let bus = buses[followed] else { return false }
        let target = bus.glide.position
        let open = map.bounds.inset(by: map.contentInset)
        var at = camera ?? road.point(map.convert(CGPoint(x: open.midX, y: open.midY), toCoordinateFrom: map).lngLat)
        let ease = 1 - exp(-min(now - lastTick, 0.1) * 5)
        at.x += (target.x - at.x) * ease
        at.y += (target.y - at.y) * ease
        camera = at
        map.setCenter(road.lngLat(at).coordinate, animated: false)
        return at.distance(to: target) > 0.5
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    private func start() {
        guard link == nil else { return }
        lastTick = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        guard let map else { return stop() }
        let now = CACurrentMediaTime()
        var moving = false
        for id in Array(buses.keys) {
            guard var bus = buses[id], bus.glide.isMoving else { continue }
            bus.glide.advance(to: now)
            buses[id] = bus
            bus.marker.coordinate = road.lngLat(bus.glide.position).coordinate
            bus.marker.heading = bus.glide.heading
            (map.view(for: bus.marker) as? BusMarkerView)?.face(bus.glide.heading)
            moving = moving || bus.glide.isMoving
        }
        let catchingUp = moveCamera(now: now)
        lastTick = now
        if !moving, !catchingUp { stop() }
    }
}

final class BusAnnotation: NSObject, MLNAnnotation {
    // The map watches this to move the marker.
    @objc dynamic var coordinate = CLLocationCoordinate2D()
    var id = ""
    var color: UIColor = .systemBlue
    var heading = 0.0
}

/// One bus on the map: the picture for the way it's facing.
final class BusMarkerView: MLNAnnotationView {
    static let reuseID = "bus"
    private let picture = UIImageView()
    private var model: BusModel?

    override init(reuseIdentifier: String?) {
        super.init(reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: BusModel.side, height: BusModel.side)
        picture.frame = bounds
        addSubview(picture)
        layer.zPosition = 10          // over the stops
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ bus: BusAnnotation) {
        model = BusModel.of(bus.color)
        face(bus.heading)
    }

    func face(_ heading: Double) {
        guard let model else { return }
        let (image, turn) = model.picture(heading: heading)
        if picture.image !== image { picture.image = image }
        picture.transform = CGAffineTransform(rotationAngle: turn)
    }
}

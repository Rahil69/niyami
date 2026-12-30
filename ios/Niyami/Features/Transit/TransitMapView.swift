//
//  TransitMapView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//
//  A MapLibre GL vector map (OpenMapTiles / OpenStreetMap, no API key). The
//  style is OpenFreeMap's "positron" — a light, minimal basemap that matches the
//  app — tweaked to the app's canvas. Shows the user, live buses, and an
//  optional route path.
//

import SwiftUI
import MapLibre
import CoreLocation

/// One live bus on the map.
struct VehiclePin: Identifiable, Equatable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let color: UIColor

    static func == (a: VehiclePin, b: VehiclePin) -> Bool {
        a.id == b.id && a.coordinate.latitude == b.coordinate.latitude
            && a.coordinate.longitude == b.coordinate.longitude && a.color == b.color
    }
}

/// A stop on the map.
struct StopPin: Identifiable, Equatable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let color: UIColor

    static func == (a: StopPin, b: StopPin) -> Bool {
        a.id == b.id && a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
            && a.color == b.color
    }
}

/// The app's map tile style — OpenMapTiles vector, free and keyless.
let transitStyleURL = URL(string: "https://tiles.openfreemap.org/styles/positron")!

struct TransitMapView: UIViewRepresentable {
    var center: CLLocationCoordinate2D
    var zoom: Double
    var showsUser: Bool = true
    var vehicles: [VehiclePin] = []
    var stops: [StopPin] = []
    var pathSegments: [[CLLocationCoordinate2D]] = []
    var pathColor: UIColor = UIColor(red: 0.29, green: 0.34, blue: 0.84, alpha: 1)
    /// What covers the map's edges; the centre and the attribution keep clear of it.
    var insets: UIEdgeInsets = .zero
    /// Bump to go to `center` even if it hasn't changed since the map was dragged.
    var focus = 0
    /// The bus the camera stays on. Pressing a bus or dragging the map asks to change it.
    var following: String?
    var onFollow: (String?) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: transitStyleURL)
        map.delegate = context.coordinator
        if insets != .zero {
            map.automaticallyAdjustsContentInset = false
            map.contentInset = insets
        }
        map.setCenter(center, zoomLevel: zoom, animated: false)
        map.showsUserLocation = showsUser
        map.allowsRotating = false
        map.allowsTilting = false              // always flat, never 3D
        map.compassView.isHidden = true
        map.logoView.isHidden = false          // OSM attribution stays visible
        map.backgroundColor = UIColor(white: 0.93, alpha: 1)
        context.coordinator.attach(map)
        context.coordinator.pathColor = pathColor
        context.coordinator.lastCenter = center
        context.coordinator.lastZoom = zoom
        context.coordinator.lastFocus = focus
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        if insets != .zero, map.contentInset != insets { map.contentInset = insets }
        map.showsUserLocation = showsUser
        context.coordinator.pathColor = pathColor
        context.coordinator.onFollow = onFollow
        context.coordinator.apply(vehicles: vehicles, stops: stops, path: pathSegments)
        context.coordinator.buses?.follow(following)
        context.coordinator.recenterIfNeeded(to: center, zoom: zoom, focus: focus)
    }

    static func dismantleUIView(_ map: MLNMapView, coordinator: Coordinator) {
        coordinator.buses?.stop()
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency MLNMapViewDelegate {
        private(set) weak var map: MLNMapView?
        private(set) var buses: LiveBusLayer?
        var pathColor: UIColor = .systemBlue
        var lastCenter: CLLocationCoordinate2D?
        var lastZoom: Double?
        var lastFocus = 0
        var onFollow: (String?) -> Void = { _ in }

        private var stopAnnotations: [StopAnnotation] = []
        private var pathAnnotations: [MLNPolyline] = []
        private var lastVehicles: [VehiclePin] = []
        private var lastStops: [StopPin] = []
        private var lastPath: [[LngLat]] = []

        func attach(_ map: MLNMapView) {
            self.map = map
            buses = LiveBusLayer(map: map)
        }

        /// Moves without touching the zoom, unless a different zoom is asked for.
        func recenterIfNeeded(to c: CLLocationCoordinate2D, zoom: Double, focus: Int) {
            guard let map else { return }
            guard let last = lastCenter else { lastCenter = c; return }
            let moved = abs(last.latitude - c.latitude) > 0.0008 || abs(last.longitude - c.longitude) > 0.0008
            guard moved || lastZoom != zoom || lastFocus != focus else { return }
            // The bus has the camera.
            if buses?.followed == nil { map.setCenter(c, zoomLevel: lastZoom == zoom ? map.zoomLevel : zoom, animated: true) }
            lastCenter = c
            lastZoom = zoom
            lastFocus = focus
        }

        func apply(vehicles: [VehiclePin], stops: [StopPin], path: [[CLLocationCoordinate2D]]) {
            guard let map else { return }
            if stops != lastStops {
                lastStops = stops
                if !stopAnnotations.isEmpty { map.removeAnnotations(stopAnnotations) }
                let anns = stops.map { s -> StopAnnotation in
                    let a = StopAnnotation(); a.coordinate = s.coordinate; a.color = s.color; return a
                }
                if !anns.isEmpty { map.addAnnotations(anns) }
                stopAnnotations = anns
            }
            let road = path.map { $0.map(\.lngLat) }
            if road != lastPath {
                lastPath = road
                buses?.setRoad(road)
                lastVehicles = []
                if !pathAnnotations.isEmpty { map.removeAnnotations(pathAnnotations) }
                let lines = path.map { seg -> MLNPolyline in
                    var coords = seg
                    return MLNPolyline(coordinates: &coords, count: UInt(coords.count))
                }
                if !lines.isEmpty { map.addAnnotations(lines) }
                pathAnnotations = lines
            }
            if vehicles != lastVehicles {
                lastVehicles = vehicles
                buses?.show(vehicles)
            }
        }

        // MARK: MLNMapViewDelegate

        func mapView(_ mapView: MLNMapView, didSelect annotation: MLNAnnotation) {
            mapView.deselectAnnotation(annotation, animated: false)
            if let bus = annotation as? BusAnnotation { onFollow(bus.id) }
        }

        private static let gestures: MLNCameraChangeReason =
            [.gesturePan, .gesturePinch, .gestureZoomIn, .gestureZoomOut, .gestureOneFingerZoom]

        /// One finger dragging takes the camera off the bus. Two are zooming, which
        /// also counts as a drag, so the bus only waits for those.
        func mapView(_ mapView: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            guard !reason.isDisjoint(with: Self.gestures) else { return }
            let fingers = mapView.gestureRecognizers?
                .filter { $0 is UIPanGestureRecognizer && ($0.state == .began || $0.state == .changed) }
                .map(\.numberOfTouches).max() ?? 0
            if reason.contains(.gesturePan), fingers == 1 {
                buses?.follow(nil)
                onFollow(nil)
            } else {
                buses?.isZooming = true
            }
        }

        func mapView(_ mapView: MLNMapView, regionDidChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            if buses?.isZooming == true, !reason.isDisjoint(with: Self.gestures) { buses?.zoomEnded() }
        }

        func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            if let s = annotation as? StopAnnotation {
                let id = "stop"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: id)
                    ?? MLNAnnotationView(reuseIdentifier: id)
                view.frame = CGRect(x: 0, y: 0, width: 12, height: 12)
                view.subviews.forEach { $0.removeFromSuperview() }
                let dot = UIView(frame: view.bounds)
                dot.backgroundColor = .white
                dot.layer.cornerRadius = 6
                dot.layer.borderWidth = 3
                dot.layer.borderColor = s.color.cgColor
                view.addSubview(dot)
                view.isEnabled = false      // only buses can be pressed
                return view
            }
            guard let bus = annotation as? BusAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: BusMarkerView.reuseID) as? BusMarkerView
                ?? BusMarkerView(reuseIdentifier: BusMarkerView.reuseID)
            view.show(bus)
            return view
        }

        func mapView(_ mapView: MLNMapView, lineWidthForPolylineAnnotation annotation: MLNPolyline) -> CGFloat { 4.5 }

        func mapView(_ mapView: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor { pathColor }

        func mapView(_ mapView: MLNMapView, alphaForShapeAnnotation annotation: MLNShape) -> CGFloat { 0.55 }   // buses stand out on it
    }
}

final class StopAnnotation: NSObject, MLNAnnotation {
    var coordinate = CLLocationCoordinate2D()
    var color: UIColor = .systemBlue
}

extension UIColor {
    /// RTL route colours arrive as "#rrggbb".
    convenience init(rtlHex: String) {
        let s = rtlHex.hasPrefix("#") ? String(rtlHex.dropFirst()) : rtlHex
        let v = UInt64(s, radix: 16) ?? 0x0B57D0
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

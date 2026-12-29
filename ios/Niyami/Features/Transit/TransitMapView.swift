//
//  TransitMapView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//
//  A MapLibre GL vector map (OpenMapTiles / OpenStreetMap, no API key). The
//  style is OpenFreeMap's "positron" — a light, minimal basemap that matches the
//  app — tweaked to the app's canvas. Shows the user, live vehicles (the nearest
//  highlighted), and an optional route path.
//

import SwiftUI
import MapLibre
import CoreLocation

/// A map annotation for one live vehicle.
struct VehiclePin: Identifiable, Equatable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let color: UIColor
    let isNearest: Bool
    let systemImage: String

    static func == (a: VehiclePin, b: VehiclePin) -> Bool {
        a.id == b.id && a.coordinate.latitude == b.coordinate.latitude
            && a.coordinate.longitude == b.coordinate.longitude && a.isNearest == b.isNearest
    }
}

/// A stop on the map.
struct StopPin: Identifiable, Equatable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let color: UIColor

    static func == (a: StopPin, b: StopPin) -> Bool {
        a.id == b.id && a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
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

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: transitStyleURL)
        map.delegate = context.coordinator
        map.setCenter(center, zoomLevel: zoom, animated: false)
        map.showsUserLocation = showsUser
        map.allowsRotating = false
        map.compassView.isHidden = true
        map.logoView.isHidden = false          // OSM attribution stays visible
        map.backgroundColor = UIColor(white: 0.93, alpha: 1)
        context.coordinator.map = map
        context.coordinator.pathColor = pathColor
        context.coordinator.lastCenter = center
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        map.showsUserLocation = showsUser
        context.coordinator.pathColor = pathColor
        context.coordinator.apply(vehicles: vehicles, stops: stops, path: pathSegments)
        context.coordinator.recenterIfNeeded(to: center, zoom: zoom)
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        weak var map: MLNMapView?
        var pathColor: UIColor = .systemBlue
        var lastCenter: CLLocationCoordinate2D?

        private var vehicleAnnotations: [VehicleAnnotation] = []
        private var stopAnnotations: [StopAnnotation] = []
        private var pathAnnotations: [MLNPolyline] = []
        private var lastVehicles: [VehiclePin] = []
        private var lastStops: [StopPin] = []
        private var lastPathCount = -1

        func recenterIfNeeded(to c: CLLocationCoordinate2D, zoom: Double) {
            guard let map else { return }
            guard let last = lastCenter else { lastCenter = c; return }
            let moved = abs(last.latitude - c.latitude) > 0.0008 || abs(last.longitude - c.longitude) > 0.0008
            if moved {
                lastCenter = c
                map.setCenter(c, zoomLevel: zoom, animated: true)
            }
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
            if vehicles != lastVehicles {
                lastVehicles = vehicles
                if !vehicleAnnotations.isEmpty { map.removeAnnotations(vehicleAnnotations) }
                let anns = vehicles.map { v -> VehicleAnnotation in
                    let a = VehicleAnnotation()
                    a.coordinate = v.coordinate
                    a.color = v.color
                    a.isNearest = v.isNearest
                    a.systemImage = v.systemImage
                    return a
                }
                if !anns.isEmpty { map.addAnnotations(anns) }
                vehicleAnnotations = anns
            }
            if path.count != lastPathCount {
                lastPathCount = path.count
                if !pathAnnotations.isEmpty { map.removeAnnotations(pathAnnotations) }
                let lines = path.map { seg -> MLNPolyline in
                    var coords = seg
                    return MLNPolyline(coordinates: &coords, count: UInt(coords.count))
                }
                if !lines.isEmpty { map.addAnnotations(lines) }
                pathAnnotations = lines
            }
        }

        // MARK: MLNMapViewDelegate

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
                return view
            }
            guard let v = annotation as? VehicleAnnotation else { return nil }
            let id = "vehicle"
            let size: CGFloat = v.isNearest ? 36 : 24
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: id)
                ?? MLNAnnotationView(reuseIdentifier: id)
            view.frame = CGRect(x: 0, y: 0, width: size, height: size)
            view.subviews.forEach { $0.removeFromSuperview() }

            let dot = UIView(frame: view.bounds)
            dot.backgroundColor = v.color
            dot.layer.cornerRadius = size / 2
            dot.layer.borderWidth = v.isNearest ? 3 : 2
            dot.layer.borderColor = UIColor.white.cgColor
            dot.layer.shadowColor = UIColor.black.cgColor
            dot.layer.shadowOpacity = v.isNearest ? 0.25 : 0
            dot.layer.shadowRadius = 4
            dot.layer.shadowOffset = CGSize(width: 0, height: 2)

            let icon = UIImageView(image: UIImage(systemName: v.systemImage))
            icon.tintColor = .white
            icon.contentMode = .scaleAspectFit
            icon.frame = view.bounds.insetBy(dx: size * 0.26, dy: size * 0.26)
            dot.addSubview(icon)
            view.addSubview(dot)
            return view
        }

        func mapView(_ mapView: MLNMapView, lineWidthForPolylineAnnotation annotation: MLNPolyline) -> CGFloat { 4.5 }

        func mapView(_ mapView: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor { pathColor }

        func mapView(_ mapView: MLNMapView, alphaForShapeAnnotation annotation: MLNShape) -> CGFloat { 1 }
    }
}

final class VehicleAnnotation: NSObject, MLNAnnotation {
    var coordinate = CLLocationCoordinate2D()
    var color: UIColor = .systemBlue
    var isNearest = false
    var systemImage = "bus.fill"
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

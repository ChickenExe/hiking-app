import MapKit
import SwiftUI

/// What the map is looking at.
enum TrailCamera: Equatable {
    /// The whole route.
    case overview
    /// Keeps the walker in view.
    case follow
    /// Wherever the user moved it.
    case free
}

/// The app's map: a trail, its discoveries, the walked track and the walker, over
/// Apple's satellite imagery or USGS topographic maps, with downloaded maps standing in
/// when there's no signal. It's MapKit's `MKMapView` because SwiftUI's `Map` can't draw
/// map tiles of our own.
struct TrailMap: UIViewRepresentable {
    let route: [Coordinate]
    var track: [Coordinate] = []
    var waypoints: [Waypoint] = []
    var reachedWaypointIDs: Set<String> = []
    var nextWaypointID: String?
    var walker: CLLocation?
    var heading: Double?
    var layer: MapLayer = .satellite
    /// Draws downloaded satellite tiles over Apple's, for when those can't load.
    var usesStoredImagery = false
    var isInteractive = true
    var markerSize: CGFloat = 50
    /// Part of the map hidden behind other views.
    var insets = UIEdgeInsets(top: 30, left: 30, bottom: 30, right: 30)
    @Binding var camera: TrailCamera

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> LayoutReportingMapView {
        let map = LayoutReportingMapView()
        map.delegate = context.coordinator
        map.showsCompass = false
        map.isPitchEnabled = false
        map.pointOfInterestFilter = .excludingAll
        map.isScrollEnabled = isInteractive
        map.isZoomEnabled = isInteractive
        map.isRotateEnabled = isInteractive
        for recognizer in [UIPanGestureRecognizer(), UIPinchGestureRecognizer(), UIRotationGestureRecognizer()] {
            recognizer.addTarget(context.coordinator, action: #selector(Coordinator.userMoved(_:)))
            recognizer.delegate = context.coordinator
            map.addGestureRecognizer(recognizer)
        }
        // The camera can only be placed once the map has a size.
        map.onSizeChange = { [coordinator = context.coordinator, weak map] in
            guard let map else { return }
            coordinator.placeCamera(on: map, animated: false)
        }
        return map
    }

    func updateUIView(_ map: LayoutReportingMapView, context: Context) {
        context.coordinator.update(map, with: self)
    }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        private var current: TrailMap?
        private var tiles: StoredTileOverlay?
        private var routeLine: MKPolyline?
        private var trackLine: MKPolyline?
        private var walkerPin: WalkerAnnotation?
        /// `camera` is a binding, so the previous value has to be remembered separately.
        private var shownCamera: TrailCamera?

        func update(_ map: LayoutReportingMapView, with new: TrailMap) {
            let old = current
            current = new

            updateLayer(map, new)
            let restyles = old?.layer != new.layer
            if restyles || old?.route != new.route {
                if let routeLine { map.removeOverlay(routeLine) }
                routeLine = new.route.count > 1 ? MKPolyline(new.route) : nil
                if let routeLine, let trackLine {
                    map.insertOverlay(routeLine, below: trackLine)
                } else if let routeLine {
                    map.addOverlay(routeLine, level: .aboveLabels)
                }
            }
            if old?.track != new.track {
                if let trackLine { map.removeOverlay(trackLine) }
                trackLine = new.track.count > 1 ? TrackPolyline(new.track) : nil
                if let trackLine { map.addOverlay(trackLine, level: .aboveLabels) }
            }
            if old?.route != new.route || old?.waypoints != new.waypoints || old?.reachedWaypointIDs != new.reachedWaypointIDs
                || old?.nextWaypointID != new.nextWaypointID {
                updateMarkers(map, new)
            }
            updateWalker(map, new)

            let camera = new.camera
            defer { shownCamera = camera }
            if shownCamera != camera || old?.route != new.route {
                placeCamera(on: map, animated: old != nil)
            } else if camera == .follow, old?.walker !== new.walker {
                placeCamera(on: map, animated: true)
            } else if camera == .overview, old?.track != new.track, new.route.isEmpty {
                placeCamera(on: map, animated: false)
            }
        }

        // MARK: Camera

        func placeCamera(on map: LayoutReportingMapView, animated: Bool) {
            guard let current, map.bounds.width > 0 else { return }
            switch current.camera {
            case .free:
                break
            case .follow where current.walker != nil:
                guard let walker = current.walker else { return }
                // Centred a little south, so the walker sits above the panel.
                let here = Coordinate(lat: walker.coordinate.latitude, lon: walker.coordinate.longitude)
                let center = Geo.destination(from: here, bearing: 180, meters: 170)
                let camera = MKMapCamera(lookingAtCenter: center.clCoordinate, fromDistance: 1_100, pitch: 0, heading: 0)
                map.setCamera(camera, animated: animated)
            case .follow, .overview:
                let shown = current.route.isEmpty ? current.track : current.route
                let rect = MKMapRect(enclosing: shown.map(\.clCoordinate))
                guard !rect.isNull else { return }
                let room = max(0, 2_000 - max(rect.width, rect.height)) / 2
                map.setVisibleMapRect(rect.insetBy(dx: -room, dy: -room), edgePadding: current.insets, animated: animated)
            }
        }

        @objc func userMoved(_ recognizer: UIGestureRecognizer) {
            guard recognizer.state == .began, let current, current.isInteractive, current.camera != .free else { return }
            current.camera = .free
        }

        func gestureRecognizer(_ first: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith second: UIGestureRecognizer) -> Bool {
            true
        }

        // MARK: Map content

        private func updateLayer(_ map: MKMapView, _ new: TrailMap) {
            let wanted: (source: TileSource, storedOnly: Bool)? = switch new.layer {
            case .topo: (.topo, false)
            case .satellite: new.usesStoredImagery ? (.imagery, true) : nil
            }
            // Where the topographic map has no data, the standard map shows through.
            let type: MKMapType = new.layer == .topo ? .standard : .satellite
            if map.mapType != type { map.mapType = type }
            guard tiles?.source != wanted?.source || tiles?.storedOnly != wanted?.storedOnly else { return }
            if let tiles { map.removeOverlay(tiles) }
            tiles = wanted.map { StoredTileOverlay(source: $0.source, storedOnly: $0.storedOnly) }
            if let tiles { map.insertOverlay(tiles, at: 0, level: .aboveLabels) }
        }

        private func updateMarkers(_ map: MKMapView, _ new: TrailMap) {
            map.removeAnnotations(map.annotations.filter { $0 is MarkerAnnotation })
            if let start = new.route.first ?? new.track.first {
                map.addAnnotation(MarkerAnnotation(coordinate: start.clCoordinate, title: "Start", kind: .start))
            }
            map.addAnnotations(new.waypoints.map { waypoint in
                let isReached = new.reachedWaypointIDs.contains(waypoint.id)
                return MarkerAnnotation(
                    coordinate: waypoint.coordinate.clCoordinate,
                    title: waypoint.title,
                    kind: .waypoint(waypoint, isReached: isReached, isNext: waypoint.id == new.nextWaypointID)
                )
            })
        }

        private func updateWalker(_ map: MKMapView, _ new: TrailMap) {
            guard let walker = new.walker else {
                if let walkerPin { map.removeAnnotation(walkerPin) }
                walkerPin = nil
                return
            }
            if let walkerPin {
                UIView.animate(withDuration: 0.9) { walkerPin.coordinate = walker.coordinate }
                (map.view(for: walkerPin) as? WalkerAnnotationView)?.point(to: new.heading, mapHeading: map.camera.heading)
            } else {
                let pin = WalkerAnnotation()
                pin.coordinate = walker.coordinate
                pin.title = "Your location"
                walkerPin = pin
                map.addAnnotation(pin)
            }
        }

        // MARK: MKMapViewDelegate

        func mapView(_ map: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? StoredTileOverlay { return MKTileOverlayRenderer(tileOverlay: tiles) }
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.lineCap = .round
            renderer.lineJoin = .round
            if line is TrackPolyline {
                renderer.strokeColor = .white
                renderer.lineWidth = 3
            } else {
                renderer.strokeColor = UIColor(current?.layer == .topo ? Color(hex: 0x4E8A1F) : .mossLime)
                renderer.lineWidth = 6
            }
            return renderer
        }

        func mapView(_ map: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is WalkerAnnotation {
                let view = WalkerAnnotationView(annotation: annotation, reuseIdentifier: nil)
                view.point(to: current?.heading, mapHeading: map.camera.heading)
                return view
            }
            guard let marker = annotation as? MarkerAnnotation else { return nil }
            let view = map.dequeueReusableAnnotationView(withIdentifier: "marker") ?? MKAnnotationView(annotation: marker, reuseIdentifier: "marker")
            view.annotation = marker
            view.image = marker.image(size: current?.markerSize ?? 50, scale: map.traitCollection.displayScale)
            view.canShowCallout = current?.isInteractive ?? false
            view.displayPriority = .required
            view.accessibilityLabel = marker.accessibilityText
            return view
        }
    }
}

/// Reports size changes, which is when a camera showing a whole route must be redone.
final class LayoutReportingMapView: MKMapView {
    var onSizeChange: (() -> Void)?
    private var lastSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        onSizeChange?()
    }
}

private final class TrackPolyline: MKPolyline {}

private extension MKPolyline {
    convenience init(_ points: [Coordinate]) {
        self.init(coordinates: points.map(\.clCoordinate), count: points.count)
    }
}

// MARK: - Annotations

private final class MarkerAnnotation: NSObject, MKAnnotation {
    enum Kind {
        case start
        case waypoint(Waypoint, isReached: Bool, isNext: Bool)
    }

    let coordinate: CLLocationCoordinate2D
    let title: String?
    let kind: Kind

    init(coordinate: CLLocationCoordinate2D, title: String, kind: Kind) {
        self.coordinate = coordinate
        self.title = title
        self.kind = kind
    }

    var accessibilityText: String {
        if case .waypoint(let waypoint, true, _) = kind { return "\(waypoint.title), found" }
        return title ?? ""
    }

    @MainActor
    func image(size: CGFloat, scale: CGFloat) -> UIImage? {
        let renderer: ImageRenderer<AnyView> = switch kind {
        case .start:
            ImageRenderer(content: AnyView(StartMarker().padding(4)))
        case .waypoint(let waypoint, let isReached, let isNext):
            ImageRenderer(content: AnyView(
                WaypointMarker(waypoint: waypoint, isReached: isReached, isNext: isNext, size: size).padding(10)
            ))
        }
        renderer.scale = scale
        return renderer.uiImage
    }
}

private final class WalkerAnnotation: MKPointAnnotation {}

/// The walker: a lime dot with an arrow for the direction of travel, gently pulsing.
private final class WalkerAnnotationView: MKAnnotationView {
    private let pulse = UIView()
    private let dot = UIView()
    private let arrow = UIImageView()
    private var hasHeading: Bool?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 60, height: 60)
        zPriority = .max
        displayPriority = .required
        isAccessibilityElement = true
        accessibilityLabel = "Your location"

        pulse.frame = bounds
        pulse.backgroundColor = UIColor(Color.mossLime).withAlphaComponent(0.35)
        pulse.layer.cornerRadius = 30
        dot.frame = CGRect(x: 11, y: 11, width: 38, height: 38)
        dot.backgroundColor = UIColor(Color.mossLime)
        dot.layer.cornerRadius = 19
        dot.layer.borderWidth = 2
        dot.layer.borderColor = UIColor.white.cgColor
        dot.layer.shadowOpacity = 0.4
        dot.layer.shadowRadius = 5
        dot.layer.shadowOffset = CGSize(width: 0, height: 2)
        arrow.frame = CGRect(x: 20, y: 20, width: 20, height: 20)
        arrow.contentMode = .center
        arrow.tintColor = UIColor(Color.mossInk)
        [pulse, dot, arrow].forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        pulse.layer.removeAllAnimations()
        pulse.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        pulse.alpha = 1
        UIView.animate(withDuration: 1.8, delay: 0, options: [.repeat, .curveEaseOut]) {
            self.pulse.transform = .identity
            self.pulse.alpha = 0
        }
    }

    func point(to heading: Double?, mapHeading: Double) {
        if hasHeading != (heading != nil) {
            hasHeading = heading != nil
            let configuration = UIImage.SymbolConfiguration(pointSize: heading == nil ? 9 : 15, weight: .bold)
            arrow.image = UIImage(systemName: heading == nil ? "circle.fill" : "location.north.fill", withConfiguration: configuration)
        }
        arrow.transform = CGAffineTransform(rotationAngle: ((heading ?? mapHeading) - mapHeading) * .pi / 180)
    }
}

// MARK: - Markers

struct StartMarker: View {
    var body: some View {
        Circle()
            .fill(Color.mossLime)
            .frame(width: 18, height: 18)
            .overlay(Circle().stroke(Color.mossInk, lineWidth: 3))
    }
}

struct WaypointMarker: View {
    let waypoint: Waypoint
    let isReached: Bool
    var isNext = false
    var size: CGFloat = 50

    var body: some View {
        WaypointArtwork(waypoint: waypoint)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(isReached ? Color.mossLime : .white, lineWidth: 2.5))
            .padding(4)
            .background(Circle().fill(.white.opacity(0.28)))
            .overlay(alignment: .bottomTrailing) {
                if isReached {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.mossInk, Color.mossLime)
                        .font(.system(size: size * 0.4))
                        .offset(x: 2, y: 2)
                }
            }
            .scaleEffect(isNext ? 1.12 : 1)
    }
}

extension MKMapRect {
    /// The smallest rect containing every coordinate; `.null` when there are none.
    init(enclosing coordinates: [CLLocationCoordinate2D]) {
        self = coordinates.reduce(.null) { rect, coordinate in
            rect.union(MKMapRect(origin: MKMapPoint(coordinate), size: MKMapSize(width: 0, height: 0)))
        }
    }
}

extension Coordinate {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

import UIKit
import Flutter
import ARKit
import RealityKit

@main
@objc class AppDelegate: FlutterAppDelegate {
    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GeneratedPluginRegistrant.register(with: self)
        if let registrar = self.registrar(forPlugin: "SmartMeasureArPlugin") {
            let factory = ArMeasurePlatformViewFactory(messenger: registrar.messenger())
            registrar.register(factory, withId: "com.smartmeasure.pro/ar_view")
        }
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
}

class ArMeasurePlatformViewFactory: NSObject, FlutterPlatformViewFactory {
    private var messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        return ArMeasurePlatformView(frame: frame, viewId: viewId, messenger: messenger)
    }
}

class ArMeasurePlatformView: NSObject, FlutterPlatformView, ARSessionDelegate, FlutterStreamHandler {
    private let arView: ARView
    private let methodChannel: FlutterMethodChannel
    private let eventChannel: FlutterEventChannel
    private var eventSink: FlutterEventSink?

    private var anchors: [SIMD3<Float>] = []
    private var currentCursor: SIMD3<Float>?
    private var measureMode: String = "area"

    private let rootAnchor = AnchorEntity(world: .zero)
    private var liveLineEntity: ModelEntity?
    private var confirmedEntities: [Entity] = []
    private let haptic = UIImpactFeedbackGenerator(style: .medium)

    init(frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger) {
        self.arView = ARView(frame: frame)
        self.methodChannel = FlutterMethodChannel(
            name: "com.smartmeasure.pro/ar_engine",
            binaryMessenger: messenger
        )
        self.eventChannel = FlutterEventChannel(
            name: "com.smartmeasure.pro/ar_live_stream",
            binaryMessenger: messenger
        )
        super.init()

        setupAR()
        eventChannel.setStreamHandler(self)
        methodChannel.setMethodCallHandler(handleMethodCall)
    }

    func view() -> UIView {
        return arView
    }

    private func setupAR() {
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            config.frameSemantics.insert(.sceneDepth)
        }
        arView.session.delegate = self
        arView.scene.addAnchor(rootAnchor)
        arView.session.run(config)
    }

    private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "addAnchorPoint":
            if let cursor = currentCursor {
                anchors.append(cursor)
                haptic.impactOccurred()
                rebuildConfirmedGeometry()
            }
            result(nil)
        case "undoLastPoint":
            if !anchors.isEmpty {
                anchors.removeLast()
                rebuildConfirmedGeometry()
            }
            result(nil)
        case "clearAllPoints":
            anchors.removeAll()
            rebuildConfirmedGeometry()
            result(nil)
        case "setMeasureMode":
            if let args = call.arguments as? [String: Any],
               let mode = args["mode"] as? String {
                measureMode = mode
            }
            result(nil)
        case "injectLaserDistance":
            if let args = call.arguments as? [String: Any],
               let meters = args["meters"] as? Double {
                let base = anchors.last ?? SIMD3<Float>(0, 0, 0)
                let next = SIMD3<Float>(base.x + Float(meters), base.y, base.z)
                anchors.append(next)
                rebuildConfirmedGeometry()
            }
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
        guard let query = arView.makeRaycastQuery(
            from: center,
            allowing: .estimatedPlane,
            alignment: .any
        ) else { return }

        let results = arView.session.raycast(query)
        guard let first = results.first else {
            emitFrame(surfaceDetected: false, confidence: 0.25)
            return
        }

        let col = first.worldTransform.columns.3
        let hitPos = SIMD3<Float>(col.x, col.y, col.z)
        currentCursor = hitPos

        if let last = anchors.last {
            updateLiveLine(from: last, to: hitPos)
        } else {
            liveLineEntity?.removeFromParent()
            liveLineEntity = nil
        }

        let trackingConfidence: Double
        switch frame.camera.trackingState {
        case .normal: trackingConfidence = 0.95
        case .limited: trackingConfidence = 0.45
        case .notAvailable: trackingConfidence = 0.1
        }

        emitFrame(surfaceDetected: true, confidence: trackingConfidence)
    }

    private func updateLiveLine(from start: SIMD3<Float>, to end: SIMD3<Float>) {
        let dist = simd_distance(start, end)
        guard dist > 0.005 else { return }

        liveLineEntity?.removeFromParent()
        let mesh = MeshResource.generateBox(width: 0.006, height: 0.006, depth: dist)
        let mat = SimpleMaterial(color: .systemYellow, isMetallic: false)
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.position = (start + end) / 2.0
        entity.look(at: end, from: entity.position, relativeTo: nil)
        rootAnchor.addChild(entity)
        liveLineEntity = entity
    }

    private func rebuildConfirmedGeometry() {
        for e in confirmedEntities { e.removeFromParent() }
        confirmedEntities.removeAll()

        for p in anchors {
            let dot = ModelEntity(
                mesh: MeshResource.generateSphere(radius: 0.012),
                materials: [SimpleMaterial(color: .systemBlue, isMetallic: false)]
            )
            dot.position = p
            rootAnchor.addChild(dot)
            confirmedEntities.append(dot)
        }

        if anchors.count >= 2 {
            for i in 0..<(anchors.count - 1) {
                let a = anchors[i]
                let b = anchors[i + 1]
                let dist = simd_distance(a, b)
                let line = ModelEntity(
                    mesh: MeshResource.generateBox(width: 0.007, height: 0.007, depth: dist),
                    materials: [SimpleMaterial(color: .systemCyan, isMetallic: false)]
                )
                line.position = (a + b) / 2.0
                line.look(at: b, from: line.position, relativeTo: nil)
                rootAnchor.addChild(line)
                confirmedEntities.append(line)
            }
        }
    }

    private func projectNormalized(_ p: SIMD3<Float>) -> [String: Double] {
        let w = max(Double(arView.bounds.width), 1.0)
        let h = max(Double(arView.bounds.height), 1.0)
        if let pt = arView.project(p) {
            return ["u": Double(pt.x) / w, "v": Double(pt.y) / h]
        }
        return ["u": -1.0, "v": -1.0]
    }

    private func computeAreaSqm(_ pts: [SIMD3<Float>]) -> Double {
        guard pts.count >= 3 else { return 0.0 }
        var sum: Float = 0.0
        for i in 0..<pts.count {
            let p1 = pts[i]
            let p2 = pts[(i + 1) % pts.count]
            sum += (p1.x * p2.z) - (p2.x * p1.z)
        }
        return Double(abs(sum)) * 0.5
    }

    private func emitFrame(surfaceDetected: Bool, confidence: Double) {
        guard let sink = eventSink else { return }
        var liveSeg = 0.0
        var previewPts = anchors
        if let c = currentCursor {
            if let last = anchors.last {
                liveSeg = Double(simd_distance(last, c))
            }
            previewPts.append(c)
        }
        let liveArea = measureMode == "area" ? computeAreaSqm(previewPts) : 0.0
        let projAnchors = anchors.map { projectNormalized($0) }

        var payload: [String: Any] = [
            "surfaceDetected": surfaceDetected,
            "confidence": confidence,
            "isSnapped": false,
            "snapReason": "",
            "liveSegmentMeters": liveSeg,
            "liveAreaSqm": liveArea,
            "anchors": anchors.map { ["x": Double($0.x), "y": Double($0.y), "z": Double($0.z)] },
            "projectedAnchors": projAnchors,
        ]
        if let c = currentCursor {
            payload["projectedCursor"] = projectNormalized(c)
        }
        DispatchQueue.main.async {
            sink(payload)
        }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }
}

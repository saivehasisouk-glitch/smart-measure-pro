package com.smartmeasure.pro

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.FrameLayout
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import kotlin.math.abs
import kotlin.math.sqrt

data class Vec3(val x: Float, val y: Float, val z: Float)

class ArMeasurePlatformViewFactory(
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return ArMeasurePlatformView(context, messenger)
    }
}

class ArMeasurePlatformView(
    private val context: Context,
    messenger: BinaryMessenger
) : PlatformView, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val container = FrameLayout(context)
    private val methodChannel = MethodChannel(messenger, "com.smartmeasure.pro/ar_engine")
    private val eventChannel = EventChannel(messenger, "com.smartmeasure.pro/ar_live_stream")
    private val mainHandler = Handler(Looper.getMainLooper())

    private var eventSink: EventChannel.EventSink? = null
    private var arSession: Session? = null
    private val anchors = mutableListOf<Vec3>()
    private var currentCursor: Vec3? = null
    private var measureMode = "area"

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        initArCoreSession()
    }

    private fun initArCoreSession() {
        try {
            val session = Session(context)
            val config = Config(session)
            config.planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
            if (session.isDepthModeSupported(Config.DepthMode.AUTOMATIC)) {
                config.depthMode = Config.DepthMode.AUTOMATIC
            }
            session.configure(config)
            arSession = session
        } catch (_: Exception) {
            // Device does not support ARCore; Flutter side falls back to simulator mode.
        }
    }

    /** Called per-frame from your GLSurfaceView / SceneView renderer at 60 FPS. */
    fun processArFrame(frame: Frame, viewWidth: Float, viewHeight: Float) {
        val camera = frame.camera
        if (camera.trackingState != TrackingState.TRACKING) {
            emitFrame(false, 0.25)
            return
        }

        val hits = frame.hitTest(viewWidth / 2f, viewHeight / 2f)
        val firstHit = hits.firstOrNull()
        if (firstHit == null) {
            emitFrame(false, 0.4)
            return
        }

        val pose = firstHit.hitPose
        currentCursor = Vec3(pose.tx(), pose.ty(), pose.tz())
        emitFrame(true, 0.92)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "addAnchorPoint" -> {
                currentCursor?.let { anchors.add(it) }
                result.success(null)
            }
            "undoLastPoint" -> {
                if (anchors.isNotEmpty()) anchors.removeAt(anchors.lastIndex)
                result.success(null)
            }
            "clearAllPoints" -> {
                anchors.clear()
                result.success(null)
            }
            "setMeasureMode" -> {
                measureMode = call.argument<String>("mode") ?: "area"
                result.success(null)
            }
            "injectLaserDistance" -> {
                val meters = call.argument<Double>("meters") ?: 0.0
                val base = anchors.lastOrNull() ?: Vec3(0f, 0f, 0f)
                anchors.add(Vec3(base.x + meters.toFloat(), base.y, base.z))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun distance(a: Vec3, b: Vec3): Double {
        val dx = (b.x - a.x).toDouble()
        val dy = (b.y - a.y).toDouble()
        val dz = (b.z - a.z).toDouble()
        return sqrt(dx * dx + dy * dy + dz * dz)
    }

    private fun polygonAreaSqm(pts: List<Vec3>): Double {
        if (pts.size < 3) return 0.0
        var sum = 0.0
        for (i in pts.indices) {
            val p1 = pts[i]
            val p2 = pts[(i + 1) % pts.size]
            sum += (p1.x * p2.z) - (p2.x * p1.z)
        }
        return abs(sum) * 0.5
    }

    private fun emitFrame(surfaceDetected: Boolean, confidence: Double) {
        val sink = eventSink ?: return
        var liveSeg = 0.0
        val preview = anchors.toMutableList()
        currentCursor?.let { cur ->
            anchors.lastOrNull()?.let { last -> liveSeg = distance(last, cur) }
            preview.add(cur)
        }
        val liveArea = if (measureMode == "area") polygonAreaSqm(preview) else 0.0

        val payload = mapOf(
            "surfaceDetected" to surfaceDetected,
            "confidence" to confidence,
            "isSnapped" to false,
            "snapReason" to "",
            "liveSegmentMeters" to liveSeg,
            "liveAreaSqm" to liveArea,
            "anchors" to anchors.map { mapOf("x" to it.x, "y" to it.y, "z" to it.z) }
        )
        mainHandler.post { sink.success(payload) }
    }

    override fun getView(): View = container

    override fun dispose() {
        arSession?.close()
        arSession = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}

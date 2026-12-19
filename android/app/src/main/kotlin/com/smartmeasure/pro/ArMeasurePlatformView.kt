package com.smartmeasure.pro

import android.content.Context
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Handler
import android.os.Looper
import android.view.Surface
import android.view.View
import android.view.WindowManager
import com.google.ar.core.Config
import com.google.ar.core.Coordinates2d
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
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
) : PlatformView, GLSurfaceView.Renderer, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val glSurfaceView = GLSurfaceView(context)
    private val methodChannel = MethodChannel(messenger, "com.smartmeasure.pro/ar_engine")
    private val eventChannel = EventChannel(messenger, "com.smartmeasure.pro/ar_live_stream")
    private val mainHandler = Handler(Looper.getMainLooper())

    private var eventSink: EventChannel.EventSink? = null
    private var arSession: Session? = null
    private var sessionResumed = false

    private val anchors = mutableListOf<Vec3>()
    private var currentCursor: Vec3? = null
    private var measureMode = "area"

    private var viewportWidth = 1
    private var viewportHeight = 1
    private var cameraTextureId = -1
    private var bgProgram = 0
    private var posAttrib = 0
    private var texAttrib = 0

    private val quadCoords: FloatBuffer = ByteBuffer.allocateDirect(8 * 4)
        .order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
            put(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f))
            position(0)
        }
    private val quadTexCoords: FloatBuffer = ByteBuffer.allocateDirect(8 * 4)
        .order(ByteOrder.nativeOrder()).asFloatBuffer()

    private val viewMatrix = FloatArray(16)
    private val projMatrix = FloatArray(16)
    private val vpMatrix = FloatArray(16)

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)

        glSurfaceView.preserveEGLContextOnPause = true
        glSurfaceView.setEGLContextClientVersion(2)
        glSurfaceView.setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        glSurfaceView.setRenderer(this)
        glSurfaceView.renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
    }

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0.05f, 0.05f, 0.05f, 1.0f)

        // Create external OES texture for ARCore live camera video feed
        val textures = IntArray(1)
        GLES20.glGenTextures(1, textures, 0)
        cameraTextureId = textures[0]
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, cameraTextureId)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)

        val vShader = compileShader(
            GLES20.GL_VERTEX_SHADER,
            """
            attribute vec4 a_Position;
            attribute vec2 a_TexCoord;
            varying vec2 v_TexCoord;
            void main() {
                gl_Position = a_Position;
                v_TexCoord = a_TexCoord;
            }
            """.trimIndent()
        )
        val fShader = compileShader(
            GLES20.GL_FRAGMENT_SHADER,
            """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 v_TexCoord;
            uniform samplerExternalOES u_Texture;
            void main() {
                gl_FragColor = texture2D(u_Texture, v_TexCoord);
            }
            """.trimIndent()
        )
        bgProgram = GLES20.glCreateProgram()
        GLES20.glAttachShader(bgProgram, vShader)
        GLES20.glAttachShader(bgProgram, fShader)
        GLES20.glLinkProgram(bgProgram)
        posAttrib = GLES20.glGetAttribLocation(bgProgram, "a_Position")
        texAttrib = GLES20.glGetAttribLocation(bgProgram, "a_TexCoord")

        initArCoreSession()
    }

    private fun compileShader(type: Int, src: String): Int {
        val shader = GLES20.glCreateShader(type)
        GLES20.glShaderSource(shader, src)
        GLES20.glCompileShader(shader)
        return shader
    }

    private fun initArCoreSession() {
        try {
            val session = Session(context)
            val cfg = Config(session)
            cfg.planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
            cfg.focusMode = Config.FocusMode.AUTO
            if (session.isDepthModeSupported(Config.DepthMode.AUTOMATIC)) {
                cfg.depthMode = Config.DepthMode.AUTOMATIC
            }
            session.configure(cfg)
            session.setCameraTextureName(cameraTextureId)
            session.resume()
            arSession = session
            sessionResumed = true
        } catch (_: Exception) {
            arSession = null
            sessionResumed = false
        }
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        viewportWidth = if (width > 0) width else 1
        viewportHeight = if (height > 0) height else 1
        GLES20.glViewport(0, 0, viewportWidth, viewportHeight)
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
        @Suppress("DEPRECATION")
        val rotation = wm?.defaultDisplay?.rotation ?: Surface.ROTATION_0
        arSession?.setDisplayGeometry(rotation, viewportWidth, viewportHeight)
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        val session = arSession ?: return
        if (!sessionResumed) return

        try {
            val frame = session.update()
            // 1. Render REAL LIVE CAMERA VIDEO background
            quadCoords.position(0)
            quadTexCoords.position(0)
            frame.transformCoordinates2d(
                Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,
                quadCoords,
                Coordinates2d.TEXTURE_NORMALIZED,
                quadTexCoords
            )
            GLES20.glDisable(GLES20.GL_DEPTH_TEST)
            GLES20.glDepthMask(false)
            GLES20.glUseProgram(bgProgram)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, cameraTextureId)
            GLES20.glVertexAttribPointer(posAttrib, 2, GLES20.GL_FLOAT, false, 0, quadCoords)
            GLES20.glVertexAttribPointer(texAttrib, 2, GLES20.GL_FLOAT, false, 0, quadTexCoords)
            GLES20.glEnableVertexAttribArray(posAttrib)
            GLES20.glEnableVertexAttribArray(texAttrib)
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GLES20.glDisableVertexAttribArray(posAttrib)
            GLES20.glDisableVertexAttribArray(texAttrib)
            GLES20.glDepthMask(true)
            GLES20.glEnable(GLES20.GL_DEPTH_TEST)

            // 2. Compute 60 FPS Center Raycast HitTest & Project 3D Anchors to 2D Video Overlay
            val camera = frame.camera
            if (camera.trackingState != TrackingState.TRACKING) {
                emitFrame(false, 0.25, emptyList(), null)
                return
            }

            camera.getViewMatrix(viewMatrix, 0)
            camera.getProjectionMatrix(projMatrix, 0, 0.05f, 100.0f)
            Matrix.multiplyMM(vpMatrix, 0, projMatrix, 0, viewMatrix, 0)

            val hits = frame.hitTest(viewportWidth / 2f, viewportHeight / 2f)
            val firstHit = hits.firstOrNull()
            if (firstHit != null) {
                val pose = firstHit.hitPose
                currentCursor = Vec3(pose.tx(), pose.ty(), pose.tz())
            }

            val projAnchors = synchronized(anchors) {
                anchors.map { projectToNormalizedScreen(it) }
            }
            val projCursor = currentCursor?.let { projectToNormalizedScreen(it) }
            emitFrame(firstHit != null, if (firstHit != null) 0.92 else 0.45, projAnchors, projCursor)
        } catch (_: Exception) {
        }
    }

    private fun projectToNormalizedScreen(p: Vec3): Map<String, Double> {
        val world = floatArrayOf(p.x, p.y, p.z, 1.0f)
        val clip = FloatArray(4)
        Matrix.multiplyMV(clip, 0, vpMatrix, 0, world, 0)
        val w = clip[3]
        if (w <= 0.001f) return mapOf("u" to -1.0, "v" to -1.0)
        val ndcX = clip[0] / w
        val ndcY = clip[1] / w
        val u = ((ndcX + 1.0f) * 0.5f).toDouble()
        val v = ((1.0f - ndcY) * 0.5f).toDouble()
        return mapOf("u" to u, "v" to v)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "addAnchorPoint" -> {
                currentCursor?.let { cur -> synchronized(anchors) { anchors.add(cur) } }
                result.success(null)
            }
            "undoLastPoint" -> {
                synchronized(anchors) {
                    if (anchors.isNotEmpty()) anchors.removeAt(anchors.lastIndex)
                }
                result.success(null)
            }
            "clearAllPoints" -> {
                synchronized(anchors) { anchors.clear() }
                result.success(null)
            }
            "setMeasureMode" -> {
                measureMode = call.argument<String>("mode") ?: "area"
                result.success(null)
            }
            "injectLaserDistance" -> {
                val meters = call.argument<Double>("meters") ?: 0.0
                synchronized(anchors) {
                    val base = anchors.lastOrNull() ?: Vec3(0f, 0f, 0f)
                    anchors.add(Vec3(base.x + meters.toFloat(), base.y, base.z))
                }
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

    private fun emitFrame(
        surfaceDetected: Boolean,
        confidence: Double,
        projAnchors: List<Map<String, Double>>,
        projCursor: Map<String, Double>?
    ) {
        val sink = eventSink ?: return
        val snapshot = synchronized(anchors) { anchors.toList() }
        var liveSeg = 0.0
        val preview = snapshot.toMutableList()
        currentCursor?.let { cur ->
            snapshot.lastOrNull()?.let { last -> liveSeg = distance(last, cur) }
            preview.add(cur)
        }
        val liveArea = if (measureMode == "area") polygonAreaSqm(preview) else 0.0

        val payload = hashMapOf<String, Any>(
            "surfaceDetected" to surfaceDetected,
            "confidence" to confidence,
            "isSnapped" to false,
            "snapReason" to "",
            "liveSegmentMeters" to liveSeg,
            "liveAreaSqm" to liveArea,
            "anchors" to snapshot.map { mapOf("x" to it.x, "y" to it.y, "z" to it.z) },
            "projectedAnchors" to projAnchors
        )
        if (projCursor != null) {
            payload["projectedCursor"] = projCursor
        }
        mainHandler.post { sink.success(payload) }
    }

    override fun getView(): View = glSurfaceView

    override fun dispose() {
        glSurfaceView.onPause()
        try {
            arSession?.pause()
            arSession?.close()
        } catch (_: Exception) {
        }
        arSession = null
        sessionResumed = false
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}

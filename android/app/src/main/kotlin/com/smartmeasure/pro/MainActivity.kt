package com.smartmeasure.pro

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine
            .platformViewsController
            .registry
            .registerViewFactory(
                "com.smartmeasure.pro/ar_view",
                ArMeasurePlatformViewFactory(flutterEngine.dartExecutor.binaryMessenger)
            )
    }
}

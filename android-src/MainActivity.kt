package com.xiaofangkuai.couple_space

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "aimely/amap", AmapMapViewFactory(flutterEngine.dartExecutor.binaryMessenger))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.xiaofangkuai.couple_space/keepalive").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val i = Intent(this, KeepAliveService::class.java)
                    if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                    result.success(true)
                }
                "stop" -> {
                    stopService(Intent(this, KeepAliveService::class.java))
                    result.success(true)
                }
                "isRunning" -> result.success(KeepAliveService.running)
                "showMessage" -> {
                    KeepAliveService.showMessage(this,
                        call.argument<String>("title") ?: "Aimely",
                        call.argument<String>("body") ?: "")
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}

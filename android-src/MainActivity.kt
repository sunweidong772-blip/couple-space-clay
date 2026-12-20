package com.xiaofangkuai.couple_space

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.alipay.sdk.app.AlipayApi
import com.alipay.sdk.app.PayTask
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        DeviceBridge.attach(this, flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.xiaofangkuai.couple_space/keepalive").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    // 保活启动失败绝不能闪退 (v1.5.64 教训)
                    try {
                        val i = Intent(this, KeepAliveService::class.java)
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.xiaofangkuai.couple_space/alipay").setMethodCallHandler { call, result ->
            if (call.method != "pay") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val orderInfo = call.argument<String>("orderInfo") ?: ""
            val appId = call.argument<String>("appId") ?: ""
            if (orderInfo.isEmpty()) {
                result.error("EMPTY_ORDER", "orderInfo empty", null)
                return@setMethodCallHandler
            }
            thread {
                try {
                    if (appId.isNotEmpty()) {
                        try { AlipayApi.registerApp(this@MainActivity, appId) } catch (_: Exception) {}
                    }
                    val payResult = PayTask(this@MainActivity).payV2(orderInfo, true)
                    runOnUiThread { result.success(payResult) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("ALIPAY_ERROR", e.message, null) }
                }
            }
        }
    }

    // 设备桥的截屏授权 / 通话记录权限结果先给 DeviceBridge, 其余交回 Flutter 插件
    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (DeviceBridge.onActivityResult(requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (DeviceBridge.onRequestPermissionsResult(requestCode, permissions, grantResults)) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}

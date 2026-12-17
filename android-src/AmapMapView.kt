package com.xiaofangkuai.couple_space

import android.content.Context
import android.graphics.Color
import android.view.View
import android.widget.FrameLayout
import com.amap.api.maps.AMap
import com.amap.api.maps.CameraUpdateFactory
import com.amap.api.maps.MapsInitializer
import com.amap.api.maps.TextureMapView
import com.amap.api.maps.model.BitmapDescriptorFactory
import com.amap.api.maps.model.LatLng
import com.amap.api.maps.model.LatLngBounds
import com.amap.api.maps.model.MarkerOptions
import com.amap.api.maps.model.PolylineOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * 高德 3D 地图 PlatformView (viewType: aimely/amap)。
 * Dart 侧已取得用户对高德隐私政策的同意后才创建本视图;
 * 这里在构造地图前调用隐私合规接口, 否则地图白屏。
 * Key 走 AndroidManifest meta-data com.amap.api.v2.apikey。
 *
 * 必须用 TextureMapView (TextureView), 不能用 MapView (GLSurfaceView):
 * Flutter PlatformView 走 TLHC 合成, SurfaceView 内容不进 View 合成管线,
 * 在真机上打开实时定位直接闪退 (v1.5.17/v1.5.18 实测)。
 * 初始化再包一层 try/catch: SDK 出任何问题都退回空视图并通知 Dart
 * 显示示意地图, 绝不让整个 App 崩掉。
 */
class AmapMapViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val params = args as? Map<String, Any?> ?: emptyMap()
        return AmapMapView(context, messenger, viewId, params)
    }
}

class AmapMapView(
    context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    params: Map<String, Any?>,
) : PlatformView {
    private val root = FrameLayout(context)
    private var mapView: TextureMapView? = null
    private val channel = MethodChannel(messenger, "aimely/amap_$viewId")
    private var disposed = false
    private var lastParams: Map<String, Any?> = params

    init {
        try {
            MapsInitializer.updatePrivacyShow(context, true, true)
            MapsInitializer.updatePrivacyAgree(context, true)
            val mv = TextureMapView(context)
            mv.onCreate(null)
            mv.onResume()
            mv.map.uiSettings.apply {
                isZoomControlsEnabled = false
                isScaleControlsEnabled = true
                isCompassEnabled = false
                isMyLocationButtonEnabled = false
            }
            // 地图引擎就绪前 addMarker 会被 SDK 静默丢弃, 就绪后再补画一次
            mv.map.setOnMapLoadedListener { if (!disposed) render(lastParams) }
            mapView = mv
            root.addView(
                mv,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                ),
            )
            render(params)
        } catch (e: Throwable) {
            mapView = null
            // 通知 Dart 切示意地图; 通道此时可能还没被 Dart 监听, 延迟发
            root.post {
                try {
                    channel.invokeMethod("error", e.message ?: e.javaClass.simpleName)
                } catch (_: Throwable) {
                }
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    @Suppress("UNCHECKED_CAST")
                    val p = call.arguments as? Map<String, Any?> ?: emptyMap()
                    lastParams = p
                    if (!disposed) render(p)
                    result.success(mapView != null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun getView(): View = root

    override fun dispose() {
        if (disposed) return
        disposed = true
        channel.setMethodCallHandler(null)
        try {
            mapView?.onPause()
            mapView?.onDestroy()
        } catch (_: Throwable) {
        }
        mapView = null
    }

    private fun render(params: Map<String, Any?>) {
        val mv = mapView ?: return
        try {
            renderInner(mv.map, params)
        } catch (_: Throwable) {
            // 画标记/移相机失败不崩 App, 下次 update 再试
        }
    }

    private fun renderInner(map: AMap, params: Map<String, Any?>) {
        map.clear()
        val points = mutableListOf<LatLng>()

        @Suppress("UNCHECKED_CAST")
        val polyline = params["polyline"] as? List<Map<String, Any?>> ?: emptyList()
        val linePoints = polyline.mapNotNull { p ->
            val lat = (p["lat"] as? Number)?.toDouble() ?: return@mapNotNull null
            val lng = (p["lng"] as? Number)?.toDouble() ?: return@mapNotNull null
            LatLng(lat, lng)
        }
        if (linePoints.size >= 2) {
            map.addPolyline(
                PolylineOptions()
                    .addAll(linePoints)
                    .width(14f)
                    .color(Color.parseColor("#FF8FAB"))
                    .geodesic(true)
            )
            points.addAll(linePoints)
        }

        @Suppress("UNCHECKED_CAST")
        val markers = params["markers"] as? List<Map<String, Any?>> ?: emptyList()
        for (m in markers) {
            val lat = (m["lat"] as? Number)?.toDouble() ?: continue
            val lng = (m["lng"] as? Number)?.toDouble() ?: continue
            val pos = LatLng(lat, lng)
            points.add(pos)
            map.addMarker(
                MarkerOptions()
                    .position(pos)
                    .title(m["title"] as? String ?: "")
                    .icon(
                        BitmapDescriptorFactory.defaultMarker(
                            (m["hue"] as? Number)?.toFloat() ?: 330f
                        )
                    )
            )
        }

        when {
            points.isEmpty() -> map.moveCamera(
                CameraUpdateFactory.newLatLngZoom(LatLng(39.909187, 116.397451), 10f)
            )
            points.size == 1 -> map.moveCamera(
                CameraUpdateFactory.newLatLngZoom(points[0], 15f)
            )
            else -> {
                val builder = LatLngBounds.builder()
                points.forEach { builder.include(it) }
                // 地图尺寸未就绪时 newLatLngBounds 可能抛异常, 退回中心点缩放
                try {
                    map.moveCamera(CameraUpdateFactory.newLatLngBounds(builder.build(), 120))
                } catch (_: Exception) {
                    map.moveCamera(CameraUpdateFactory.newLatLngZoom(points[0], 12f))
                }
            }
        }
    }
}

package com.sjtu.runner.ui.components

import android.annotation.SuppressLint
import android.view.ViewGroup
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.viewinterop.AndroidView
import com.sjtu.runner.data.TrackSample

private class PreviewWebViewState(
    var pageLoaded: Boolean = false,
    var pendingJson: String = "[]",
    var lastSentJson: String? = null,
    var lastSamples: List<TrackSample>? = null
)

private fun encodeSamplesJson(samples: List<TrackSample>): String {
    val sb = StringBuilder(samples.size * 32 + 2)
    sb.append('[')
    var first = true
    for (sample in samples) {
        if (!sample.longitude.isFinite() || !sample.latitude.isFinite()) continue
        if (!first) sb.append(',')
        first = false
        sb.append("{\"lon\":").append(sample.longitude)
            .append(",\"lat\":").append(sample.latitude).append('}')
    }
    sb.append(']')
    return sb.toString()
}

/** 使用内嵌 Leaflet + OpenStreetMap 预览路线（GCJ02 采样在页面内转 WGS84），离线时自动回退轮廓绘制。 */
@SuppressLint("SetJavaScriptEnabled", "ClickableViewAccessibility")
@Composable
fun RoutePreviewCanvas(
    samples: List<TrackSample>,
    modifier: Modifier = Modifier,
    @Suppress("UNUSED_PARAMETER") jumpCount: Int = 0
) {
    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        if (samples.size < 2) {
            Text(
                "暂无可预览路线",
                style = MaterialTheme.typography.bodySmall,
                fontWeight = FontWeight.Medium,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        } else {
            val samplesJson = remember(samples) { encodeSamplesJson(samples) }
            val state = remember { PreviewWebViewState(pendingJson = samplesJson) }

            AndroidView(
                factory = { context ->
                    WebView(context).apply {
                        layoutParams = ViewGroup.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT,
                            ViewGroup.LayoutParams.MATCH_PARENT
                        )
                        setBackgroundColor(android.graphics.Color.TRANSPARENT)
                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        settings.loadWithOverviewMode = true
                        settings.useWideViewPort = true
                        settings.cacheMode = WebSettings.LOAD_NO_CACHE
                        setOnTouchListener { v, _ ->
                            v.parent?.requestDisallowInterceptTouchEvent(true)
                            false
                        }
                        webViewClient = object : WebViewClient() {
                            override fun onPageFinished(view: WebView?, url: String?) {
                                state.pageLoaded = true
                                val payload = state.pendingJson
                                state.lastSentJson = payload
                                view?.evaluateJavascript("window.setRouteData($payload)", null)
                            }
                        }
                        loadUrl("file:///android_asset/route_preview.html")
                    }
                },
                update = { webView ->
                    if (state.lastSamples !== samples) {
                        state.lastSamples = samples
                        state.pendingJson = samplesJson
                        if (state.pageLoaded && state.lastSentJson != samplesJson) {
                            state.lastSentJson = samplesJson
                            webView.evaluateJavascript("window.setRouteData($samplesJson)", null)
                        }
                    }
                },
                onRelease = { webView ->
                    state.pageLoaded = false
                    webView.stopLoading()
                    webView.destroy()
                },
                modifier = Modifier.fillMaxSize()
            )
        }
    }
}

package com.sjtu.runner.route

import android.os.Bundle
import android.view.MotionEvent
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.Map
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.lifecycle.lifecycleScope
import com.google.gson.Gson
import com.sjtu.runner.ui.theme.SJtuRunnerTheme
import kotlinx.coroutines.launch

class RouteDesignActivity : ComponentActivity() {

    companion object {
        const val EXTRA_ROUTE_SAVED = "route_saved"
        const val EXTRA_ROUTE_NAME = "route_name"
        const val EXTRA_ROUTE_POINTS = "route_points"
    }

    private lateinit var routeManager: RouteManager
    private lateinit var webView: WebView
    private var isSaving = false

    @OptIn(ExperimentalMaterial3Api::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setupSystemBars()
        routeManager = RouteManager(this)

        setContent {
            SJtuRunnerTheme {
                RouteDesignScreen(
                    onBackPressed = { finish() }
                )
            }
        }
    }

    private fun setupSystemBars() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = android.graphics.Color.TRANSPARENT
        window.navigationBarColor = android.graphics.Color.TRANSPARENT
    }

    @OptIn(ExperimentalMaterial3Api::class)
    @Composable
    private fun RouteDesignScreen(onBackPressed: () -> Unit) {
        val darkTheme = isSystemInDarkTheme()
        val themeScript = if (darkTheme) "window.setTheme('dark')" else "window.setTheme('light')"
        Scaffold(
            topBar = {
                TopAppBar(
                    title = {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                Icons.Outlined.Map,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.size(22.dp)
                            )
                            Spacer(modifier = Modifier.width(10.dp))
                            Column {
                                Text("设计跑步路线", style = MaterialTheme.typography.titleMedium)
                                Text(
                                    "点击地图添加坐标点",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    },
                    navigationIcon = {
                        IconButton(onClick = onBackPressed) {
                            Icon(
                                Icons.AutoMirrored.Filled.ArrowBack,
                                contentDescription = "返回"
                            )
                        }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = MaterialTheme.colorScheme.surface.copy(alpha = 0.94f)
                    )
                )
            },
            containerColor = MaterialTheme.colorScheme.background
        ) { paddingValues ->
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(paddingValues)
            ) {
                AndroidView(
                    factory = { context ->
                        WebView(context).apply {
                            layoutParams = ViewGroup.LayoutParams(
                                ViewGroup.LayoutParams.MATCH_PARENT,
                                ViewGroup.LayoutParams.MATCH_PARENT
                            )
                            settings.javaScriptEnabled = true
                            settings.domStorageEnabled = true
                            settings.loadWithOverviewMode = true
                            settings.useWideViewPort = true
                            settings.cacheMode = android.webkit.WebSettings.LOAD_NO_CACHE
                            settings.mediaPlaybackRequiresUserGesture = false

                            setOnTouchListener { v, event ->
                                when (event.action) {
                                    MotionEvent.ACTION_DOWN -> {
                                        v.requestFocus()
                                        false
                                    }
                                    else -> false
                                }
                            }

                            webViewClient = object : WebViewClient() {
                                override fun shouldOverrideUrlLoading(
                                    view: WebView?,
                                    request: android.webkit.WebResourceRequest?
                                ): Boolean {
                                    val url = request?.url?.toString() ?: return true
                                    return !url.startsWith("file:///android_asset/")
                                }

                                override fun onPageFinished(view: WebView?, url: String?) {
                                    view?.evaluateJavascript(themeScript, null)
                                }
                            }

                            addJavascriptInterface(AndroidBridge(), "AndroidInterface")
                            loadUrl("file:///android_asset/route_design.html")
                        }.also { webView = it }
                    },
                    update = { view ->
                        view.evaluateJavascript(themeScript, null)
                    },
                    modifier = Modifier.fillMaxSize()
                )
            }
        }
    }

    inner class AndroidBridge {
        @JavascriptInterface
        fun onSaveRoute(routeName: String, pointsJson: String) {
            if (isSaving) return
            val cleanName = routeName.trim()
            if (cleanName.isEmpty() || cleanName.length > 64 || pointsJson.length > 2 * 1024 * 1024) {
                return
            }
            isSaving = true

            runOnUiThread {
                lifecycleScope.launch {
                    try {
                        val points = parsePointsJson(pointsJson)
                        if (points.size < 2 || points.size > 30_000) {
                            Toast.makeText(this@RouteDesignActivity, "坐标点数量无效（需 2–30000 个点）", Toast.LENGTH_SHORT).show()
                            isSaving = false
                            return@launch
                        }

                        val route = routeManager.saveCustomRoute(cleanName, points)
                        if (route != null) {
                            Toast.makeText(
                                this@RouteDesignActivity,
                                "路线保存成功！共${points.size}个点",
                                Toast.LENGTH_LONG
                            ).show()

                            val intent = intent.apply {
                                putExtra(EXTRA_ROUTE_SAVED, true)
                                putExtra(EXTRA_ROUTE_NAME, route.name)
                            }
                            setResult(RESULT_OK, intent)
                            finish()
                        } else {
                            Toast.makeText(this@RouteDesignActivity, "保存失败", Toast.LENGTH_SHORT).show()
                            isSaving = false
                        }
                    } catch (e: Exception) {
                        Toast.makeText(this@RouteDesignActivity, "保存出错: ${e.message}", Toast.LENGTH_SHORT).show()
                        isSaving = false
                    }
                }
            }
        }
    }

    private fun parsePointsJson(json: String): List<Pair<Double, Double>> {
        val gson = Gson()
        val type = object : com.google.gson.reflect.TypeToken<List<Map<String, Double>>>() {}.type
        val pointsList: List<Map<String, Double>> = gson.fromJson(json, type)
        return pointsList.mapNotNull { point ->
            val lng = point["lng"]
            val lat = point["lat"]
            if (lng != null && lat != null) lng to lat else null
        }
    }
}
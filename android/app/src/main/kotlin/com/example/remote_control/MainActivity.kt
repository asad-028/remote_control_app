package com.example.remote_control

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.view.MotionEvent
import android.view.accessibility.AccessibilityManager
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.remote_control/screen_capture"
    private val TOUCH_CHANNEL = "com.example.remote_control/touch"
    private val backgroundExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        // Screen capture channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "startForegroundService") {
                try {
                    val serviceIntent = Intent(this, ScreenCaptureService::class.java)
                    
                    // Android 16+ requires the service to be running BEFORE MediaProjection.start()
                    // We must start it synchronously and ensure it's ready
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        // Start the foreground service
                        startForegroundService(serviceIntent)
                        android.util.Log.d("MainActivity", "Foreground service startForegroundService() called")
                        
                        // For Android 16+, we need to ensure the service is fully started
                        // The service will call startForeground() in onStartCommand
                        // Give it a moment to initialize
                        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                            android.util.Log.d("MainActivity", "Foreground service should be ready now")
                        }, 100)
                    } else {
                        // Pre-Android 8.0
                        startService(serviceIntent)
                    }
                    result.success(true)
                } catch (e: Exception) {
                    android.util.Log.e("MainActivity", "Failed to start foreground service: ${e.message}", e)
                    result.error("SERVICE_ERROR", "Failed to start foreground service: ${e.message}", null)
                }
            } else if (call.method == "stopForegroundService") {
                try {
                    val serviceIntent = Intent(this, ScreenCaptureService::class.java)
                    stopService(serviceIntent)
                    android.util.Log.d("MainActivity", "Foreground service stopped")
                    result.success(true)
                } catch (e: Exception) {
                    android.util.Log.e("MainActivity", "Failed to stop foreground service: ${e.message}", e)
                    result.error("SERVICE_ERROR", "Failed to stop foreground service: ${e.message}", null)
                }
            } else {
                result.notImplemented()
            }
        }
        
        // Touch injection channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TOUCH_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "checkAccessibilityEnabled") {
                result.success(isAccessibilityServiceEnabled())
                return@setMethodCallHandler
            }
            if (call.method == "openAccessibilitySettings") {
                openAccessibilitySettings()
                result.success(true)
                return@setMethodCallHandler
            }
            if (call.method == "getScreenDimensions") {
                val windowManager = getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager
                val display = windowManager.defaultDisplay
                val outMetrics = android.util.DisplayMetrics()
                display.getRealMetrics(outMetrics)
                
                val screenWidth = outMetrics.widthPixels
                val screenHeight = outMetrics.heightPixels
                
                android.util.Log.d("TouchInjection", "Reporting screen dimensions: ${screenWidth}x${screenHeight}")
                
                result.success(mapOf(
                    "width" to screenWidth,
                    "height" to screenHeight
                ))
                return@setMethodCallHandler
            }
            when (call.method) {
                "tap" -> {
                    val x = call.argument<Int>("x") ?: 0
                    val y = call.argument<Int>("y") ?: 0
                    // Run on background thread
                    backgroundExecutor.execute {
                        try {
                            injectTap(x, y)
                            mainHandler.post { 
                                try {
                                    result.success(true) 
                                } catch (e: Exception) {
                                    android.util.Log.e("MainActivity", "Error sending success result: ${e.message}")
                                }
                            }
                        } catch (e: Exception) {
                            mainHandler.post { 
                                try {
                                    result.error("TOUCH_ERROR", "Failed to inject tap: ${e.message}", null) 
                                } catch (e2: Exception) {
                                     android.util.Log.e("MainActivity", "Error sending error result: ${e2.message}")
                                }
                            }
                        }
                    }
                }
                "drag" -> {
                    val startX = call.argument<Int>("startX") ?: 0
                    val startY = call.argument<Int>("startY") ?: 0
                    val endX = call.argument<Int>("endX") ?: 0
                    val endY = call.argument<Int>("endY") ?: 0
                    // Run on background thread
                    backgroundExecutor.execute {
                        try {
                            injectDrag(startX, startY, endX, endY)
                            mainHandler.post { 
                                try {
                                    result.success(true) 
                                } catch (e: Exception) {
                                    android.util.Log.e("MainActivity", "Error sending success result: ${e.message}")
                                }
                            }
                        } catch (e: Exception) {
                            mainHandler.post { 
                                try {
                                    result.error("TOUCH_ERROR", "Failed to inject drag: ${e.message}", null) 
                                } catch (e2: Exception) {
                                     android.util.Log.e("MainActivity", "Error sending error result: ${e2.message}")
                                }
                            }
                        }
                    }
                }
                "scroll" -> {
                    val x = call.argument<Int>("x") ?: 0
                    val y = call.argument<Int>("y") ?: 0
                    val deltaX = call.argument<Int>("deltaX") ?: 0
                    val deltaY = call.argument<Int>("deltaY") ?: 0
                    // Run on background thread
                    backgroundExecutor.execute {
                        try {
                            injectScroll(x, y, deltaX, deltaY)
                            mainHandler.post { 
                                try {
                                    result.success(true) 
                                } catch (e: Exception) {
                                    android.util.Log.e("MainActivity", "Error sending success result: ${e.message}")
                                }
                            }
                        } catch (e: Exception) {
                            mainHandler.post { 
                                try {
                                    result.error("TOUCH_ERROR", "Failed to inject scroll: ${e.message}", null) 
                                } catch (e2: Exception) {
                                     android.util.Log.e("MainActivity", "Error sending error result: ${e2.message}")
                                }
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
    
    private fun injectTap(x: Int, y: Int) {
        try {
            android.util.Log.d("TouchInjection", "Injecting tap at ($x, $y) on thread: ${Thread.currentThread().name}")
            
            // Try AccessibilityService first (recommended for regular apps)
            val success = TouchAccessibilityService.performTap(x, y)
            if (success) {
                android.util.Log.d("TouchInjection", "Tap injected via AccessibilityService")
                return
            }
            
            // Fallback: Try Instrumentation (requires system permissions)
            try {
                val downTime = SystemClock.uptimeMillis()
                val eventTime = SystemClock.uptimeMillis()
                
                val downEvent = MotionEvent.obtain(
                    downTime, eventTime, MotionEvent.ACTION_DOWN, x.toFloat(), y.toFloat(), 0
                )
                val upEvent = MotionEvent.obtain(
                    downTime, eventTime + 10, MotionEvent.ACTION_UP, x.toFloat(), y.toFloat(), 0
                )
                
                val instrumentation = android.app.Instrumentation()
                instrumentation.sendPointerSync(downEvent)
                Thread.sleep(10)
                instrumentation.sendPointerSync(upEvent)
                
                downEvent.recycle()
                upEvent.recycle()
                android.util.Log.d("TouchInjection", "Tap injected via Instrumentation")
            } catch (e: Exception) {
                android.util.Log.e("TouchInjection", "Instrumentation failed: ${e.message}", e)
                // Final fallback: Try shell command (requires root or special permissions)
                try {
                    val process = Runtime.getRuntime().exec("input tap $x $y")
                    val exitCode = process.waitFor()
                    if (exitCode == 0) {
                        android.util.Log.d("TouchInjection", "Tap injected via shell command")
                    } else {
                        android.util.Log.e("TouchInjection", "Shell command failed with exit code: $exitCode")
                    }
                } catch (e2: Exception) {
                    android.util.Log.e("TouchInjection", "All methods failed: ${e2.message}", e2)
                }
            }
        } catch (e: Exception) {
            android.util.Log.e("TouchInjection", "Error injecting tap: ${e.message}", e)
        }
    }
    
    private fun injectDrag(startX: Int, startY: Int, endX: Int, endY: Int) {
        try {
            android.util.Log.d("TouchInjection", "Injecting drag from ($startX, $startY) to ($endX, $endY)")
            
            // Try AccessibilityService first
            val success = TouchAccessibilityService.performDrag(startX, startY, endX, endY)
            if (success) {
                android.util.Log.d("TouchInjection", "Drag injected via AccessibilityService")
                return
            }
            
            // Fallback: Try Instrumentation
            try {
                val downTime = SystemClock.uptimeMillis()
                val steps = 10
                val stepX = (endX - startX).toFloat() / steps
                val stepY = (endY - startY).toFloat() / steps
                
                val instrumentation = android.app.Instrumentation()
                
                // Down event
                val downEvent = MotionEvent.obtain(
                    downTime, SystemClock.uptimeMillis(), MotionEvent.ACTION_DOWN,
                    startX.toFloat(), startY.toFloat(), 0
                )
                instrumentation.sendPointerSync(downEvent)
                downEvent.recycle()
                
                // Move events
                for (i in 1 until steps) {
                    val x = startX + (stepX * i)
                    val y = startY + (stepY * i)
                    val moveEvent = MotionEvent.obtain(
                        downTime, SystemClock.uptimeMillis(), MotionEvent.ACTION_MOVE,
                        x, y, 0
                    )
                    instrumentation.sendPointerSync(moveEvent)
                    moveEvent.recycle()
                    Thread.sleep(5)
                }
                
                // Up event
                val upEvent = MotionEvent.obtain(
                    downTime, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP,
                    endX.toFloat(), endY.toFloat(), 0
                )
                instrumentation.sendPointerSync(upEvent)
                upEvent.recycle()
                android.util.Log.d("TouchInjection", "Drag injected via Instrumentation")
            } catch (e: Exception) {
                android.util.Log.e("TouchInjection", "Error injecting drag: ${e.message}", e)
            }
        } catch (e: Exception) {
            android.util.Log.e("TouchInjection", "Error injecting drag: ${e.message}", e)
        }
    }
    
    private fun injectScroll(x: Int, y: Int, deltaX: Int, deltaY: Int) {
        try {
            android.util.Log.d("TouchInjection", "Injecting scroll at ($x, $y) with delta ($deltaX, $deltaY)")
            // Scroll is implemented as a swipe
            val startX = x
            val startY = y
            val endX = x + deltaX
            val endY = y + deltaY
            injectDrag(startX, startY, endX, endY)
            android.util.Log.d("TouchInjection", "Scroll injected successfully")
        } catch (e: Exception) {
            android.util.Log.e("TouchInjection", "Error injecting scroll: ${e.message}", e)
        }
    }
    
    private fun isAccessibilityServiceEnabled(): Boolean {
        try {
            val accessibilityManager = getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
            val enabledServices = accessibilityManager.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
            val serviceName = TouchAccessibilityService::class.java.canonicalName
            val packageName = packageName
            
            android.util.Log.d("TouchInjection", "Checking accessibility service: $serviceName")
            android.util.Log.d("TouchInjection", "Package name: $packageName")
            android.util.Log.d("TouchInjection", "Enabled services count: ${enabledServices.size}")
            
            enabledServices.forEach { service ->
                android.util.Log.d("TouchInjection", "Found service: ${service.resolveInfo.serviceInfo.name}, package: ${service.resolveInfo.serviceInfo.packageName}")
            }
            
            val isEnabled = enabledServices.any { 
                it.resolveInfo.serviceInfo.name == serviceName && 
                it.resolveInfo.serviceInfo.packageName == packageName
            }
            
            android.util.Log.d("TouchInjection", "Service enabled: $isEnabled")
            android.util.Log.d("TouchInjection", "Service instance available: ${TouchAccessibilityService.getInstance() != null}")
            
            return isEnabled
        } catch (e: Exception) {
            android.util.Log.e("TouchInjection", "Error checking accessibility service: ${e.message}", e)
            return false
        }
    }
    
    private fun openAccessibilitySettings() {
        try {
            val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
            intent.flags = Intent.FLAG_ACTIVITY_NEW_TASK
            startActivity(intent)
        } catch (e: Exception) {
            android.util.Log.e("TouchInjection", "Error opening accessibility settings: ${e.message}", e)
        }
    }
}

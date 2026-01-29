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
import android.media.projection.MediaProjectionManager
import android.app.Activity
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
    
    private var pendingResult: MethodChannel.Result? = null
    private val SCREEN_CAPTURE_REQUEST_CODE = 1001

    // Service Binding
    private var screenCaptureService: ScreenCaptureService? = null
    private var isBound = false
    
    private val connection = object : android.content.ServiceConnection {
        override fun onServiceConnected(className: android.content.ComponentName, service: android.os.IBinder) {
            val binder = service as ScreenCaptureService.LocalBinder
            screenCaptureService = binder.getService()
            isBound = true
            android.util.Log.d("MainActivity", "Connected to ScreenCaptureService")
        }

        override fun onServiceDisconnected(arg0: android.content.ComponentName) {
            isBound = false
            screenCaptureService = null
            android.util.Log.d("MainActivity", "Disconnected from ScreenCaptureService")
        }
    }
    
    override fun onDestroy() {
        super.onDestroy()
        if (isBound) {
            unbindService(connection)
            isBound = false
        }
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        // Bind to Service early to be ready for sync calls
        val intent = Intent(this, ScreenCaptureService::class.java)
        // Eagerly start it as a regular foreground service (Android 14+ requirements)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
        bindService(intent, connection, Context.BIND_AUTO_CREATE)
        
        // Screen capture channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "startForegroundService") {
                 startUnsafeForegroundService(result)
            } else if (call.method == "ensureServiceStarted") {
                // New method to explicitly ensure service is bound and ready
                if (isBound && screenCaptureService != null) {
                    result.success(true)
                } else {
                    // Try to start and bind
                    val intent = Intent(this, ScreenCaptureService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            startForegroundService(intent)
                        } catch (e: Exception) {
                            android.util.Log.e("MainActivity", "Failed to start foreground service: ${e.message}")
                        }
                    } else {
                        startService(intent)
                    }
                    bindService(intent, connection, Context.BIND_AUTO_CREATE)
                    
                    // Wait a bit for binding
                    backgroundExecutor.execute {
                        var attempts = 0
                        while (!isBound && attempts < 20) {
                            Thread.sleep(100)
                            attempts++
                        }
                        
                        mainHandler.post {
                            if (isBound) {
                                result.success(true)
                            } else {
                                result.error("SERVICE_NOT_BOUND", "Failed to bind to service after waiting", null)
                            }
                        }
                    }
                }
            } else if (call.method == "requestScreenPermission") {
                if (Build.VERSION.SDK_INT >= 34) {
                   requestScreenCapturePermission(result)
                } else {
                   startUnsafeForegroundService(result)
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
                // Use DisplayManager to get real metrics, more reliable in background than WindowManager/Activity display
                val displayManager = applicationContext.getSystemService(Context.DISPLAY_SERVICE) as android.hardware.display.DisplayManager
                val display = displayManager.getDisplay(android.view.Display.DEFAULT_DISPLAY)
                
                val outMetrics = android.util.DisplayMetrics()
                display?.getRealMetrics(outMetrics) ?: run {
                    // Final fallback
                    val windowManager = applicationContext.getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager
                    windowManager.defaultDisplay.getRealMetrics(outMetrics)
                }
                
                val screenWidth = outMetrics.widthPixels
                val screenHeight = outMetrics.heightPixels
                val rotation = display?.rotation ?: 0
                
                android.util.Log.d("TouchInjection", "Reporting real display metrics: ${screenWidth}x${screenHeight}, rotation: $rotation")
                
                result.success(mapOf(
                    "width" to screenWidth,
                    "height" to screenHeight,
                    "rotation" to rotation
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



    private fun requestScreenCapturePermission(result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("PENDING_REQUEST", "A screen capture request is already pending", null)
            return
        }
        
        try {
            val mediaProjectionManager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val intent = mediaProjectionManager.createScreenCaptureIntent()
            pendingResult = result
            startActivityForResult(intent, SCREEN_CAPTURE_REQUEST_CODE)
        } catch (e: Exception) {
            android.util.Log.e("MainActivity", "Error requesting screen permission: ${e.message}", e)
            result.error("PERMISSION_ERROR", "Failed to request permission: ${e.message}", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        // SYNCHRONOUS PROMOTION (Fixes Crash + Single Dialog)
        // We intercept ANY RESULT_OK because plugin request codes are unknown.
        // We use TWO methods to promote: Binding call AND explicit Intent (Nuclear Fix)
        if (resultCode == Activity.RESULT_OK) {
             android.util.Log.i("MainActivity", "onActivityResult: RESULT_OK received. RequestCode=$requestCode")
             
             // 1. Double-Start Strategy (Intent)
             try {
                val promoteIntent = Intent(this, ScreenCaptureService::class.java)
                promoteIntent.action = ScreenCaptureService.ACTION_PROMOTE
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(promoteIntent)
                } else {
                    startService(promoteIntent)
                }
                android.util.Log.d("MainActivity", "Sent ACTION_PROMOTE intent to service")
             } catch (e: Exception) {
                android.util.Log.e("MainActivity", "Failed to send promotion intent: ${e.message}")
             }

             // 2. Binding Strategy (Synchronous call)
             if (screenCaptureService != null) {
                 android.util.Log.d("MainActivity", "Promoting via bound service call...")
                 screenCaptureService!!.enableMediaProjectionForeground()
             } else {
                 android.util.Log.e("MainActivity", "Service NOT bound in onActivityResult!")
             }
        }
        
        super.onActivityResult(requestCode, resultCode, data)
        
        // Handle our manual request if it exists (legacy/fallback for older Androids)
        if (requestCode == SCREEN_CAPTURE_REQUEST_CODE) {
             if (resultCode == Activity.RESULT_OK) {
                if (pendingResult != null) {
                    // Start unsafe anyway, the synchronous call above should have handled the type
                    startUnsafeForegroundService(pendingResult!!)
                    pendingResult = null
                }
             } else {
                 pendingResult?.error("PERMISSION_DENIED", "User denied", null)
                 pendingResult = null
             }
        }
    }

    private fun startUnsafeForegroundService(result: MethodChannel.Result?) {
         try {
            val serviceIntent = Intent(this, ScreenCaptureService::class.java)
            
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(serviceIntent)
            } else {
                startService(serviceIntent)
            }
            
            // Wait for service to broadcast it is ready
            backgroundExecutor.execute {
                val latch = java.util.concurrent.CountDownLatch(1)
                val receiver = object : android.content.BroadcastReceiver() {
                    override fun onReceive(context: Context?, intent: Intent?) {
                        android.util.Log.d("MainActivity", "Received service ready broadcast")
                        latch.countDown()
                    }
                }
                
                try {
                    // Register receiver
                    val filter = android.content.IntentFilter("com.example.remote_control.SCREEN_CAPTURE_SERVICE_READY")
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
                    } else {
                        registerReceiver(receiver, filter)
                    }
                    
                    // Wait up to 3 seconds for the service to start
                    val success = latch.await(3000, java.util.concurrent.TimeUnit.MILLISECONDS)
                    
                    mainHandler.post {
                        try {
                            unregisterReceiver(receiver)
                        } catch (e: Exception) {}
                        
                        if (success) {
                            android.util.Log.d("MainActivity", "Service verified ready via broadcast")
                            try { result?.success(true) } catch(e: Exception) {}
                        } else {
                            android.util.Log.e("MainActivity", "Timeout waiting for service ready broadcast")
                            try { result?.error("SERVICE_TIMEOUT", "Timeout waiting for foreground service to start", null) } catch(e: Exception) {}
                        }
                    }
                } catch (e: Exception) {
                    android.util.Log.e("MainActivity", "Error waiting for service: ${e.message}", e)
                    mainHandler.post {
                        try { result?.error("SERVICE_ERROR", "Error waiting for service: ${e.message}", null) } catch(e: Exception) {}
                    }
                }
            }
        } catch (e: Exception) {
            android.util.Log.e("MainActivity", "Failed to start foreground service: ${e.message}", e)
            try { result?.error("SERVICE_ERROR", "Failed to start foreground service: ${e.message}", null) } catch(e: Exception) {}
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

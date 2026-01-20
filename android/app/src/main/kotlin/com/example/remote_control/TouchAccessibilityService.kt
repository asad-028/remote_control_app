package com.example.remote_control

import android.accessibilityservice.AccessibilityService
import android.graphics.PixelFormat
import android.os.Build
import android.util.Log
import android.view.Gravity
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.graphics.Rect
import android.view.accessibility.AccessibilityNodeInfo

class TouchAccessibilityService : AccessibilityService() {
    companion object {
        private const val TAG = "TouchAccessibility"
        private var instance: TouchAccessibilityService? = null
        
        fun getInstance(): TouchAccessibilityService? = instance
        
        fun performTap(x: Int, y: Int): Boolean {
            val service = instance
            return if (service != null) {
                service.injectTap(x, y)
                true
            } else {
                Log.e(TAG, "AccessibilityService not available")
                false
            }
        }
        
        fun performDrag(startX: Int, startY: Int, endX: Int, endY: Int): Boolean {
            val service = instance
            return if (service != null) {
                service.injectDrag(startX, startY, endX, endY)
                true
            } else {
                Log.e(TAG, "AccessibilityService not available")
                false
            }
        }
    }
    
    override fun onServiceConnected() {
        try {
            super.onServiceConnected()
            instance = this
            Log.d(TAG, "✓ TouchAccessibilityService connected and ready")
        } catch (e: Exception) {
            Log.e(TAG, "Error in onServiceConnected: ${e.message}", e)
        }
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        instance = null
        Log.d(TAG, "TouchAccessibilityService unbound")
        return super.onUnbind(intent)
    }
    
    override fun onDestroy() {
        try {
            super.onDestroy()
            instance = null
            Log.d(TAG, "TouchAccessibilityService destroyed")
        } catch (e: Exception) {
             Log.e(TAG, "Error in onDestroy: ${e.message}", e)
        }
    }
    
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // We don't need to handle events, just use the service for touch injection
        try {
            // Keep this empty but safe
        } catch (e: Exception) {
            Log.e(TAG, "Error in onAccessibilityEvent: ${e.message}")
        }
    }
    
    override fun onInterrupt() {
        Log.d(TAG, "TouchAccessibilityService interrupted")
    }
    
    private fun injectTap(x: Int, y: Int): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                Log.d(TAG, "Attempting to inject tap at ($x, $y)")
                
                // Create a small tap gesture - needs a tiny movement to register
                val gesture = android.graphics.Path().apply {
                    moveTo(x.toFloat(), y.toFloat())
                    // Add a tiny movement (1 pixel) to ensure the gesture is recognized
                    lineTo(x.toFloat() + 1, y.toFloat() + 1)
                }
                
                val stroke = android.accessibilityservice.GestureDescription.StrokeDescription(
                    gesture, 0, 50 // 50ms duration for tap
                )
                
                val gestureDescription = android.accessibilityservice.GestureDescription.Builder()
                    .addStroke(stroke)
                    .build()
                
                val success = dispatchGesture(gestureDescription, object : GestureResultCallback() {
                    override fun onCompleted(gestureDescription: android.accessibilityservice.GestureDescription?) {
                        Log.d(TAG, "✓ Tap gesture completed successfully at ($x, $y)")
                    }
                    
                    override fun onCancelled(gestureDescription: android.accessibilityservice.GestureDescription?) {
                        Log.e(TAG, "✗ Tap gesture cancelled at ($x, $y)")
                    }
                }, null)
                
                if (success) {
                    Log.d(TAG, "Gesture dispatch returned true")
                } else {
                    Log.e(TAG, "Gesture dispatch returned false - gesture queue might be full")
                }
                
                success
            } else {
                Log.e(TAG, "Gesture injection requires API 24+, current: ${Build.VERSION.SDK_INT}")
                false
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error injecting tap: ${e.message}", e)
            e.printStackTrace()
            false
        }
    }
    
    private fun injectDrag(startX: Int, startY: Int, endX: Int, endY: Int): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                val gesture = android.graphics.Path().apply {
                    moveTo(startX.toFloat(), startY.toFloat())
                    lineTo(endX.toFloat(), endY.toFloat())
                }
                val duration = 300L // milliseconds
                val gestureDescription = android.accessibilityservice.GestureDescription.Builder()
                    .addStroke(android.accessibilityservice.GestureDescription.StrokeDescription(
                        gesture, 0, duration
                    ))
                    .build()
                
                dispatchGesture(gestureDescription, object : GestureResultCallback() {
                    override fun onCompleted(gestureDescription: android.accessibilityservice.GestureDescription?) {
                        Log.d(TAG, "Drag gesture completed from ($startX, $startY) to ($endX, $endY)")
                    }
                    
                    override fun onCancelled(gestureDescription: android.accessibilityservice.GestureDescription?) {
                        Log.e(TAG, "Drag gesture cancelled")
                    }
                }, null)
                true
            } else {
                Log.e(TAG, "Gesture injection requires API 24+")
                false
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error injecting drag: ${e.message}", e)
            false
        }
    }
}


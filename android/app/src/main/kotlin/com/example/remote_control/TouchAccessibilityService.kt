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
    
    private val lastClickTimes = mutableMapOf<String, Long>()
    private val CLICK_COOLDOWN_MS = 2000L // 2 seconds between clicks for same text

    // Global pause to prevent loops after successful action
    private var automationPausedUntil = 0L

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        
        // Check for global pause
        if (System.currentTimeMillis() < automationPausedUntil) {
            return
        }
        
        // Listen for Window State Changes (Dialogs appearing)
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED || 
            event.eventType == AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED) {
            
            val rootNode = rootInActiveWindow ?: return
            
            // SECURITY: Only automate clicks on System UI or Permission Controller packages
            // This prevents clicking "Start" on unrelated apps (like WhatsApp, or our own app's UI)
            val pkgName = rootNode.packageName?.toString() ?: ""
            if (!pkgName.contains("com.android.systemui", ignoreCase = true) && 
                !pkgName.contains("permission", ignoreCase = true) &&
                !pkgName.contains("android", ignoreCase = true)) {
                
                // Allow our own app for debugging or specific in-app dialogs if needed, 
                // but for now, STRICTLY system dialogs only.
                // Log.v(TAG, "Ignoring event from non-system package: $pkgName")
                return 
            }
            
            Log.d(TAG, "Processing event from system package: $pkgName")
            
            // 1. Handle Android 15 Dropdown (Open dropdown if "A single app" is selected)
            debouncedClick(rootNode, "A single app")

            // 2. Handle "Entire screen" selection 
            debouncedClick(rootNode, "Entire screen")
            
            // 3. Handle "Start now" / "Share" button (and variants)
            // If any of these work, we PAUSE automation to prevent loops
            if (debouncedClick(rootNode, "Start now") ||
                debouncedClick(rootNode, "Share screen") || // Common on Pixel/Samsung
                debouncedClick(rootNode, "START NOW") ||
                debouncedClick(rootNode, "Start")) { // Some AOSP builds
                
                 Log.d(TAG, "✓ Start action clicked. Pausing automation for 10s.")
                 automationPausedUntil = System.currentTimeMillis() + 10000L
            }
        }
    }

    private fun debouncedClick(rootNode: AccessibilityNodeInfo, text: String): Boolean {
        val currentTime = System.currentTimeMillis()
        val lastTime = lastClickTimes[text] ?: 0L
        
        // Cooldown check 
        if (currentTime - lastTime < CLICK_COOLDOWN_MS) {
            return false
        }

        val nodes = rootNode.findAccessibilityNodeInfosByText(text)
        if (nodes.isNotEmpty()) {
            var actionSuccess = false
            
            // Iterate through ALL matching nodes to find the best candidate
            for (node in nodes) {
                if (actionSuccess) break // Already clicked one, just finish loop to recycle
                
                // Safety check: Don't click "Stop sharing" when looking for "Start" or "Share"
                val nodeText = node.text?.toString() ?: ""
                if (nodeText.contains("Stop", ignoreCase = true)) {
                    continue
                }
                
                // Check if node is usable (enabled and clickable)
                if (node.isEnabled && node.isClickable) {
                   Log.d(TAG, "✓ Clickable node found: '$text'")
                   val clicked = node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                   if (clicked) {
                       Log.d(TAG, "✓ Action dispatched to: '$text'")
                       lastClickTimes[text] = currentTime
                       actionSuccess = true
                   }
                }
                
                // Try parents if node itself isn't clickable and we haven't succeeded yet
                if (!actionSuccess) {
                    var parent = node.parent
                    val maxDepth = 5 
                    var depth = 0
                    while (parent != null && depth < maxDepth) {
                        if (parent.isEnabled && parent.isClickable) {
                            Log.d(TAG, "✓ Clickable parent found for: '$text'")
                            val clicked = parent.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                             if (clicked) {
                               Log.d(TAG, "✓ Action dispatched to parent of: '$text'")
                               lastClickTimes[text] = currentTime
                               actionSuccess = true

                               break // Break parent loop
                            }
                        }
                        parent = parent.parent
                        depth++
                    }
                }
            }
            
            // Clean up nodes after use (CRITICAL: Must be done even if success)
            for (node in nodes) {
                try { node.recycle() } catch (e: Exception) {}
            }
            
            return actionSuccess
        }
        return false
    }

    private fun findAndClickNodeByText(node: AccessibilityNodeInfo, text: String) {
        // This method is now replaced by debouncedClick above
    }
    
    override fun onInterrupt() {
        Log.d(TAG, "TouchAccessibilityService interrupted")
    }
    
    private fun injectTap(x: Int, y: Int): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                Log.d(TAG, "Attempting to inject tap at ($x, $y)")
                
                // Create a tap gesture - no movement needed for a simple tap
                val gesture = android.graphics.Path().apply {
                    moveTo(x.toFloat(), y.toFloat())
                }
                
                val stroke = android.accessibilityservice.GestureDescription.StrokeDescription(
                    gesture, 0, 40 // 40ms duration for tap (fast but reliable)
                )
                
                val gestureDescription = android.accessibilityservice.GestureDescription.Builder()
                    .addStroke(stroke)
                    .build()
                
                val success = dispatchGesture(gestureDescription, object : GestureResultCallback() {
                    override fun onCompleted(gestureDescription: android.accessibilityservice.GestureDescription?) {
                        Log.d(TAG, "✓ Tap gesture completed at ($x, $y)")
                    }
                    
                    override fun onCancelled(gestureDescription: android.accessibilityservice.GestureDescription?) {
                        Log.e(TAG, "✗ Tap gesture cancelled at ($x, $y) - check if screen is off or another gesture is in progress")
                    }
                }, null)
                
                if (!success) {
                    Log.e(TAG, "✗ Gesture dispatch failed (returned false). Queue might be full or service state invalid.")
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
                        Log.d(TAG, "✓ Drag gesture completed from ($startX, $startY) to ($endX, $endY)")
                    }
                    
                    override fun onCancelled(gestureDescription: android.accessibilityservice.GestureDescription?) {
                        Log.e(TAG, "✗ Drag gesture cancelled from ($startX, $startY) to ($endX, $endY)")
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


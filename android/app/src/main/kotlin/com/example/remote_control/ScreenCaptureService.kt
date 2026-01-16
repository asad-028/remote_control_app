package com.example.remote_control

import android.app.*
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

class ScreenCaptureService : Service() {
    override fun onBind(intent: Intent?): IBinder? {
        return null
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            android.util.Log.d("ScreenCaptureService", "onStartCommand called, SDK: ${Build.VERSION.SDK_INT}")
            
            // For Android 14+ (API 34+), we need to specify the foreground service type
            // Android 16+ requires this service to be running BEFORE MediaProjection.start()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                // Android 14+ requires the foreground service type as an int flag
                // This MUST be called before MediaProjection.start() on Android 16+
                startForeground(
                    1, 
                    createNotification(),
                    android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                )
                android.util.Log.d("ScreenCaptureService", "Foreground service started with MEDIA_PROJECTION type")
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                // Android 8.0+ requires startForeground
                startForeground(1, createNotification())
                android.util.Log.d("ScreenCaptureService", "Foreground service started (Android 8.0+)")
            } else {
                // Pre-Android 8.0
                startForeground(1, createNotification())
                android.util.Log.d("ScreenCaptureService", "Foreground service started (pre-Android 8.0)")
            }
        } catch (e: Exception) {
            android.util.Log.e("ScreenCaptureService", "Error starting foreground service: ${e.message}", e)
            // Try to start without foreground service type if the above fails
            try {
                startForeground(1, createNotification())
                android.util.Log.d("ScreenCaptureService", "Foreground service started with fallback method")
            } catch (e2: Exception) {
                android.util.Log.e("ScreenCaptureService", "Failed to start foreground service: ${e2.message}", e2)
                // Re-throw to ensure the error is visible
                throw e2
            }
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        stopSelf()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Screen Capture Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Service for screen capture"
                // For Android 14+, ensure the channel is properly configured
                setShowBadge(false)
            }
            val notificationManager = getSystemService(NotificationManager::class.java)
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun createNotification(): Notification {
        val intent = Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this, 0, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        // Use app icon instead of system drawable for better compatibility
        val iconResId = resources.getIdentifier("ic_launcher", "mipmap", packageName)
        val smallIcon = if (iconResId != 0) iconResId else android.R.drawable.ic_dialog_info

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Screen Sharing Active")
            .setContentText("Your screen is being shared")
            .setSmallIcon(smallIcon)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "screen_capture_channel"
    }
}



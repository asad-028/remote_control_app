package com.example.remote_control

import android.app.*
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

class ScreenCaptureService : Service() {
    // Binder given to clients
    private val binder = LocalBinder()
    
    inner class LocalBinder : android.os.Binder() {
        fun getService(): ScreenCaptureService = this@ScreenCaptureService
    }
    
    override fun onBind(intent: Intent?): IBinder? {
        return binder
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }
    
    /**
     * Call this specifically when permission is known granted, e.g. from onActivityResult.
     * This forces the service to upgrade to mediaProjection type immediately.
     */
    fun enableMediaProjectionForeground() {
         try {
             if (Build.VERSION.SDK_INT >= 29) {
                 val notification = createNotification()
                 val type = android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                 androidx.core.app.ServiceCompat.startForeground(this, 1, notification, type)
                 android.util.Log.d("ScreenCaptureService", "Service promoted to MEDIA_PROJECTION type via Binding")
             }
         } catch (e: Exception) {
             android.util.Log.e("ScreenCaptureService", "Failed to promote service: ${e.message}", e)
             // If we fail here (e.g. no permission yet), it will crash later anyway.
         }
    }


    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            android.util.Log.d("ScreenCaptureService", "onStartCommand called, SDK: ${Build.VERSION.SDK_INT}")
            
            val notification = createNotification()
            
            if (Build.VERSION.SDK_INT >= 29) {
                 // API 29+ (Android 10+)
                 // For Android 14+ (API 34), mediaProjection type is MANDATORY.
                 // We apply it for API 29+ generally as good practice if defined in manifest
                 try {
                     // Using fully qualified name for the type to ensure it compiles
                     val type = android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                     androidx.core.app.ServiceCompat.startForeground(this, 1, notification, type)
                     android.util.Log.d("ScreenCaptureService", "Foreground service started with MEDIA_PROJECTION type (ServiceCompat)")
                 } catch (e: Exception) {
                     android.util.Log.e("ScreenCaptureService", "Failed to start with MEDIA_PROJECTION type: ${e.message}", e)
                     // If we are on Android 14+, failing here means we WILL crash later.
                     // But we try fallback just in case the error was minor.
                     if (Build.VERSION.SDK_INT >= 34) {
                         android.util.Log.e("ScreenCaptureService", "CRITICAL WARNING: Android 14+ requires typed foreground service. Proceeding with fallback but crash is likely.")
                     }
                     startForeground(1, notification)
                 }
                 
                 // Notify MainActivity that service is ready
                 val broadcastIntent = Intent("com.example.remote_control.SCREEN_CAPTURE_SERVICE_READY")
                 // Add package name to ensure explicit broadcast (safer)
                 broadcastIntent.setPackage(packageName)
                 sendBroadcast(broadcastIntent)
                 android.util.Log.d("ScreenCaptureService", "Broadcast sent: SCREEN_CAPTURE_SERVICE_READY")
                 
            } else {
                // Pre-Android 10
                startForeground(1, notification)
                android.util.Log.d("ScreenCaptureService", "Foreground service started (legacy)")
                
                // Notify MainActivity that service is ready
                val broadcastIntent = Intent("com.example.remote_control.SCREEN_CAPTURE_SERVICE_READY")
                broadcastIntent.setPackage(packageName)
                sendBroadcast(broadcastIntent)
            }
        } catch (e: Exception) {
            android.util.Log.e("ScreenCaptureService", "CRITICAL: Error starting foreground service: ${e.message}", e)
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



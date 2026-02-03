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
    
    // Track promotion state to prevent accidental demotion
    private var isPromoted = false

    /**
     * Call this specifically when permission is known granted, e.g. from onActivityResult.
     * This forces the service to upgrade to mediaProjection type immediately.
     */
    fun enableMediaProjectionForeground() {
         try {
             android.util.Log.d("ScreenCaptureService", "Promoting service to MEDIA_PROJECTION type. SDK: ${Build.VERSION.SDK_INT}")
             if (Build.VERSION.SDK_INT >= 29) {
                 val notification = createNotification()
                 val type = android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                 androidx.core.app.ServiceCompat.startForeground(this, 1, notification, type)
                 isPromoted = true // Mark as promoted
                 android.util.Log.i("ScreenCaptureService", "SUCCESS: Service promoted to MEDIA_PROJECTION type")
             } else {
                 android.util.Log.d("ScreenCaptureService", "Legacy SDK (<29), no special type needed")
             }
         } catch (e: Exception) {
             android.util.Log.e("ScreenCaptureService", "CRITICAL ERROR: Failed to promote service: ${e.message}", e)
         }
    }


    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val action = intent?.action
            android.util.Log.d("ScreenCaptureService", "onStartCommand: action=$action, SDK=${Build.VERSION.SDK_INT}, isPromoted=$isPromoted")
            
            if (action == ACTION_PROMOTE) {
                enableMediaProjectionForeground()
                return START_NOT_STICKY
            }

            val notification = createNotification()
            
            // Start as a regular foreground service first to satisfy OS requirements
            if (Build.VERSION.SDK_INT >= 29) {
                 try {
                     if (isPromoted) {
                         // PRESERVE THE TYPE if already promoted!
                         val type = android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                         androidx.core.app.ServiceCompat.startForeground(this, 1, notification, type)
                         android.util.Log.d("ScreenCaptureService", "Foreground service started (preserved MEDIA_PROJECTION)")
                     } else {
                         startForeground(1, notification)
                         android.util.Log.d("ScreenCaptureService", "Foreground service started (initial/generic)")
                     }
                 } catch (e: Exception) {
                     android.util.Log.e("ScreenCaptureService", "Failed to start initial foreground service: ${e.message}", e)
                 }
                 
                 // Notify MainActivity that service is ready
                 val broadcastIntent = Intent("com.example.remote_control.SCREEN_CAPTURE_SERVICE_READY")
                 broadcastIntent.setPackage(packageName)
                 sendBroadcast(broadcastIntent)
                 
            } else {
                startForeground(1, notification)
                android.util.Log.d("ScreenCaptureService", "Foreground service started (legacy)")
                
                val broadcastIntent = Intent("com.example.remote_control.SCREEN_CAPTURE_SERVICE_READY")
                broadcastIntent.setPackage(packageName)
                sendBroadcast(broadcastIntent)
            }
        } catch (e: Exception) {
            android.util.Log.e("ScreenCaptureService", "CRITICAL: Error in onStartCommand: ${e.message}", e)
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        android.util.Log.d("ScreenCaptureService", "onTaskRemoved: App swiped away. Cleaning up for restart.")
        
        // Stop the service immediately
        stopForeground(true)
        stopSelf()

        // Use a short delay to allow the OS to process the service stop before killing the process
        // This ensures the next launch starts from a completely fresh state
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            android.util.Log.d("ScreenCaptureService", "onTaskRemoved: Killing process for clean state.")
            android.os.Process.killProcess(android.os.Process.myPid())
        }, 500)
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
        const val ACTION_PROMOTE = "com.example.remote_control.ACTION_PROMOTE_SERVICE"
    }
}



package com.iqube.iqube_companion

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.content.ContextCompat

class ScooterBackgroundService : Service() {

    companion object {
        private const val CHANNEL_ID = "iqube_bg_ble"
        private const val NOTIF_ID = 4201
        private const val KEY_BG_ENABLED = "bg_ble_enabled"

        @Volatile
        var statusText = "Standby for TVS iQube"

        fun setEnabledPref(context: Context, enabled: Boolean) {
            context.getSharedPreferences(ScooterBluetoothReceiver.PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_BG_ENABLED, enabled)
                .apply()
        }

        fun isEnabledPref(context: Context): Boolean {
            return context.getSharedPreferences(
                ScooterBluetoothReceiver.PREFS_NAME,
                Context.MODE_PRIVATE
            ).getBoolean(KEY_BG_ENABLED, false)
        }

        fun start(context: Context): Boolean {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED
            ) {
                return false
            }
            val intent = Intent(context, ScooterBackgroundService::class.java)
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (_: Exception) {
                false
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, ScooterBackgroundService::class.java))
        }

        fun updateStatus(context: Context, text: String) {
            if (statusText == text) return
            statusText = text
            val mgr = context.getSystemService(NotificationManager::class.java) ?: return
            mgr.notify(NOTIF_ID, buildNotification(context, text))
        }

        private fun buildNotification(context: Context, text: String): Notification {
            val mgr = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && mgr != null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Scooter Live Link",
                    NotificationManager.IMPORTANCE_LOW
                )
                mgr.createNotificationChannel(ch)
            }
            val launch = Intent(context, MainActivity::class.java)
            val pi = PendingIntent.getActivity(
                context,
                0,
                launch,
                PendingIntent.FLAG_IMMUTABLE
            )
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            return builder
                .setSmallIcon(R.drawable.ic_stat_iqube)
                .setContentTitle("TVS iQube Cockpit")
                .setContentText(text)
                .setContentIntent(pi)
                .setOngoing(true)
                .build()
        }
    }

    override fun onCreate() {
        super.onCreate()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIF_ID,
                    buildNotification(this, statusText),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                )
            } else {
                startForeground(NOTIF_ID, buildNotification(this, statusText))
            }
        } catch (_: Exception) {
            stopSelf()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = getSharedPreferences(ScooterBluetoothReceiver.PREFS_NAME, Context.MODE_PRIVATE)
        val addr = prefs.getString(ScooterBluetoothReceiver.KEY_TARGET_ADDRESS, null)
        if (!addr.isNullOrBlank()) {
            TvsBleHolder.get(this).connect(addr, userInitiated = false)
        }
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Keep the background BLE service alive when the user swipes the task away.
        if (!isEnabledPref(this)) {
            stopSelf()
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (!isEnabledPref(this)) {
            TvsBleHolder.get(this).disconnect(userInitiated = true)
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}

class ClusterBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        if (!ScooterBackgroundService.isEnabledPref(context)) return
        ScooterBackgroundService.start(context)
    }
}

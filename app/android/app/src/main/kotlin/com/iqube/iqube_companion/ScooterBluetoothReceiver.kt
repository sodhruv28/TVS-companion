package com.iqube.iqube_companion

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel

class ScooterBluetoothReceiver : BroadcastReceiver() {

    companion object {
        const val PREFS_NAME = "iqube_bt_prefs"
        const val KEY_TARGET_ADDRESS = "target_address"
        const val KEY_TARGET_NAME = "target_name"
        const val KEY_NOTIFY_CONNECT = "notify_on_connect"
        const val CHANNEL_ID = "iqube_bt_events"

        @Volatile
        var eventSink: EventChannel.EventSink? = null
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return

        if (action == BluetoothAdapter.ACTION_STATE_CHANGED) {
            val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
            val enabled = state == BluetoothAdapter.STATE_ON
            if (ScooterBackgroundService.isEnabledPref(context)) {
                TvsBleHolder.get(context).onBluetoothStateChanged(enabled)
            }
            eventSink?.success(
                mapOf(
                    "type" to "adapter_state",
                    "enabled" to enabled
                )
            )
            return
        }

        val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
        }
        val address = device?.address ?: return
        val name = safeDeviceName(context, device)

        val eventType = when (action) {
            BluetoothDevice.ACTION_ACL_CONNECTED -> "connected"
            BluetoothDevice.ACTION_ACL_DISCONNECTED -> "disconnected"
            else -> return
        }

        eventSink?.success(
            mapOf(
                "type" to eventType,
                "address" to address,
                "name" to name
            )
        )

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val targetAddr = prefs.getString(KEY_TARGET_ADDRESS, null)
        val notifyConnect = prefs.getBoolean(KEY_NOTIFY_CONNECT, true)

        if (targetAddr != null && targetAddr.equals(address, ignoreCase = true)) {
            if (eventType == "connected") {
                if (ScooterBackgroundService.isEnabledPref(context)) {
                    ScooterBackgroundService.start(context)
                    TvsBleHolder.get(context).connect(targetAddr, userInitiated = false)
                }
                if (notifyConnect) {
                    showConnectNotification(context, name ?: "TVS iQube")
                }
            }
        }
    }

    private fun safeDeviceName(context: Context, device: BluetoothDevice): String? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT)
            != PackageManager.PERMISSION_GRANTED
        ) {
            return null
        }
        return try {
            device.name
        } catch (_: SecurityException) {
            null
        }
    }

    private fun showConnectNotification(context: Context, scooterName: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Scooter Bluetooth Connection",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Alerts when your phone connects to your TVS iQube"
            }
            mgr.createNotificationChannel(channel)
        }

        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val pendingIntent = PendingIntent.getActivity(
            context,
            401,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_iqube)
            .setContentTitle("$scooterName Connected")
            .setContentText("Tap to open iQube Cockpit and track your ride")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()

        mgr.notify(4001, notification)
    }
}

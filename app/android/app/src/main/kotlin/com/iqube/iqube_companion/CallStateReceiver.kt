package com.iqube.iqube_companion

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.ContactsContract
import android.telephony.TelephonyManager

class CallStateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getStringExtra(TelephonyManager.EXTRA_STATE) !=
            TelephonyManager.EXTRA_STATE_RINGING
        ) {
            ClusterNotificationRelayService.post(
                mapOf(
                    "package" to "phone_state",
                    "title" to "",
                    "text" to "",
                    "category" to "call_ended"
                )
            )
            return
        }
        @Suppress("DEPRECATION")
        val number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER) ?: return
        ClusterNotificationRelayService.post(
            mapOf(
                "package" to "phone_state",
                "title" to (contactName(context, number) ?: number),
                "text" to "",
                "category" to "call"
            )
        )
    }

    private fun contactName(context: Context, number: String): String? = try {
        val uri = Uri.withAppendedPath(
            ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
            Uri.encode(number)
        )
        context.contentResolver.query(
            uri,
            arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME),
            null,
            null,
            null
        )?.use { if (it.moveToFirst()) it.getString(0) else null }
    } catch (_: SecurityException) {
        null
    }
}

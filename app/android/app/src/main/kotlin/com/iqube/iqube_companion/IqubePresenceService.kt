package com.iqube.iqube_companion

import android.companion.AssociationInfo
import android.companion.CompanionDeviceService
import android.content.Context
import android.os.Build
import androidx.annotation.RequiresApi

/**
 * Wakes [ScooterBackgroundService] and initiates BLE connect automatically when Android's
 * CompanionDeviceManager detects the associated TVS iQube cluster advertising nearby.
 */
@RequiresApi(Build.VERSION_CODES.S)
class IqubePresenceService : CompanionDeviceService() {

    override fun onDeviceAppeared(associationInfo: AssociationInfo) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            handleDeviceAppeared(associationInfo.deviceMacAddress?.toString())
        }
    }

    @Deprecated("Used by Android 12 (API 31-32)")
    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onDeviceAppeared(address: String) {
        handleDeviceAppeared(address)
    }

    private fun handleDeviceAppeared(appearedAddress: String?) {
        if (!ScooterBackgroundService.isEnabledPref(this)) return
        val prefs = getSharedPreferences(ScooterBluetoothReceiver.PREFS_NAME, Context.MODE_PRIVATE)
        val savedAddress = prefs.getString(ScooterBluetoothReceiver.KEY_TARGET_ADDRESS, null)
            ?.takeIf { it.isNotBlank() }
            ?: return

        if (!appearedAddress.isNullOrBlank() &&
            !appearedAddress.equals(savedAddress, ignoreCase = true)
        ) {
            return
        }

        if (ScooterBackgroundService.start(this)) {
            TvsBleHolder.get(this).connect(savedAddress, userInitiated = false)
        }
    }
}

package com.iqube.iqube_companion

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.companion.AssociationInfo
import android.companion.AssociationRequest
import android.companion.BluetoothLeDeviceFilter
import android.companion.CompanionDeviceManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.IntentSender
import android.content.pm.PackageManager
import android.location.Geocoder
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.provider.Settings
import android.view.KeyEvent
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.regex.Pattern

class MainActivity : FlutterActivity() {

    companion object {
        private const val METHOD_CHANNEL = "com.iqube.iqube_companion/bluetooth"
        private const val EVENT_CHANNEL = "com.iqube.iqube_companion/bluetooth_events"
        private const val CLUSTER_NOTIF_CHANNEL = "com.iqube.iqube_companion/cluster_notifications"
        private const val REQ_BT_PERMISSIONS = 9102
        private const val REQ_PHONE_PERMISSIONS = 9103
        private const val REQ_COMPANION_ASSOC = 9104
        private val BATTERY_SERVICE_UUID = UUID.fromString("0000180f-0000-1000-8000-00805f9b34fb")
        private val BATTERY_LEVEL_CHAR_UUID = UUID.fromString("00002a19-0000-1000-8000-00805f9b34fb")
        private val IQUBE_NAME_PATTERN = Pattern.compile(".*(IQUBE|TVSBT|TVS|U388).*", Pattern.CASE_INSENSITIVE)
    }

    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingPhonePermResult: MethodChannel.Result? = null
    private var pendingCompanionResult: MethodChannel.Result? = null
    private var pendingCompanionAddress: String? = null
    private var bleScanner: BluetoothLeScanner? = null
    private var bleScanCallback: ScanCallback? = null
    private var receiverRegistered = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private val runtimeReceiver = ScooterBluetoothReceiver()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableMaxRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        enableMaxRefreshRate()
    }

    private fun enableMaxRefreshRate() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val currentDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    display
                } else {
                    @Suppress("DEPRECATION")
                    windowManager.defaultDisplay
                }
                val maxMode = currentDisplay?.supportedModes?.maxByOrNull { it.refreshRate }
                if (maxMode != null) {
                    val attrs = window.attributes
                    attrs.preferredDisplayModeId = maxMode.modeId
                    attrs.preferredRefreshRate = maxMode.refreshRate
                    window.attributes = attrs
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun bluetoothAdapter(): BluetoothAdapter? {
        val mgr = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return mgr?.adapter
    }

    private fun requiredPermissions(): Array<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_CONNECT,
                Manifest.permission.BLUETOOTH_SCAN
            )
        } else {
            arrayOf(
                Manifest.permission.BLUETOOTH,
                Manifest.permission.BLUETOOTH_ADMIN,
                Manifest.permission.ACCESS_FINE_LOCATION
            )
        }
    }

    private fun hasPermissions(): Boolean {
        return requiredPermissions().all {
            ContextCompat.checkSelfPermission(this, it) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun phonePermissions(): Array<String> = arrayOf(
        Manifest.permission.READ_PHONE_STATE,
        Manifest.permission.READ_CALL_LOG,
        Manifest.permission.READ_CONTACTS
    )

    private fun hasPhonePermissions(): Boolean {
        return phonePermissions().all {
            ContextCompat.checkSelfPermission(this, it) == PackageManager.PERMISSION_GRANTED
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val tvsBleClient = TvsBleHolder.get(this)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    ScooterBluetoothReceiver.eventSink = events
                    registerRuntimeReceiver()
                }

                override fun onCancel(arguments: Any?) {
                    ScooterBluetoothReceiver.eventSink = null
                    stopBleScanInternal()
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, CLUSTER_NOTIF_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    ClusterNotificationRelayService.sink = events
                }

                override fun onCancel(arguments: Any?) {
                    ClusterNotificationRelayService.sink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasBluetoothPermissions" -> result.success(hasPermissions())

                    "requestBluetoothPermissions" -> {
                        if (hasPermissions()) {
                            result.success(true)
                        } else {
                            pendingPermResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                requiredPermissions(),
                                REQ_BT_PERMISSIONS
                            )
                        }
                    }

                    "hasPhonePermissions" -> result.success(hasPhonePermissions())

                    "requestPhonePermissions" -> {
                        if (hasPhonePermissions()) {
                            result.success(true)
                        } else {
                            pendingPhonePermResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                phonePermissions(),
                                REQ_PHONE_PERMISSIONS
                            )
                        }
                    }

                    "isNotificationAccessEnabled" -> {
                        val enabled = Settings.Secure.getString(
                            contentResolver,
                            "enabled_notification_listeners"
                        ) ?: ""
                        result.success(enabled.contains(packageName))
                    }

                    "openNotificationAccessSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(true)
                    }

                    "isBluetoothEnabled" -> {
                        result.success(bluetoothAdapter()?.isEnabled == true)
                    }

                    "openBluetoothSettings" -> {
                        startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                        result.success(true)
                    }

                    "getBondedDevices" -> {
                        if (!hasPermissions()) {
                            result.error("NO_PERMISSION", "Bluetooth permission not granted", null)
                        } else {
                            result.success(readBondedDevices())
                        }
                    }

                    "startBleScan" -> {
                        if (!hasPermissions()) {
                            result.error("NO_PERMISSION", "Bluetooth permission not granted", null)
                        } else {
                            startBleScanInternal()
                            result.success(true)
                        }
                    }

                    "stopBleScan" -> {
                        stopBleScanInternal()
                        result.success(true)
                    }

                    "setTargetScooter" -> {
                        val address = call.argument<String>("address")
                        val name = call.argument<String>("name")
                        val notifyOnConnect = call.argument<Boolean>("notifyOnConnect") ?: true
                        getSharedPreferences(ScooterBluetoothReceiver.PREFS_NAME, Context.MODE_PRIVATE)
                            .edit()
                            .putString(ScooterBluetoothReceiver.KEY_TARGET_ADDRESS, address)
                            .putString(ScooterBluetoothReceiver.KEY_TARGET_NAME, name)
                            .putBoolean(ScooterBluetoothReceiver.KEY_NOTIFY_CONNECT, notifyOnConnect)
                            .apply()
                        result.success(true)
                    }

                    "inspectGattServices" -> {
                        val address = call.argument<String>("address")
                        if (!hasPermissions()) {
                            result.error("NO_PERMISSION", "Bluetooth permission not granted", null)
                        } else if (address.isNullOrBlank()) {
                            result.error("BAD_ARGS", "Device address required", null)
                        } else {
                            inspectGatt(address, result)
                        }
                    }

                    "connectTvsBle" -> {
                        val address = call.argument<String>("address")
                        if (!hasPermissions()) {
                            result.error("NO_PERMISSION", "Bluetooth permission not granted", null)
                        } else if (address.isNullOrBlank()) {
                            result.error("BAD_ARGS", "Device address required", null)
                        } else {
                            tvsBleClient.connect(address, userInitiated = true)
                            result.success(true)
                        }
                    }

                    "disconnectTvsBle" -> {
                        tvsBleClient.disconnect(userInitiated = true)
                        result.success(true)
                    }

                    "sendTvsFrame" -> {
                        val rawBytes = call.argument<List<Int>>("bytes")
                        if (rawBytes == null || rawBytes.isEmpty()) {
                            result.success(false)
                        } else {
                            val arr = rawBytes.map { it.toByte() }.toByteArray()
                            result.success(tvsBleClient.writeFrame(arr))
                        }
                    }

                    "sendMediaCommand" -> {
                        val cmd = call.argument<String>("command") ?: ""
                        handleMediaCommand(cmd)
                        result.success(true)
                    }

                    "getPlaceName" -> {
                        val lat = call.argument<Double>("lat") ?: 0.0
                        val lon = call.argument<Double>("lon") ?: 0.0
                        Thread {
                            val place = try {
                                @Suppress("DEPRECATION")
                                Geocoder(this).getFromLocation(lat, lon, 1)?.firstOrNull()?.let {
                                    it.subLocality ?: it.locality ?: it.featureName
                                }
                            } catch (_: Exception) {
                                null
                            }
                            mainHandler.post { result.success(place) }
                        }.start()
                    }

                    "setBackgroundBleService" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        ScooterBackgroundService.setEnabledPref(this, enabled)
                        if (enabled) {
                            ScooterBackgroundService.start(this)
                        } else {
                            ScooterBackgroundService.stop(this)
                        }
                        result.success(true)
                    }

                    "updateBackgroundStatus" -> {
                        val text = call.argument<String>("text") ?: ""
                        if (ScooterBackgroundService.isEnabledPref(this) && text.isNotEmpty()) {
                            ScooterBackgroundService.updateStatus(this, text)
                        }
                        result.success(true)
                    }

                    "replayActiveNavigation" -> {
                        ClusterNotificationRelayService.replayActiveMapsNotification()
                        result.success(true)
                    }

                    "associateIqubeCompanion" -> {
                        val address = call.argument<String>("address")
                        associateIqubeCompanion(address, result)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun handleMediaCommand(cmd: String) {
        val audio = getSystemService(AudioManager::class.java) ?: return
        fun key(code: Int) {
            audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
            audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
        }
        when (cmd) {
            "play" -> key(KeyEvent.KEYCODE_MEDIA_PLAY)
            "pause" -> key(KeyEvent.KEYCODE_MEDIA_PAUSE)
            "toggle" -> key(KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            "next" -> key(KeyEvent.KEYCODE_MEDIA_NEXT)
            "previous" -> key(KeyEvent.KEYCODE_MEDIA_PREVIOUS)
            "volumeUp" -> audio.adjustStreamVolume(
                AudioManager.STREAM_MUSIC, AudioManager.ADJUST_RAISE, 0
            )
            "volumeDown" -> audio.adjustStreamVolume(
                AudioManager.STREAM_MUSIC, AudioManager.ADJUST_LOWER, 0
            )
            "assistant" -> try {
                startActivity(
                    Intent(Intent.ACTION_VOICE_COMMAND).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (_: Exception) {
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_BT_PERMISSIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingPermResult?.success(granted)
            pendingPermResult = null
        } else if (requestCode == REQ_PHONE_PERMISSIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingPhonePermResult?.success(granted)
            pendingPhonePermResult = null
        }
    }

    private fun registerRuntimeReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_ACL_CONNECTED)
            addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED)
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(runtimeReceiver, filter, RECEIVER_EXPORTED)
        } else {
            registerReceiver(runtimeReceiver, filter)
        }
        receiverRegistered = true
    }

    override fun onDestroy() {
        stopBleScanInternal()
        if (!ScooterBackgroundService.isEnabledPref(this)) {
            TvsBleHolder.get(this).disconnect(userInitiated = false)
        }
        if (receiverRegistered) {
            try {
                unregisterReceiver(runtimeReceiver)
            } catch (_: IllegalArgumentException) {
            }
            receiverRegistered = false
        }
        super.onDestroy()
    }

    @SuppressLint("MissingPermission")
    private fun readBondedDevices(): List<Map<String, Any?>> {
        val adapter = bluetoothAdapter() ?: return emptyList()
        val bonded = adapter.bondedDevices ?: return emptyList()
        return bonded.map { dev ->
            val typeStr = when (dev.type) {
                BluetoothDevice.DEVICE_TYPE_LE -> "BLE"
                BluetoothDevice.DEVICE_TYPE_DUAL -> "Dual (Classic + BLE)"
                BluetoothDevice.DEVICE_TYPE_CLASSIC -> "Classic"
                else -> "Unknown"
            }
            val isConnected = try {
                val method = dev.javaClass.getMethod("isConnected")
                method.invoke(dev) as? Boolean ?: false
            } catch (_: Exception) {
                false
            }
            mapOf(
                "name" to (dev.name ?: "Unnamed Device"),
                "address" to dev.address,
                "type" to typeStr,
                "isConnected" to isConnected
            )
        }.sortedByDescending { it["isConnected"] as Boolean }
    }

    @SuppressLint("MissingPermission")
    private fun startBleScanInternal() {
        stopBleScanInternal()
        val adapter = bluetoothAdapter() ?: return
        if (!adapter.isEnabled) return
        val scanner = adapter.bluetoothLeScanner ?: return
        bleScanner = scanner

        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                val dev = result.device ?: return
                val rawName = dev.name ?: result.scanRecord?.deviceName
                val name = rawName ?: "BLE Device"
                val hasIqubeUuid = result.scanRecord?.serviceUuids?.any {
                    it.uuid == TvsBleClient.SERVICE_UUID
                } == true
                val isIqube = hasIqubeUuid ||
                    (rawName != null && IQUBE_NAME_PATTERN.matcher(rawName).matches())
                mainHandler.post {
                    ScooterBluetoothReceiver.eventSink?.success(
                        mapOf(
                            "type" to "scan_result",
                            "name" to name,
                            "address" to dev.address,
                            "rssi" to result.rssi,
                            "isIqube" to isIqube
                        )
                    )
                }
            }
        }
        bleScanCallback = callback
        scanner.startScan(callback)
    }

    @SuppressLint("MissingPermission")
    private fun stopBleScanInternal() {
        val cb = bleScanCallback
        val sc = bleScanner
        if (cb != null && sc != null) {
            try {
                sc.stopScan(cb)
            } catch (_: Exception) {
            }
        }
        bleScanCallback = null
    }

    @SuppressLint("MissingPermission")
    private fun inspectGatt(address: String, result: MethodChannel.Result) {
        val adapter = bluetoothAdapter()
        val device = try {
            adapter?.getRemoteDevice(address)
        } catch (_: IllegalArgumentException) {
            null
        }
        if (device == null) {
            result.error("NOT_FOUND", "Bluetooth device not found", null)
            return
        }

        var finished = false
        var gattRef: BluetoothGatt? = null

        fun finish(payload: Map<String, Any?>?, errorCode: String? = null, errorMsg: String? = null) {
            if (finished) return
            finished = true
            try {
                gattRef?.disconnect()
                gattRef?.close()
            } catch (_: Exception) {
            }
            mainHandler.post {
                if (errorCode != null) {
                    result.error(errorCode, errorMsg, null)
                } else {
                    result.success(payload)
                }
            }
        }

        mainHandler.postDelayed({
            finish(null, "TIMEOUT", "Timed out inspecting GATT services (device may be Classic-only or out of range)")
        }, 10000)

        val callback = object : BluetoothGattCallback() {
            override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    gatt.discoverServices()
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED && !finished) {
                    finish(null, "DISCONNECTED", "GATT disconnected (status $status)")
                }
            }

            override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    finish(null, "GATT_ERROR", "Service discovery failed ($status)")
                    return
                }
                val batteryChar = gatt.getService(BATTERY_SERVICE_UUID)
                    ?.getCharacteristic(BATTERY_LEVEL_CHAR_UUID)
                if (batteryChar != null) {
                    gatt.readCharacteristic(batteryChar)
                } else {
                    finish(buildGattPayload(gatt, null))
                }
            }

            @Deprecated("Deprecated in API 33")
            override fun onCharacteristicRead(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic,
                status: Int
            ) {
                @Suppress("DEPRECATION")
                val bytes = characteristic.value
                val level = if (status == BluetoothGatt.GATT_SUCCESS && bytes != null && bytes.isNotEmpty()) {
                    bytes[0].toInt() and 0xFF
                } else null
                finish(buildGattPayload(gatt, level))
            }

            override fun onCharacteristicRead(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic,
                value: ByteArray,
                status: Int
            ) {
                val level = if (status == BluetoothGatt.GATT_SUCCESS && value.isNotEmpty()) {
                    value[0].toInt() and 0xFF
                } else null
                finish(buildGattPayload(gatt, level))
            }
        }

        gattRef = device.connectGatt(this, false, callback, BluetoothDevice.TRANSPORT_LE)
    }

    private fun buildGattPayload(gatt: BluetoothGatt, batteryLevel: Int?): Map<String, Any?> {
        val services = gatt.services.map { svc ->
            mapOf(
                "uuid" to svc.uuid.toString(),
                "characteristics" to svc.characteristics.map { it.uuid.toString() }
            )
        }
        return mapOf(
            "batteryLevel" to batteryLevel,
            "services" to services
        )
    }

    @SuppressLint("MissingPermission")
    private fun associateIqubeCompanion(address: String?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.success(false)
            return
        }
        val cdm = getSystemService(CompanionDeviceManager::class.java)
        if (cdm == null) {
            result.success(false)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !address.isNullOrBlank()) {
            val alreadyAssociated = cdm.myAssociations.any {
                it.deviceMacAddress?.toString().equals(address, ignoreCase = true)
            }
            if (alreadyAssociated) {
                val observing = try {
                    cdm.startObservingDevicePresence(address)
                    true
                } catch (_: Exception) {
                    false
                }
                result.success(observing)
                return
            }
        }

        val scanFilter = ScanFilter.Builder().apply {
            if (!address.isNullOrBlank()) {
                setDeviceAddress(address)
            } else {
                setServiceUuid(ParcelUuid(TvsBleClient.SERVICE_UUID))
            }
        }.build()

        val bleFilter = BluetoothLeDeviceFilter.Builder().apply {
            setScanFilter(scanFilter)
            if (address.isNullOrBlank()) {
                setNamePattern(IQUBE_NAME_PATTERN)
            }
        }.build()

        val request = AssociationRequest.Builder()
            .addDeviceFilter(bleFilter)
            .setSingleDevice(!address.isNullOrBlank())
            .build()

        pendingCompanionResult = result
        pendingCompanionAddress = address

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            associateModern(cdm, request, address)
        } else {
            associateLegacy(cdm, request)
        }
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun associateModern(
        cdm: CompanionDeviceManager,
        request: AssociationRequest,
        address: String?
    ) {
        val callback = object : CompanionDeviceManager.Callback() {
            override fun onAssociationPending(intentSender: IntentSender) {
                launchAssociationChooser(intentSender)
            }

            override fun onAssociationCreated(associationInfo: AssociationInfo) {
                val mac = associationInfo.deviceMacAddress?.toString()
                startPresenceObservation(cdm, mac ?: address)
                finishCompanionAssoc(true)
            }

            override fun onFailure(error: CharSequence?) {
                finishCompanionAssoc(false)
            }
        }
        try {
            cdm.associate(request, mainExecutor, callback)
        } catch (_: Exception) {
            finishCompanionAssoc(false)
        }
    }

    private fun associateLegacy(cdm: CompanionDeviceManager, request: AssociationRequest) {
        val callback = object : CompanionDeviceManager.Callback() {
            @Deprecated("Deprecated in API 33")
            override fun onDeviceFound(intentSender: IntentSender) {
                launchAssociationChooser(intentSender)
            }

            override fun onFailure(error: CharSequence?) {
                finishCompanionAssoc(false)
            }
        }
        try {
            @Suppress("DEPRECATION")
            cdm.associate(request, callback, mainHandler)
        } catch (_: Exception) {
            finishCompanionAssoc(false)
        }
    }

    private fun launchAssociationChooser(intentSender: IntentSender) {
        try {
            @Suppress("DEPRECATION")
            startIntentSenderForResult(intentSender, REQ_COMPANION_ASSOC, null, 0, 0, 0)
        } catch (_: Exception) {
            finishCompanionAssoc(false)
        }
    }

    private fun startPresenceObservation(cdm: CompanionDeviceManager, mac: String?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !mac.isNullOrBlank()) {
            try {
                cdm.startObservingDevicePresence(mac)
            } catch (_: Exception) {
            }
        }
    }

    private fun finishCompanionAssoc(success: Boolean) {
        val res = pendingCompanionResult
        pendingCompanionResult = null
        pendingCompanionAddress = null
        res?.success(success)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_COMPANION_ASSOC) {
            if (resultCode == RESULT_OK) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    val info = data?.getParcelableExtra(
                        CompanionDeviceManager.EXTRA_ASSOCIATION,
                        AssociationInfo::class.java
                    )
                    val mac = info?.deviceMacAddress?.toString() ?: pendingCompanionAddress
                    getSystemService(CompanionDeviceManager::class.java)?.let {
                        startPresenceObservation(it, mac)
                    }
                }
                finishCompanionAssoc(true)
            } else {
                finishCompanionAssoc(false)
            }
        }
    }
}

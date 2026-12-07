package com.iqube.iqube_companion

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import java.util.ArrayDeque
import java.util.Calendar
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

object TvsBleHolder {
    @Volatile
    private var instance: TvsBleClient? = null

    fun get(context: Context): TvsBleClient {
        return instance ?: synchronized(this) {
            instance ?: TvsBleClient(context.applicationContext).also { instance = it }
        }
    }
}

/**
 * Active BLE GATT client for the TVS iQube cluster service
 * (5456534d-5647-5341-5342-454e544f5251, notify 5354, write 5352).
 *
 * Uses a strictly serialized GATT operation queue and native exponential-backoff
 * reconnection so background BLE telemetry survives Activity swipe-away.
 */
class TvsBleClient(private val context: Context) {
    companion object {
        val SERVICE_UUID: UUID = UUID.fromString("5456534d-5647-5341-5342-454e544f5251")
        private const val NOTIFY_SHORT = "5354"
        private const val WRITE_SHORT = "5352"
        val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        private const val XOR_KEY = 0xEB
        private const val REQUESTED_MTU = 512
        private const val DISCOVERY_FALLBACK_MS = 2500L
        private const val MAX_DISCOVERY_RETRIES = 3
        private const val OP_TIMEOUT_MS = 2500L
        private const val MAX_QUEUE_SIZE = 24
        private val TVS_HANDSHAKE_KEY = byteArrayOf(
            0x7A, 0xA3.toByte(), 0x20, 0x4D, 0x16, 0x1D, 0xB5.toByte(), 0x25,
            0xF4.toByte(), 0xEB.toByte(), 0x20, 0x4F, 0xBC.toByte(), 0xD7.toByte(), 0x3D, 0xD4.toByte()
        )
    }

    private sealed class GattOp {
        data class WriteDescriptor(
            val gatt: BluetoothGatt,
            val descriptor: BluetoothGattDescriptor,
            val value: ByteArray
        ) : GattOp()

        data class WriteCharacteristic(
            val gatt: BluetoothGatt,
            val characteristic: BluetoothGattCharacteristic,
            val frame: ByteArray,
            val isHeartbeat: Boolean,
            val allowPreReady: Boolean = false
        ) : GattOp()
    }

    private val handler = Handler(Looper.getMainLooper())
    private val opQueue = ArrayDeque<GattOp>()
    private var opInFlight = false

    @Volatile
    private var gatt: BluetoothGatt? = null
    @Volatile
    private var writeChar: BluetoothGattCharacteristic? = null
    private var connectedAddress: String? = null
    private var desiredAddress: String? = null
    @Volatile
    private var isConnected = false
    private var userDisconnected = false
    private var discoveryStarted = false
    private var discoveryAttempts = 0
    private var reconnectAttempts = 0
    private var lastNotifBattery: Int? = null
    private var lastNotifDte: Double? = null
    private var wakeLock: PowerManager.WakeLock? = null

    private val discoveryFallbackRunnable = Runnable {
        val current = gatt ?: return@Runnable
        startDiscovery(current)
    }

    private val discoveryRetryRunnable = Runnable {
        val current = gatt ?: return@Runnable
        startDiscovery(current)
    }

    private val opTimeoutRunnable = Runnable {
        opInFlight = false
        drainQueue()
    }

    private val reconnectRunnable = Runnable {
        reconnectIfDesired()
    }

    private val heartbeatRunnable = object : Runnable {
        override fun run() {
            if (!isConnected) return
            enqueueFrame(buildTimeHeartbeatFrame(), isHeartbeat = true)
            handler.postDelayed(this, 2000L)
        }
    }

    private fun adapter(): BluetoothAdapter? {
        val mgr = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return mgr?.adapter
    }

    private fun emit(event: Map<String, Any?>) {
        handler.post {
            ScooterBluetoothReceiver.eventSink?.success(event)
        }
    }

    private fun savedTargetAddress(): String? {
        return context
            .getSharedPreferences(ScooterBluetoothReceiver.PREFS_NAME, Context.MODE_PRIVATE)
            .getString(ScooterBluetoothReceiver.KEY_TARGET_ADDRESS, null)
            ?.takeIf { it.isNotBlank() }
    }

    fun connect(address: String, userInitiated: Boolean = true) {
        handler.post {
            connectInternal(address, userInitiated)
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectInternal(address: String, userInitiated: Boolean) {
        desiredAddress = address
        if (userInitiated) {
            userDisconnected = false
            reconnectAttempts = 0
        }
        if (userDisconnected) return
        if (connectedAddress.equals(address, ignoreCase = true) && gatt != null) {
            return
        }

        val btAdapter = adapter()
        if (btAdapter == null || !btAdapter.isEnabled) {
            updateBgWaiting("Waiting for Bluetooth...")
            return
        }

        closeCurrentGatt(emitDisconnect = false)

        val device = try {
            btAdapter.getRemoteDevice(address)
        } catch (_: IllegalArgumentException) {
            null
        }
        if (device == null) {
            emit(
                mapOf(
                    "type" to "ble_link",
                    "state" to "disconnected",
                    "address" to address,
                    "error" to "Invalid Bluetooth address"
                )
            )
            return
        }

        connectedAddress = address
        emit(
            mapOf(
                "type" to "ble_link",
                "state" to "connecting",
                "address" to address
            )
        )
        updateBgWaiting("Connecting to TVS iQube...")
        gatt = device.connectGatt(context, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
    }

    fun disconnect(userInitiated: Boolean = true) {
        handler.post {
            if (userInitiated) {
                userDisconnected = true
                reconnectAttempts = 0
            }
            handler.removeCallbacks(reconnectRunnable)
            closeCurrentGatt(emitDisconnect = true)
            if (userInitiated) {
                updateBgWaiting("Disconnected by user")
            }
        }
    }

    fun reconnectIfDesired() {
        handler.post {
            if (userDisconnected) return@post
            val target = desiredAddress ?: savedTargetAddress() ?: return@post
            connectInternal(target, userInitiated = false)
        }
    }

    fun onBluetoothStateChanged(enabled: Boolean) {
        handler.post {
            if (!enabled) {
                handler.removeCallbacks(reconnectRunnable)
                closeCurrentGatt(emitDisconnect = true)
                updateBgWaiting("Bluetooth turned off")
            } else {
                reconnectAttempts = 0
                reconnectIfDesired()
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun closeCurrentGatt(emitDisconnect: Boolean) {
        handler.removeCallbacks(heartbeatRunnable)
        handler.removeCallbacks(opTimeoutRunnable)
        handler.removeCallbacks(discoveryFallbackRunnable)
        handler.removeCallbacks(discoveryRetryRunnable)
        opQueue.clear()
        opInFlight = false
        discoveryStarted = false
        discoveryAttempts = 0
        isConnected = false
        releaseWakeLock()
        lastNotifBattery = null
        lastNotifDte = null
        val addr = connectedAddress
        connectedAddress = null
        writeChar = null
        try {
            gatt?.disconnect()
            gatt?.close()
        } catch (_: Exception) {
        }
        gatt = null
        if (emitDisconnect && addr != null) {
            emit(
                mapOf(
                    "type" to "ble_link",
                    "state" to "disconnected",
                    "address" to addr
                )
            )
        }
    }

    fun writeFrame(frame: ByteArray): Boolean {
        if (!isConnected || gatt == null || writeChar == null) {
            return false
        }
        handler.post {
            enqueueFrame(frame, isHeartbeat = false)
        }
        return true
    }

    private fun enqueueFrame(frame: ByteArray, isHeartbeat: Boolean) {
        val g = gatt ?: return
        val ch = writeChar ?: return
        if (!isConnected) return

        if (isHeartbeat) {
            // Coalesce stale heartbeats so nav/call/music frames never stall behind heartbeats.
            val iter = opQueue.iterator()
            while (iter.hasNext()) {
                val item = iter.next()
                if (item is GattOp.WriteCharacteristic && item.isHeartbeat) {
                    iter.remove()
                }
            }
        } else if (opQueue.size >= MAX_QUEUE_SIZE) {
            opQueue.pollFirst()
        }

        opQueue.addLast(GattOp.WriteCharacteristic(g, ch, frame, isHeartbeat))
        drainQueue()
    }

    @SuppressLint("MissingPermission")
    private fun drainQueue() {
        if (opInFlight) return
        val next = opQueue.pollFirst() ?: return

        val dispatched = when (next) {
            is GattOp.WriteDescriptor -> {
                if (gatt !== next.gatt) {
                    false
                } else {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            next.gatt.writeDescriptor(next.descriptor, next.value) ==
                                BluetoothStatusCodes.SUCCESS
                        } else {
                            @Suppress("DEPRECATION")
                            next.descriptor.value = next.value
                            @Suppress("DEPRECATION")
                            next.gatt.writeDescriptor(next.descriptor)
                        }
                    } catch (_: Exception) {
                        false
                    }
                }
            }

            is GattOp.WriteCharacteristic -> {
                val ready = isConnected || next.allowPreReady
                if (gatt !== next.gatt || writeChar !== next.characteristic || !ready) {
                    false
                } else {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            next.gatt.writeCharacteristic(
                                next.characteristic,
                                next.frame,
                                BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                            ) == BluetoothStatusCodes.SUCCESS
                        } else {
                            @Suppress("DEPRECATION")
                            next.characteristic.value = next.frame
                            @Suppress("DEPRECATION")
                            next.characteristic.writeType =
                                BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                            @Suppress("DEPRECATION")
                            next.gatt.writeCharacteristic(next.characteristic)
                        }
                    } catch (_: Exception) {
                        false
                    }
                }
            }
        }

        if (dispatched) {
            opInFlight = true
            handler.removeCallbacks(opTimeoutRunnable)
            handler.postDelayed(opTimeoutRunnable, OP_TIMEOUT_MS)
        } else {
            handler.post { drainQueue() }
        }
    }

    private fun scheduleNativeReconnect() {
        handler.removeCallbacks(reconnectRunnable)
        if (userDisconnected) return
        val target = desiredAddress ?: savedTargetAddress() ?: return
        desiredAddress = target
        val btAdapter = adapter()
        if (btAdapter == null || !btAdapter.isEnabled) return

        reconnectAttempts++
        val delayMs = when {
            reconnectAttempts <= 2 -> 8000L
            reconnectAttempts <= 4 -> 15000L
            reconnectAttempts <= 6 -> 30000L
            else -> 60000L
        }
        updateBgWaiting("Waiting for TVS iQube...")
        handler.postDelayed(reconnectRunnable, delayMs)
    }

    private fun updateBgWaiting(text: String) {
        if (ScooterBackgroundService.isEnabledPref(context)) {
            ScooterBackgroundService.updateStatus(context, text)
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        @SuppressLint("MissingPermission")
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            if (g !== gatt) {
                try {
                    g.close()
                } catch (_: Exception) {
                }
                return
            }
            val addr = g.device?.address ?: connectedAddress
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    handler.post {
                        emit(
                            mapOf(
                                "type" to "ble_link",
                                "state" to "disconnected",
                                "address" to addr,
                                "status" to status,
                                "error" to "GATT connect failed ($status)"
                            )
                        )
                        closeCurrentGatt(emitDisconnect = false)
                        if (!userDisconnected) {
                            scheduleNativeReconnect()
                        }
                    }
                    return
                }
                handler.post {
                    if (gatt !== g) return@post
                    discoveryStarted = false
                    discoveryAttempts = 0
                    val mtuRequested = try {
                        g.requestMtu(REQUESTED_MTU)
                    } catch (_: Exception) {
                        false
                    }
                    if (mtuRequested) {
                        handler.removeCallbacks(discoveryFallbackRunnable)
                        handler.postDelayed(discoveryFallbackRunnable, DISCOVERY_FALLBACK_MS)
                    } else {
                        startDiscovery(g)
                    }
                }
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                handler.post {
                    if (gatt !== g) {
                        try {
                            g.close()
                        } catch (_: Exception) {
                        }
                        return@post
                    }
                    closeCurrentGatt(emitDisconnect = false)
                    emit(
                        mapOf(
                            "type" to "ble_link",
                            "state" to "disconnected",
                            "address" to addr,
                            "status" to status
                        )
                    )
                    if (!userDisconnected) {
                        scheduleNativeReconnect()
                    }
                }
            }
        }

        @SuppressLint("MissingPermission")
        override fun onMtuChanged(g: BluetoothGatt, mtu: Int, status: Int) {
            handler.post {
                if (g !== gatt) return@post
                startDiscovery(g)
            }
        }

        @SuppressLint("MissingPermission")
        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            if (g !== gatt) return
            val addr = g.device?.address ?: connectedAddress
            if (status != BluetoothGatt.GATT_SUCCESS) {
                emit(
                    mapOf(
                        "type" to "ble_link",
                        "state" to "disconnected",
                        "address" to addr,
                        "error" to "Service discovery failed ($status)"
                    )
                )
                handler.post {
                    closeCurrentGatt(emitDisconnect = false)
                    scheduleNativeReconnect()
                }
                return
            }

            val svc = resolveIqubeService(g)
            if (svc == null) {
                emit(
                    mapOf(
                        "type" to "ble_link",
                        "state" to "disconnected",
                        "address" to addr,
                        "error" to "TVS iQube telemetry service missing on this device"
                    )
                )
                handler.post {
                    closeCurrentGatt(emitDisconnect = false)
                    scheduleNativeReconnect()
                }
                return
            }

            val (notifyCh, writeCh) = findIqubeCharacteristics(svc)
            if (notifyCh == null || writeCh == null) {
                emit(
                    mapOf(
                        "type" to "ble_link",
                        "state" to "disconnected",
                        "address" to addr,
                        "error" to "TVS iQube notify/write characteristics missing"
                    )
                )
                handler.post {
                    closeCurrentGatt(emitDisconnect = false)
                    scheduleNativeReconnect()
                }
                return
            }

            handler.post {
                if (gatt !== g) return@post
                writeChar = writeCh
                g.setCharacteristicNotification(notifyCh, true)
                val cccd = notifyCh.getDescriptor(CCCD_UUID)
                if (cccd != null) {
                    opQueue.addLast(
                        GattOp.WriteDescriptor(
                            g,
                            cccd,
                            BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                        )
                    )
                    drainQueue()
                } else {
                    onReadyToStream(addr)
                }
            }
        }

        override fun onDescriptorWrite(
            g: BluetoothGatt,
            descriptor: BluetoothGattDescriptor,
            status: Int
        ) {
            handler.post {
                if (g !== gatt) return@post
                handler.removeCallbacks(opTimeoutRunnable)
                opInFlight = false
                val addr = g.device?.address ?: connectedAddress
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    onReadyToStream(addr)
                    drainQueue()
                } else {
                    emit(
                        mapOf(
                            "type" to "ble_link",
                            "state" to "disconnected",
                            "address" to addr,
                            "error" to "Failed to subscribe to telemetry ($status)"
                        )
                    )
                    closeCurrentGatt(emitDisconnect = false)
                    scheduleNativeReconnect()
                }
            }
        }

        override fun onCharacteristicWrite(
            g: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {
            handler.post {
                if (g !== gatt) return@post
                handler.removeCallbacks(opTimeoutRunnable)
                opInFlight = false
                drainQueue()
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicChanged(
            g: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            if (g !== gatt) return
            @Suppress("DEPRECATION")
            val bytes = characteristic.value ?: return
            emitFrame(g.device?.address, bytes)
        }

        override fun onCharacteristicChanged(
            g: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray
        ) {
            if (g !== gatt) return
            emitFrame(g.device?.address, value)
        }
    }

    @SuppressLint("MissingPermission")
    private fun startDiscovery(g: BluetoothGatt) {
        if (gatt !== g || discoveryStarted) return
        discoveryStarted = true
        handler.removeCallbacks(discoveryFallbackRunnable)
        handler.removeCallbacks(discoveryRetryRunnable)
        val ok = try {
            g.discoverServices()
        } catch (_: Exception) {
            false
        }
        if (!ok) {
            discoveryStarted = false
            if (discoveryAttempts++ < MAX_DISCOVERY_RETRIES) {
                handler.postDelayed(discoveryRetryRunnable, 500L * discoveryAttempts)
            } else {
                emit(
                    mapOf(
                        "type" to "ble_link",
                        "state" to "disconnected",
                        "address" to (g.device?.address ?: connectedAddress),
                        "error" to "Service discovery did not start"
                    )
                )
                closeCurrentGatt(emitDisconnect = false)
                scheduleNativeReconnect()
            }
        }
    }

    /**
     * Resolve TVS iQube SmartXonnect GATT service:
     * 1. Exact primary SmartXonnect UUID (`5456534d-...`): require both 5352 & 5354 (fail hard if partial).
     * 2. Fallback only when the primary UUID is absent (e.g. U388/newer EV cluster revisions)
     *    to a service exposing both `5352` and `5354`.
     */
    private fun resolveIqubeService(g: BluetoothGatt): android.bluetooth.BluetoothGattService? {
        val exact = g.getService(SERVICE_UUID)
        if (exact != null) {
            val (notifyCh, writeCh) = findIqubeCharacteristics(exact)
            return if (notifyCh != null && writeCh != null) exact else null
        }
        return g.services?.firstOrNull { svc ->
            val (notifyCh, writeCh) = findIqubeCharacteristics(svc)
            notifyCh != null && writeCh != null
        }
    }

    private fun findIqubeCharacteristics(
        svc: android.bluetooth.BluetoothGattService
    ): Pair<BluetoothGattCharacteristic?, BluetoothGattCharacteristic?> {
        var notifyCh: BluetoothGattCharacteristic? = null
        var writeCh: BluetoothGattCharacteristic? = null
        for (c in svc.characteristics) {
            val u = c.uuid.toString().lowercase()
            if (u == NOTIFY_SHORT || u.startsWith("0000$NOTIFY_SHORT")) {
                notifyCh = c
            }
            if (u == WRITE_SHORT || u.startsWith("0000$WRITE_SHORT")) {
                writeCh = c
            }
        }
        return Pair(notifyCh, writeCh)
    }

    private fun acquireWakeLock() {
        val pm = context.getSystemService(PowerManager::class.java) ?: return
        val wl = wakeLock ?: pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "iqube:ble_link").apply {
            setReferenceCounted(false)
        }.also { wakeLock = it }
        if (!wl.isHeld) {
            try {
                wl.acquire(4L * 60L * 60L * 1000L) // 4h safety cap
            } catch (_: Exception) {
            }
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {
        }
    }

    private fun onReadyToStream(address: String?) {
        isConnected = true
        reconnectAttempts = 0
        acquireWakeLock()
        handler.removeCallbacks(reconnectRunnable)
        emit(
            mapOf(
                "type" to "ble_link",
                "state" to "connected",
                "address" to address
            )
        )
        updateBgWaiting("Connected to TVS iQube")
        enqueueFrame(buildHelloFrame(), isHeartbeat = false)
        handler.removeCallbacks(heartbeatRunnable)
        handler.postDelayed(heartbeatRunnable, 500L)
    }

    private fun emitFrame(address: String?, bytes: ByteArray) {
        maybeRespondToChallenge(bytes)
        updateNativeNotificationFromFrame(bytes)
        val list = bytes.map { it.toInt() and 0xFF }
        emit(
            mapOf(
                "type" to "ble_frame",
                "address" to address,
                "bytes" to list
            )
        )
    }

    /**
     * Answers SmartXonnect/U388 cluster challenge frames (`0x9B 0xF2` or `0x9A 0xF2`)
     * with the expected `0x9A 0xF1` AES-128-CTR response.
     */
    private fun maybeRespondToChallenge(bytes: ByteArray) {
        if (bytes.size < 18) return
        val start = bytes[0].toInt() and 0xFF
        val dataId = bytes[1].toInt() and 0xFF
        if ((start != 0x9B && start != 0x9A) || dataId != 0xF2) return
        val iv = bytes.copyOfRange(2, 18)
        val encrypted = try {
            val cipher = Cipher.getInstance("AES/CTR/NoPadding")
            cipher.init(
                Cipher.ENCRYPT_MODE,
                SecretKeySpec(TVS_HANDSHAKE_KEY, "AES"),
                IvParameterSpec(iv)
            )
            cipher.doFinal(iv)
        } catch (_: Exception) {
            return
        }
        val response = ByteArray(20)
        response[0] = 0x9A.toByte()
        response[1] = 0xF1.toByte()
        encrypted.copyInto(response, destinationOffset = 2)
        response[19] = 0xFF.toByte()

        handler.post {
            val g = gatt ?: return@post
            val ch = writeChar ?: return@post
            opQueue.addFirst(
                GattOp.WriteCharacteristic(
                    gatt = g,
                    characteristic = ch,
                    frame = response,
                    isHeartbeat = false,
                    allowPreReady = true
                )
            )
            drainQueue()
        }
    }

    private fun updateNativeNotificationFromFrame(bytes: ByteArray) {
        if (!ScooterBackgroundService.isEnabledPref(context)) return
        if (bytes.size < 4) return
        val start = bytes[0].toInt() and 0xFF
        if (start != 0x5A && start != 0x5B) return
        val dataId = bytes[1].toInt() and 0xFF

        var nextSoc = lastNotifBattery
        var nextDte = lastNotifDte

        if (dataId == 0x13 && bytes.size >= 5) {
            val soc = bytes[2].toInt() and 0xFF
            if (soc in 0..100) nextSoc = soc
            val dte = (((bytes[3].toInt() and 0xFF) shl 8) or (bytes[4].toInt() and 0xFF)) / 10.0
            if (dte in 0.0..300.0) nextDte = dte
        } else if (dataId == 0x11 && bytes.size >= 7) {
            val soc = bytes[6].toInt() and 0xFF
            if (soc in 0..100) nextSoc = soc
        } else {
            return
        }

        if (nextSoc == lastNotifBattery && nextDte == lastNotifDte) return
        lastNotifBattery = nextSoc
        lastNotifDte = nextDte
        val socVal = nextSoc ?: return
        val status = if (nextDte != null) {
            "Connected · $socVal% · DTE ${nextDte.toInt()} km"
        } else {
            "Connected · $socVal%"
        }
        ScooterBackgroundService.updateStatus(context, status)
    }

    private fun buildPhoneFrame(dataId: Int, payload: IntArray, startByte: Int = 0x5B): ByteArray {
        val out = ByteArray(20)
        out[0] = startByte.toByte()
        out[1] = dataId.toByte()
        for (i in 0 until 17) {
            val b = if (i < payload.size) payload[i] else 0
            out[2 + i] = (b xor XOR_KEY).toByte()
        }
        out[19] = 0xFF.toByte()
        return out
    }

    private fun buildHelloFrame(): ByteArray {
        val payload = IntArray(17)
        val hdr = intArrayOf(0x04, 0x00, 0x7F, 0x00, 0x00, 0x10, 0x05)
        for (i in hdr.indices) payload[i] = hdr[i]
        val text = "Test"
        for (i in text.indices) payload[7 + i] = text[i].code
        payload[16] = 0x1A
        return buildPhoneFrame(0x53, payload, startByte = 0x5A)
    }

    private fun buildTimeHeartbeatFrame(): ByteArray {
        val cal = Calendar.getInstance()
        val hour24 = cal.get(Calendar.HOUR_OF_DAY)
        val pm = hour24 >= 12
        val hour12 = if (hour24 % 12 == 0) 12 else hour24 % 12
        val min = cal.get(Calendar.MINUTE)
        val sec = cal.get(Calendar.SECOND)
        val payload = if (pm) {
            intArrayOf(0x43, 0x78, 0x00, 0x02, hour12, min, sec, 0x01, 0x10, 0x04)
        } else {
            intArrayOf(0x30, 0x78, 0x00, 0x02, hour12, min, sec, 0x00, 0x00, 0x05)
        }
        return buildPhoneFrame(0x4A, payload, startByte = 0x5B)
    }
}

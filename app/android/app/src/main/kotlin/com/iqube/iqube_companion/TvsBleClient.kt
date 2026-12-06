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
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.util.Calendar
import java.util.UUID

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
 */
class TvsBleClient(private val context: Context) {
    companion object {
        val SERVICE_UUID: UUID = UUID.fromString("5456534d-5647-5341-5342-454e544f5251")
        private const val NOTIFY_SHORT = "5354"
        private const val WRITE_SHORT = "5352"
        val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        private const val XOR_KEY = 0xEB
    }

    private val handler = Handler(Looper.getMainLooper())
    private var gatt: BluetoothGatt? = null
    private var writeChar: BluetoothGattCharacteristic? = null
    private var connectedAddress: String? = null
    private var isConnected = false

    private val heartbeatRunnable = object : Runnable {
        override fun run() {
            if (!isConnected) return
            writeFrame(buildTimeHeartbeatFrame())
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

    @SuppressLint("MissingPermission")
    fun connect(address: String) {
        if (connectedAddress.equals(address, ignoreCase = true) && gatt != null) {
            return
        }
        disconnect(userInitiated = false)
        val device = try {
            adapter()?.getRemoteDevice(address)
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
        gatt = device.connectGatt(context, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
    }

    @SuppressLint("MissingPermission")
    fun disconnect(userInitiated: Boolean = true) {
        handler.removeCallbacks(heartbeatRunnable)
        isConnected = false
        val addr = connectedAddress
        connectedAddress = null
        writeChar = null
        try {
            gatt?.disconnect()
            gatt?.close()
        } catch (_: Exception) {
        }
        gatt = null
        if (addr != null) {
            emit(
                mapOf(
                    "type" to "ble_link",
                    "state" to "disconnected",
                    "address" to addr
                )
            )
            if (ScooterBackgroundService.isEnabledPref(context)) {
                ScooterBackgroundService.updateStatus(context, "Waiting for TVS iQube...")
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun writeFrame(frame: ByteArray): Boolean {
        val g = gatt ?: return false
        val ch = writeChar ?: return false
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                g.writeCharacteristic(
                    ch,
                    frame,
                    BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                ) == BluetoothGatt.GATT_SUCCESS
            } else {
                @Suppress("DEPRECATION")
                ch.value = frame
                @Suppress("DEPRECATION")
                ch.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                @Suppress("DEPRECATION")
                g.writeCharacteristic(ch)
            }
        } catch (_: Exception) {
            false
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        @SuppressLint("MissingPermission")
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            val addr = g.device?.address ?: connectedAddress
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                handler.postDelayed({
                    try {
                        g.discoverServices()
                    } catch (_: Exception) {
                    }
                }, 250L)
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                handler.removeCallbacks(heartbeatRunnable)
                isConnected = false
                writeChar = null
                try {
                    g.close()
                } catch (_: Exception) {
                }
                if (gatt === g) {
                    gatt = null
                    connectedAddress = null
                }
                emit(
                    mapOf(
                        "type" to "ble_link",
                        "state" to "disconnected",
                        "address" to addr,
                        "status" to status
                    )
                )
            }
        }

        @SuppressLint("MissingPermission")
        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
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
                disconnect(userInitiated = false)
                return
            }

            val svc = g.getService(SERVICE_UUID)
            if (svc == null) {
                emit(
                    mapOf(
                        "type" to "ble_link",
                        "state" to "disconnected",
                        "address" to addr,
                        "error" to "TVS telemetry service missing on this device"
                    )
                )
                disconnect(userInitiated = false)
                return
            }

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

            if (notifyCh == null || writeCh == null) {
                emit(
                    mapOf(
                        "type" to "ble_link",
                        "state" to "disconnected",
                        "address" to addr,
                        "error" to "TVS notify/write characteristics missing"
                    )
                )
                disconnect(userInitiated = false)
                return
            }

            writeChar = writeCh
            g.setCharacteristicNotification(notifyCh, true)
            val cccd = notifyCh.getDescriptor(CCCD_UUID)
            if (cccd != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    g.writeDescriptor(cccd, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                } else {
                    @Suppress("DEPRECATION")
                    cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    @Suppress("DEPRECATION")
                    g.writeDescriptor(cccd)
                }
            } else {
                onReadyToStream(addr)
            }
        }

        override fun onDescriptorWrite(
            g: BluetoothGatt,
            descriptor: BluetoothGattDescriptor,
            status: Int
        ) {
            val addr = g.device?.address ?: connectedAddress
            if (status == BluetoothGatt.GATT_SUCCESS) {
                onReadyToStream(addr)
            } else {
                emit(
                    mapOf(
                        "type" to "ble_link",
                        "state" to "disconnected",
                        "address" to addr,
                        "error" to "Failed to subscribe to telemetry ($status)"
                    )
                )
                disconnect(userInitiated = false)
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicChanged(
            g: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            @Suppress("DEPRECATION")
            val bytes = characteristic.value ?: return
            emitFrame(g.device?.address, bytes)
        }

        override fun onCharacteristicChanged(
            g: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray
        ) {
            emitFrame(g.device?.address, value)
        }
    }

    private fun onReadyToStream(address: String?) {
        isConnected = true
        emit(
            mapOf(
                "type" to "ble_link",
                "state" to "connected",
                "address" to address
            )
        )
        if (ScooterBackgroundService.isEnabledPref(context)) {
            ScooterBackgroundService.updateStatus(context, "Connected to TVS iQube")
        }
        writeFrame(buildHelloFrame())
        handler.removeCallbacks(heartbeatRunnable)
        handler.postDelayed(heartbeatRunnable, 500L)
    }

    private fun emitFrame(address: String?, bytes: ByteArray) {
        val list = bytes.map { it.toInt() and 0xFF }
        emit(
            mapOf(
                "type" to "ble_frame",
                "address" to address,
                "bytes" to list
            )
        )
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

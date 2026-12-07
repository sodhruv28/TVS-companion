package com.iqube.iqube_companion

import android.app.Notification
import android.content.ComponentName
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import io.flutter.plugin.common.EventChannel

class ClusterNotificationRelayService : NotificationListenerService() {

    companion object {
        @Volatile
        var sink: EventChannel.EventSink? = null
        @Volatile
        private var instance: ClusterNotificationRelayService? = null
        private val main = Handler(Looper.getMainLooper())
        private val mapsPackages = setOf(
            "com.google.android.apps.maps",
            "com.google.android.apps.navlite"
        )

        fun post(event: Map<String, Any?>) {
            main.post { sink?.success(event) }
        }

        fun replayActiveMapsNotification() {
            val svc = instance ?: return
            main.post {
                try {
                    val active = svc.activeNotifications ?: return@post
                    for (sbn in active) {
                        if (sbn.packageName in mapsPackages &&
                            (sbn.notification.flags and Notification.FLAG_ONGOING_EVENT) != 0
                        ) {
                            svc.onNotificationPosted(sbn)
                        }
                    }
                } catch (_: Exception) {
                }
            }
        }
    }

    private var sessions: MediaSessionManager? = null
    private var controller: MediaController? = null
    private var lastSong: Map<String, Any?>? = null

    private val sessionsChanged =
        MediaSessionManager.OnActiveSessionsChangedListener { follow(it) }

    private val mediaCallback = object : MediaController.Callback() {
        override fun onMetadataChanged(metadata: MediaMetadata?) = postSong()
        override fun onPlaybackStateChanged(state: PlaybackState?) = postSong()
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onListenerConnected() {
        try {
            val mgr = getSystemService(MediaSessionManager::class.java) ?: return
            val me = ComponentName(this, ClusterNotificationRelayService::class.java)
            mgr.addOnActiveSessionsChangedListener(sessionsChanged, me)
            sessions = mgr
            follow(mgr.getActiveSessions(me))
        } catch (_: SecurityException) {
        }
    }

    override fun onListenerDisconnected() {
        try {
            sessions?.removeOnActiveSessionsChangedListener(sessionsChanged)
        } catch (_: Exception) {
        }
        controller?.unregisterCallback(mediaCallback)
        controller = null
    }

    private fun follow(active: List<MediaController>?) {
        val next = active?.firstOrNull {
            it.playbackState?.state == PlaybackState.STATE_PLAYING
        } ?: active?.firstOrNull()
        if (next?.sessionToken == controller?.sessionToken) return
        controller?.unregisterCallback(mediaCallback)
        controller = next
        next?.registerCallback(mediaCallback, main)
        postSong()
    }

    private fun postSong() {
        val c = controller
        val meta = c?.metadata
        val song = mapOf(
            "package" to "media",
            "category" to "media",
            "app" to (c?.packageName ?: ""),
            "title" to (meta?.getString(MediaMetadata.METADATA_KEY_TITLE) ?: ""),
            "text" to (meta?.getString(MediaMetadata.METADATA_KEY_ARTIST) ?: ""),
            "playing" to (c?.playbackState?.state == PlaybackState.STATE_PLAYING),
        )
        if (song == lastSong) return
        lastSong = song
        post(song)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val n = sbn.notification ?: return
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val extras = n.extras ?: return
        val extraMap = mutableMapOf<String, String>()
        for (k in extras.keySet()) {
            @Suppress("DEPRECATION")
            val v = extras.get(k)
            if (v is CharSequence) {
                extraMap[k] = v.toString()
            }
        }
        val arrowHint = if (sbn.packageName in mapsPackages) {
            NavArrowClassifier.classify(this, n.getLargeIcon())
        } else null
        post(
            mapOf(
                "package" to sbn.packageName,
                "title" to (extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""),
                "text" to (extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: ""),
                "subText" to (extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString() ?: ""),
                "category" to (n.category ?: ""),
                "extras" to extraMap,
                "when" to n.`when`,
                "countDown" to extras.getBoolean(Notification.EXTRA_CHRONOMETER_COUNT_DOWN),
                "arrowHint" to (arrowHint ?: ""),
            )
        )
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        if (sbn.notification.flags and Notification.FLAG_ONGOING_EVENT == 0) return
        post(mapOf("package" to sbn.packageName, "category" to "removed"))
    }
}

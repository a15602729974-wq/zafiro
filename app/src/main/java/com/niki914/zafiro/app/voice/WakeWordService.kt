package com.niki914.zafiro.app.voice

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.IBinder
import com.niki914.zafiro.app.MainActivity
import kotlin.concurrent.thread

/**
 * 常驻唤醒：前台服务 + 麦克风，Vosk 离线检测「大肥鱼」。
 * 听到唤醒词 → 提示音 → 录下一句 → 投递给聊天页并拉到前台。
 */
class WakeWordService : Service() {

    @Volatile
    private var running = false
    private var worker: Thread? = null
    private var tone: ToneGenerator? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        runCatching { createChannel() }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopListening()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        startAsForeground()
        startListening()
        return START_STICKY
    }

    override fun onDestroy() {
        stopListening()
        super.onDestroy()
    }

    private fun startListening() {
        if (running) return
        running = true
        worker = thread(name = "zafiro-wake-word") {
            while (running) {
                try {
                    VoskEngine.listen(
                        context = this,
                        shouldStop = { !running },
                        onWake = {
                            chime()
                            updateNotification("在听，请说…")
                        },
                        onCommand = { text -> deliver(text) },
                    )
                } catch (t: Throwable) {
                    if (!running) break
                    runCatching { updateNotification("麦克风被占用，稍后重试…") }
                    runCatching { Thread.sleep(2000L) }
                }
            }
        }
    }

    private fun stopListening() {
        running = false
        worker?.interrupt()
        worker = null
        runCatching { tone?.release() }
        tone = null
    }

    private fun deliver(text: String) {
        VoiceWakeBridge.offer(text)
        updateNotification("收到：" + text.take(16))
        chime()
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        }
        runCatching { startActivity(intent) }
    }

    private fun chime() {
        runCatching {
            val generator = tone ?: ToneGenerator(AudioManager.STREAM_MUSIC, 55).also { tone = it }
            generator.startTone(ToneGenerator.TONE_PROP_ACK, 120)
        }
    }

    private fun createChannel() {
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            CHANNEL_ID,
            "语音唤醒",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "常驻聆听唤醒词「大肥鱼」"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(text: String): Notification {
        val open = PendingIntent.getActivity(
            this,
            1,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this,
            2,
            Intent(this, WakeWordService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stopIcon = Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel)
        return Notification.Builder(this, CHANNEL_ID)
            .setContentTitle("Zafiro 常驻聆听")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(stopIcon, "停止", stop).build())
            .build()
    }

    private fun startAsForeground() {
        val notification = buildNotification("喊「大肥鱼」叫我")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun updateNotification(text: String) {
        runCatching {
            getSystemService(NotificationManager::class.java).notify(NOTIF_ID, buildNotification(text))
        }
    }

    companion object {
        const val ACTION_STOP = "com.niki914.zafiro.app.voice.ACTION_STOP"
        private const val CHANNEL_ID = "zafiro_wake_word"
        private const val NOTIF_ID = 4711
    }
}

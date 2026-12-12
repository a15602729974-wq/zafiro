package com.niki914.zafiro.app.voice

import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipInputStream

/**
 * 离线 Vosk 引擎：既给常驻唤醒用，也给手动语音输入用。
 * 模型来自 assets/model-cn.zip，首次解压到 filesDir/model-cn。
 */
internal object VoskEngine {
    const val SAMPLE_RATE = 16000
    private const val COMMAND_TIMEOUT_MS = 10000L
    // 单个 recognizer 最长存活时间，防止 Vosk 内部 lattice 无限增长触发 kaldi 断言崩溃
    private const val SEGMENT_MS = 12000L
    private const val MAX_PARTIAL_CHARS = 48
    // 小模型对「大肥鱼」常识别成：但肥腴 / 大肥猫 / 氮肥 … 所以不按精确词匹配。
    private val WAKE_REGEX =
        Regex("(?:\u5927|\u6253|\u4f46|\u6c2e|\u8fbe|\u54d2)?\u80a5[\u9c7c\u8174\u4e8e\u6109\u4f59\u4e0e\u611a\u745c\u6e1d\u732b]|\u5927\u80a5|\u6c2e\u80a5")

    @Volatile
    private var model: Model? = null

    fun modelOrNull(): Model? = model

    @Synchronized
    fun ensureModel(context: Context): Model {
        model?.let { return it }
        val target = File(context.filesDir, "model-cn")
        if (!File(target, "am/final.mdl").exists()) {
            target.deleteRecursively()
            target.mkdirs()
            context.assets.open("model-cn.zip").use { raw ->
                ZipInputStream(raw.buffered()).use { zis ->
                    var entry = zis.nextEntry
                    while (entry != null) {
                        val name = entry.name.substringAfter('/')
                        if (name.isNotEmpty()) {
                            val out = File(target, name)
                            if (entry.isDirectory) {
                                out.mkdirs()
                            } else {
                                out.parentFile?.mkdirs()
                                FileOutputStream(out).use { fos -> zis.copyTo(fos) }
                            }
                        }
                        zis.closeEntry()
                        entry = zis.nextEntry
                    }
                }
            }
        }
        val loaded = Model(target.absolutePath)
        model = loaded
        return loaded
    }

    private fun openMic(): AudioRecord {
        val min = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        val size = if (min > 0) min * 4 else SAMPLE_RATE * 2
        return AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            size,
        )
    }

    private fun normalize(raw: String): String = raw.replace(" ", "").replace("\u3000", "")

    fun hasWake(text: String): Boolean = WAKE_REGEX.containsMatchIn(normalize(text))

    private fun stripWake(text: String): String = normalize(text).replace(WAKE_REGEX, "").trim()

    /**
     * 阻塞循环：一直听，听到唤醒词回调 [onWake]；随后把下一句话当指令回调 [onCommand]。
     * [shouldStop] 返回 true 时退出并释放麦克风。
     */
    fun listen(
        context: Context,
        shouldStop: () -> Boolean,
        onWake: () -> Unit,
        onCommand: (String) -> Unit,
    ) {
        val m = ensureModel(context)
        val record = openMic()
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            error("microphone unavailable")
        }
        val buffer = ByteArray(3200)
        var recognizer = Recognizer(m, SAMPLE_RATE.toFloat())
        var awake = false
        var deadline = 0L
        // Vosk 小模型长时间连续解码时，内部 lattice 会一直增长，
        // 最终在 OnlineSilenceWeighting::ComputeCurrentTraceback 里触发 kaldi 断言
        // TraceBackBestPath():lattice-incremental-online-decoder.cc:110 Assertion failed (!iter.Done() && oarc != NULL)
        // 进而 SIGABRT 直接杀掉整个进程（表现为「时好时坏、突然就听不见了」）。
        // 对策：把每个 recognizer 的寿命限制在 SEGMENT_MS 内，到点先 finalResult 收尾再重建，
        // 让 lattice 永远长不大。
        var segmentStart = System.currentTimeMillis()
        fun resetRecognizer() {
            runCatching { recognizer.close() }
            recognizer = Recognizer(m, SAMPLE_RATE.toFloat())
            segmentStart = System.currentTimeMillis()
        }
        try {
            record.startRecording()
            while (!shouldStop()) {
                val read = record.read(buffer, 0, buffer.size)
                if (read <= 0) continue
                if (!awake) {
                    runCatching { recognizer.acceptWaveForm(buffer, read) }
                    val partial = runCatching {
                        JSONObject(recognizer.partialResult).optString("partial")
                    }.getOrDefault("")
                    if (hasWake(partial)) {
                        resetRecognizer()
                        awake = true
                        deadline = System.currentTimeMillis() + COMMAND_TIMEOUT_MS
                        onWake()
                    } else {
                        val age = System.currentTimeMillis() - segmentStart
                        // 到点重建；另外 partial 已经堆了一长串还没唤醒说明解码跑飞了，也重建。
                        if (age > SEGMENT_MS || partial.length > MAX_PARTIAL_CHARS) {
                            resetRecognizer()
                        }
                    }
                } else {
                    val done = runCatching { recognizer.acceptWaveForm(buffer, read) }.getOrDefault(false)
                    if (done || System.currentTimeMillis() > deadline) {
                        val raw = if (done) {
                            runCatching { JSONObject(recognizer.result).optString("text") }.getOrDefault("")
                        } else {
                            runCatching { JSONObject(recognizer.finalResult).optString("text") }.getOrDefault("")
                        }
                        runCatching { recognizer.close() }
                        recognizer = Recognizer(m, SAMPLE_RATE.toFloat())
                        awake = false
                        val command = stripWake(raw)
                        if (command.isNotEmpty()) onCommand(command)
                    }
                }
            }
        } finally {
            runCatching { record.stop() }
            runCatching { record.release() }
            runCatching { recognizer.close() }
        }
    }
}

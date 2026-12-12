package com.niki914.zafiro.app.voice

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** 唤醒服务识别到的文字 → 聊天页投递（服务与 UI 同进程，进程内单例即可）。 */
object VoiceWakeBridge {
    private val pendingState = MutableStateFlow<String?>(null)

    val pending: StateFlow<String?> = pendingState

    fun offer(text: String) {
        if (text.isNotBlank()) pendingState.value = text
    }

    fun consume() {
        pendingState.value = null
    }
}

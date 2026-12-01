package dev.openmausbot.android.state

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * 原生 Android 实时语音听写控制器：零第三方依赖，点麦克风说话实时中文转文字填入聊天输入框。
 */
class SpeechDictationController(private val appContext: Context) {
    var isRecording by mutableStateOf(false)
        private set
    var errorMessage by mutableStateOf<String?>(null)

    private var recognizer: SpeechRecognizer? = null

    fun start(existingDraft: String, onTextUpdate: (String) -> Unit) {
        errorMessage = null
        if (!SpeechRecognizer.isRecognitionAvailable(appContext)) {
            errorMessage = "当前系统未启用语音识别服务，请使用系统键盘语音输入"
            return
        }
        stop()

        val prefix = existingDraft.trim()
        val sr = runCatching { SpeechRecognizer.createSpeechRecognizer(appContext) }.getOrNull()
        if (sr == null) {
            errorMessage = "无法初始化语音识别组件"
            return
        }
        recognizer = sr

        sr.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {
                isRecording = true
            }

            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}

            override fun onError(error: Int) {
                isRecording = false
                if (error != SpeechRecognizer.ERROR_CLIENT && error != SpeechRecognizer.ERROR_NO_MATCH) {
                    errorMessage = when (error) {
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "请先授予 OpenMausBot 麦克风权限"
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "语音识别网络超时，请重试"
                        else -> "语音识别已中断，请重试"
                    }
                }
                cleanupRecognizer()
            }

            override fun onResults(results: Bundle?) {
                val spoken = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim().orEmpty()
                if (spoken.isNotEmpty()) {
                    onTextUpdate(if (prefix.isEmpty()) spoken else "$prefix $spoken")
                }
                isRecording = false
                cleanupRecognizer()
            }

            override fun onPartialResults(partialResults: Bundle?) {
                val spoken = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim().orEmpty()
                if (spoken.isNotEmpty()) {
                    onTextUpdate(if (prefix.isEmpty()) spoken else "$prefix $spoken")
                }
            }

            override fun onEvent(eventType: Int, params: Bundle?) {}
        })

        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        }

        runCatching {
            sr.startListening(intent)
            isRecording = true
        }.onFailure {
            errorMessage = "语音输入启动失败：${it.localizedMessage ?: "未知错误"}"
            stop()
        }
    }

    fun stop() {
        isRecording = false
        runCatching { recognizer?.stopListening() }
        cleanupRecognizer()
    }

    fun destroy() {
        stop()
    }

    private fun cleanupRecognizer() {
        runCatching { recognizer?.destroy() }
        recognizer = null
    }
}

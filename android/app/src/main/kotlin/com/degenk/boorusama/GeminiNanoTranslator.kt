package com.degenk.boorusama

import android.graphics.Bitmap
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.GenerateContentRequest
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.ImagePart
import com.google.mlkit.genai.prompt.TextPart
import kotlinx.coroutines.CancellationException
import kotlin.math.max
import kotlin.math.roundToInt

@RequiresApi(Build.VERSION_CODES.O)
class GeminiNanoTranslator {
    data class StatusResult(
        val status: Int,
        val statusName: String,
        val detail: String?,
    )

    @Volatile
    private var model: GenerativeModel? = null

    @Synchronized
    private fun getModel(): GenerativeModel {
        return model ?: Generation.getClient().also { model = it }
    }

    suspend fun checkStatusDetail(): StatusResult {
        val result = try {
            val status = getModel().checkStatus()
            when (status) {
                FeatureStatus.AVAILABLE -> StatusResult(status, "available", null)
                FeatureStatus.DOWNLOADABLE -> StatusResult(status, "downloadable", null)
                FeatureStatus.DOWNLOADING -> StatusResult(status, "downloading", null)
                FeatureStatus.UNAVAILABLE -> StatusResult(
                    status = status,
                    statusName = "unavailable",
                    detail = "AICore reported Gemini Nano UNAVAILABLE (status=$status)",
                )
                else -> StatusResult(
                    status = status,
                    statusName = "unavailable",
                    detail = "Unexpected Gemini Nano status=$status",
                )
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: GenAiException) {
            Log.w(TAG, "Failed to check Gemini Nano status (errorCode=${e.errorCode})", e)
            StatusResult(
                status = FeatureStatus.UNAVAILABLE,
                statusName = "unavailable",
                detail = "GenAiException(code=${e.errorCode}): ${e.message}",
            )
        } catch (e: Exception) {
            Log.w(TAG, "Failed to check Gemini Nano status", e)
            StatusResult(
                status = FeatureStatus.UNAVAILABLE,
                statusName = "unavailable",
                detail = "${e.javaClass.simpleName}: ${e.message}",
            )
        }

        Log.i(TAG, "Gemini Nano status=${result.statusName} detail=${result.detail}")
        return result
    }

    suspend fun checkStatus(): Int = checkStatusDetail().status

    suspend fun checkStatusName(): String = checkStatusDetail().statusName

    suspend fun isAvailable(): Boolean = checkStatusDetail().status == FeatureStatus.AVAILABLE

    suspend fun ensureAvailable(): Boolean {
        return when (checkStatus()) {
            FeatureStatus.AVAILABLE -> true
            FeatureStatus.DOWNLOADABLE, FeatureStatus.DOWNLOADING -> {
                Log.i(TAG, "Downloading Gemini Nano model...")
                var completed = false
                getModel().download().collect { status ->
                    when (status) {
                        is DownloadStatus.DownloadCompleted -> {
                            Log.i(TAG, "Gemini Nano download completed")
                            completed = true
                        }
                        is DownloadStatus.DownloadFailed -> {
                            Log.w(TAG, "Gemini Nano download failed", status.e)
                            throw status.e
                        }
                        else -> Log.i(TAG, "Gemini Nano download state: ${status.javaClass.simpleName}")
                    }
                }
                completed || checkStatus() == FeatureStatus.AVAILABLE
            }
            else -> false
        }
    }

    suspend fun translateBlocks(
        bitmap: Bitmap,
        blocks: List<String>,
        targetLanguageTag: String,
        targetLanguageName: String,
    ): Map<Int, String> {
        if (blocks.isEmpty()) return emptyMap()

        val scaledBitmap = scaleForPrompt(bitmap)
        val results = mutableMapOf<Int, String>()

        try {
            val activeModel = getModel()
            var start = 0
            while (start < blocks.size) {
                val end = minOf(start + MAX_BATCH_SIZE, blocks.size)
                val batch = (start until end).map { index -> index to blocks[index] }
                val prompt = buildPrompt(
                    blocks = batch,
                    targetLanguageTag = targetLanguageTag,
                    targetLanguageName = targetLanguageName,
                )

                val responseText = generateBatch(
                    model = activeModel,
                    bitmap = scaledBitmap,
                    prompt = prompt,
                )
                if (!responseText.isNullOrBlank()) {
                    results.putAll(parseNumberedResponse(responseText, start until end))
                }
                start = end
            }
        } finally {
            if (scaledBitmap !== bitmap) {
                scaledBitmap.recycle()
            }
        }

        return results
    }

    private suspend fun generateBatch(
        model: GenerativeModel,
        bitmap: Bitmap,
        prompt: String,
    ): String? {
        val multimodalRequest = GenerateContentRequest.Builder(
            ImagePart(bitmap),
            TextPart(prompt),
        ).apply {
            temperature = 0.2f
            candidateCount = 1
            maxOutputTokens = 512
        }.build()

        return try {
            model.generateContent(multimodalRequest).candidates.firstOrNull()?.text
        } catch (e: CancellationException) {
            throw e
        } catch (e: GenAiException) {
            Log.w(TAG, "Multimodal Gemini Nano request failed (${e.errorCode}), retrying text-only", e)
            val textOnlyRequest = GenerateContentRequest.Builder(TextPart(prompt)).apply {
                temperature = 0.2f
                candidateCount = 1
                maxOutputTokens = 512
            }.build()
            model.generateContent(textOnlyRequest).candidates.firstOrNull()?.text
        }
    }

    private fun scaleForPrompt(bitmap: Bitmap): Bitmap {
        val maxSide = max(bitmap.width, bitmap.height)
        if (maxSide <= MAX_PROMPT_IMAGE_DIMENSION) {
            return bitmap
        }
        val scale = MAX_PROMPT_IMAGE_DIMENSION.toFloat() / maxSide.toFloat()
        val targetWidth = max(1, (bitmap.width * scale).roundToInt())
        val targetHeight = max(1, (bitmap.height * scale).roundToInt())
        return Bitmap.createScaledBitmap(bitmap, targetWidth, targetHeight, true)
    }

    private fun buildPrompt(
        blocks: List<Pair<Int, String>>,
        targetLanguageTag: String,
        targetLanguageName: String,
    ): String = buildString {
        append("Translate each numbered text region from this image into ")
        append(targetLanguageName)
        append(" (")
        append(targetLanguageTag)
        append(").\n")
        append("Use the image context to fix minor OCR mistakes and produce natural translations.\n")
        append("Return ONLY one line per item in the exact format:\n")
        append("[index] translated text\n")
        append("Do not add commentary.\n\n")
        for ((index, text) in blocks) {
            append('[')
            append(index)
            append("] ")
            append(text.replace('\n', ' ').trim())
            append('\n')
        }
    }

    private fun parseNumberedResponse(
        rawResponse: String,
        expectedIndices: IntRange,
    ): Map<Int, String> {
        val output = mutableMapOf<Int, StringBuilder>()
        var currentIndex: Int? = null

        for (rawLine in rawResponse.lines()) {
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("```")) continue

            val bracketMatch = BRACKET_LINE_REGEX.matchEntire(line)
            val fallbackMatch = if (bracketMatch == null) FALLBACK_LINE_REGEX.matchEntire(line) else null
            val match = bracketMatch ?: fallbackMatch

            if (match != null) {
                val index = match.groupValues[1].toIntOrNull()
                val text = match.groupValues[2].trim()
                if (index != null && index in expectedIndices) {
                    currentIndex = index
                    output[index] = StringBuilder(text)
                }
            } else if (currentIndex != null) {
                val existing = output[currentIndex]
                if (existing != null) {
                    if (existing.isNotEmpty()) existing.append(' ')
                    existing.append(line)
                }
            }
        }

        return output.mapValues { (_, builder) -> builder.toString().trim() }
            .filterValues { it.isNotEmpty() }
    }

    @Synchronized
    fun close() {
        try {
            model?.close()
        } catch (e: Exception) {
            Log.w(TAG, "Failed to close Gemini Nano client", e)
        } finally {
            model = null
        }
    }

    companion object {
        private const val TAG = "GeminiNanoTranslator"
        private const val MAX_PROMPT_IMAGE_DIMENSION = 768
        private const val MAX_BATCH_SIZE = 10
        private val BRACKET_LINE_REGEX = Regex("""^\s*\[(\d+)]\s*(.*)$""")
        private val FALLBACK_LINE_REGEX = Regex("""^\s*(\d+)[).:\-]\s+(.*)$""")
    }
}

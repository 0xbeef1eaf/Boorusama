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
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.max
import kotlin.math.min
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

    suspend fun discoverAndTranslate(
        bitmap: Bitmap,
        targetLanguageTag: String,
        targetLanguageName: String,
    ): List<DiscoveredBlock> {
        val scaledBitmap = scaleForPrompt(bitmap)
        return try {
            val activeModel = getModel()
            val prompt = buildDiscoveryPrompt(
                targetLanguageTag = targetLanguageTag,
                targetLanguageName = targetLanguageName,
            )
            val request = GenerateContentRequest.Builder(
                ImagePart(scaledBitmap),
                TextPart(prompt),
            ).apply {
                temperature = 0.2f
                candidateCount = 1
                maxOutputTokens = 512
            }.build()

            val responseText = try {
                activeModel.generateContent(request).candidates.firstOrNull()?.text
            } catch (e: CancellationException) {
                throw e
            } catch (e: GenAiException) {
                Log.w(TAG, "Gemini Nano multimodal discovery failed (${e.errorCode})", e)
                null
            }

            if (responseText.isNullOrBlank()) {
                emptyList()
            } else {
                parseDiscoveredResponse(responseText)
            }
        } finally {
            if (scaledBitmap !== bitmap) {
                scaledBitmap.recycle()
            }
        }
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
        append("Include speech bubbles, captions, and sound effects/onomatopoeia naturally.\n")
        append("Use the image context to fix minor OCR mistakes and produce natural, concise translations.\n")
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

    private fun buildDiscoveryPrompt(
        targetLanguageTag: String,
        targetLanguageName: String,
    ): String = buildString {
        append("Find all visible text in this image (speech bubbles, captions, sound effects/onomatopoeia, labels) ")
        append("and translate each item into ")
        append(targetLanguageName)
        append(" (")
        append(targetLanguageTag)
        append(").\n")
        append("Return ONLY a JSON array with up to ")
        append(MAX_DISCOVERED_BLOCKS)
        append(" items, or [] if there is no readable text.\n")
        append("Each item must have: ")
        append("""{"x":0.0,"y":0.0,"w":0.2,"h":0.1,"original":"source text","translation":"translated text"}""")
        append('\n')
        append("where x, y, w, h are normalized bounding box coordinates from 0.0 to 1.0. ")
        append("Do not add commentary.")
    }

    private fun parseDiscoveredResponse(responseText: String): List<DiscoveredBlock> {
        val objects = mutableListOf<JSONObject>()
        val startIdx = responseText.indexOf('[')
        val endIdx = responseText.lastIndexOf(']')
        var parsedArray = false
        if (startIdx >= 0 && endIdx > startIdx) {
            try {
                val array = JSONArray(responseText.substring(startIdx, endIdx + 1))
                for (i in 0 until array.length()) {
                    val obj = array.optJSONObject(i)
                    if (obj != null) objects.add(obj)
                }
                parsedArray = true
            } catch (_: Exception) {
                objects.clear()
            }
        }

        if (!parsedArray) {
            for (jsonObjText in extractJsonObjects(responseText)) {
                try {
                    objects.add(JSONObject(jsonObjText))
                } catch (_: Exception) {
                    // Skip malformed or truncated entries.
                }
            }
        }

        val blocks = mutableListOf<DiscoveredBlock>()
        for (obj in objects) {
            val parsed = parseDiscoveredObject(obj, blocks.size)
            if (parsed != null) {
                blocks.add(parsed)
                if (blocks.size >= MAX_DISCOVERED_BLOCKS) break
            }
        }
        return blocks
    }

    private fun parseDiscoveredObject(obj: JSONObject, fallbackIndex: Int): DiscoveredBlock? {
        val translatedText = obj.optNonBlankString("translation", "translated", "translatedText")
        if (translatedText.isEmpty()) return null
        val originalText = obj.optNonBlankString("original", "text", "originalText")
            .ifEmpty { translatedText }

        var left = Double.NaN
        var top = Double.NaN
        var width = Double.NaN
        var height = Double.NaN

        val box2d = obj.optJSONArray("box_2d")
        if (box2d != null && box2d.length() >= 4) {
            var yMin = box2d.optDouble(0, Double.NaN)
            var xMin = box2d.optDouble(1, Double.NaN)
            var yMax = box2d.optDouble(2, Double.NaN)
            var xMax = box2d.optDouble(3, Double.NaN)
            if (yMin.isFinite() && xMin.isFinite() && yMax.isFinite() && xMax.isFinite()) {
                if (max(max(yMin, xMin), max(yMax, xMax)) > 1.5) {
                    yMin /= 1000.0
                    xMin /= 1000.0
                    yMax /= 1000.0
                    xMax /= 1000.0
                }
                left = xMin
                top = yMin
                width = xMax - xMin
                height = yMax - yMin
            }
        } else {
            var x = obj.optDouble("x", Double.NaN)
            if (!x.isFinite()) x = obj.optDouble("left", Double.NaN)
            var y = obj.optDouble("y", Double.NaN)
            if (!y.isFinite()) y = obj.optDouble("top", Double.NaN)
            var w = obj.optDouble("w", Double.NaN)
            if (!w.isFinite()) w = obj.optDouble("width", Double.NaN)
            var h = obj.optDouble("h", Double.NaN)
            if (!h.isFinite()) h = obj.optDouble("height", Double.NaN)

            if (x.isFinite() && y.isFinite()) {
                val maxCoord = listOf(x, y, w, h).filter { it.isFinite() }.maxOrNull() ?: 0.0
                if (maxCoord > 1.5) {
                    x /= 1000.0
                    y /= 1000.0
                    if (w.isFinite()) w /= 1000.0
                    if (h.isFinite()) h /= 1000.0
                }
                left = x
                top = y
                width = if (w.isFinite() && w > 0.0) w else 0.25
                height = if (h.isFinite() && h > 0.0) h else 0.1
            }
        }

        if (!left.isFinite() || !top.isFinite() || !width.isFinite() || !height.isFinite() ||
            width <= 0.0 || height <= 0.0
        ) {
            left = 0.08
            top = min(0.84, 0.08 + fallbackIndex * 0.12)
            width = 0.84
            height = 0.09
        }

        val clampedLeft = left.coerceIn(0.0, 0.94)
        val clampedTop = top.coerceIn(0.0, 0.94)
        val clampedWidth = width.coerceIn(0.05, 1.0 - clampedLeft)
        val clampedHeight = height.coerceIn(0.04, 1.0 - clampedTop)

        return DiscoveredBlock(
            left = clampedLeft,
            top = clampedTop,
            width = clampedWidth,
            height = clampedHeight,
            originalText = originalText,
            translatedText = translatedText,
        )
    }

    private fun extractJsonObjects(raw: String): List<String> {
        val objects = mutableListOf<String>()
        var depth = 0
        var start = -1
        var inString = false
        var escaped = false

        for (i in raw.indices) {
            val ch = raw[i]
            if (escaped) {
                escaped = false
                continue
            }
            if (inString) {
                if (ch == '\\') {
                    escaped = true
                } else if (ch == '"') {
                    inString = false
                }
                continue
            }
            when (ch) {
                '"' -> inString = true
                '{' -> {
                    if (depth == 0) start = i
                    depth++
                }
                '}' -> if (depth > 0) {
                    depth--
                    if (depth == 0 && start >= 0) {
                        objects.add(raw.substring(start, i + 1))
                        start = -1
                    }
                }
            }
        }
        return objects
    }

    private fun JSONObject.optNonBlankString(vararg keys: String): String {
        for (key in keys) {
            if (!isNull(key)) {
                val value = optString(key, "").trim()
                if (value.isNotEmpty() && !value.equals("null", ignoreCase = true)) {
                    return value
                }
            }
        }
        return ""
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

    data class DiscoveredBlock(
        val left: Double,
        val top: Double,
        val width: Double,
        val height: Double,
        val originalText: String,
        val translatedText: String,
    )

    companion object {
        private const val TAG = "GeminiNanoTranslator"
        private const val MAX_PROMPT_IMAGE_DIMENSION = 768
        private const val MAX_BATCH_SIZE = 10
        private const val MAX_DISCOVERED_BLOCKS = 12
        private val BRACKET_LINE_REGEX = Regex("""^\s*\[(\d+)]\s*(.*)$""")
        private val FALLBACK_LINE_REGEX = Regex("""^\s*(\d+)[).:\-]\s+(.*)$""")
    }
}

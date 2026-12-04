package com.degenk.boorusama

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.android.gms.tasks.Task
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.languageid.LanguageIdentifier
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.File
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class ImageTranslationChannel(
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mainHandler = Handler(Looper.getMainLooper())

    private val latinRecognizerLazy = lazy {
        TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    }
    private val japaneseRecognizerLazy = lazy {
        TextRecognition.getClient(JapaneseTextRecognizerOptions.Builder().build())
    }
    private val chineseRecognizerLazy = lazy {
        TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
    }
    private val koreanRecognizerLazy = lazy {
        TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
    }
    private val languageIdentifierLazy = lazy {
        LanguageIdentification.getClient()
    }
    private val geminiNanoLazy = lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            GeminiNanoTranslator()
        } else {
            null
        }
    }

    private val latinRecognizer: TextRecognizer get() = latinRecognizerLazy.value
    private val japaneseRecognizer: TextRecognizer get() = japaneseRecognizerLazy.value
    private val chineseRecognizer: TextRecognizer get() = chineseRecognizerLazy.value
    private val koreanRecognizer: TextRecognizer get() = koreanRecognizerLazy.value
    private val languageIdentifier: LanguageIdentifier get() = languageIdentifierLazy.value
    private val geminiNanoTranslator: GeminiNanoTranslator? get() = geminiNanoLazy.value

    fun register() {
        channel.setMethodCallHandler(::onMethodCall)
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilities" -> scope.launch {
                try {
                    val capabilities = queryCapabilities()
                    postSuccess(result, capabilities)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.e(TAG, "getCapabilities failed", e)
                    postError(result, "UNKNOWN", formatError(e))
                }
            }
            "prepareModel" -> scope.launch {
                try {
                    val translator = geminiNanoTranslator
                    if (translator != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        translator.ensureAvailable()
                    }
                    postSuccess(result, queryCapabilities())
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.e(TAG, "prepareModel failed", e)
                    postError(result, "MODEL_DOWNLOAD_FAILED", "[prepare] ${formatError(e)}")
                }
            }
            "translateImage" -> {
                val imagePath: String? = call.argument("imagePath")
                val targetLanguage: String? = call.argument("targetLanguage")
                val targetLanguageName: String = call.argument<String>("targetLanguageName")
                    ?.takeIf { it.isNotBlank() }
                    ?: targetLanguage.orEmpty()
                val preferredEngine: String = call.argument<String>("preferredEngine") ?: "auto"

                if (imagePath.isNullOrBlank() || targetLanguage.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENTS", "Missing imagePath or targetLanguage", null)
                    return
                }

                scope.launch {
                    try {
                        val payload = handleTranslateImage(
                            imagePath = imagePath,
                            targetLanguage = targetLanguage,
                            targetLanguageName = targetLanguageName,
                            preferredEngine = preferredEngine,
                        )
                        postSuccess(result, payload)
                    } catch (e: ChannelException) {
                        Log.e(TAG, "translateImage failed: ${e.code} ${e.message}", e)
                        postError(result, e.code, e.message)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        Log.e(TAG, "translateImage unexpected error", e)
                        postError(result, "TRANSLATION_FAILED", "[native] ${formatError(e)}")
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private suspend fun queryCapabilities(): Map<String, Any?> {
        var nanoStatus = "unavailable"
        var nanoDetail: String?

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val detail = geminiNanoTranslator?.checkStatusDetail()
            if (detail != null) {
                nanoStatus = detail.statusName
                nanoDetail = detail.detail
            } else {
                nanoDetail = "Gemini Nano translator unavailable"
            }
        } else {
            nanoDetail = "Requires Android 8.0+ (SDK=${Build.VERSION.SDK_INT})"
        }

        return mapOf(
            "isSupported" to true,
            "primaryEngine" to "geminiNano",
            "primaryModelStatus" to nanoStatus,
            "fallbackEngine" to "mlKitTranslate",
            "fallbackAvailable" to true,
            "unsupportedReason" to nanoDetail,
        )
    }

    private suspend fun handleTranslateImage(
        imagePath: String,
        targetLanguage: String,
        targetLanguageName: String,
        preferredEngine: String,
    ): Map<String, Any?> {
        Log.i(TAG, "Starting translation target=$targetLanguage engine=$preferredEngine path=$imagePath")
        val bitmap = decodeBitmap(imagePath)
            ?: throw ChannelException("IMAGE_DECODE_FAILED", "Could not decode image at $imagePath")

        try {
            val imageWidth = bitmap.width.toDouble()
            val imageHeight = bitmap.height.toDouble()
            val blocks = try {
                runOcr(bitmap)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "OCR failed for $imagePath", e)
                throw ChannelException("TRANSLATION_FAILED", "[ocr] ${formatError(e)}")
            }
            Log.i(
                TAG,
                "OCR found ${blocks.size} blocks (${blocks.mapNotNull { it.sourceLanguage }.distinct()})",
            )

            if (blocks.isEmpty()) {
                val defaultEngine = if (preferredEngine == "offlineTranslator") {
                    "mlKitTranslate"
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    geminiNanoTranslator?.isAvailable() == true
                ) {
                    "geminiNano"
                } else if (preferredEngine == "llmOnly") {
                    "geminiNano"
                } else {
                    "mlKitTranslate"
                }

                return mapOf(
                    "engine" to defaultEngine,
                    "targetLanguage" to targetLanguage,
                    "imageWidth" to imageWidth,
                    "imageHeight" to imageHeight,
                    "blocks" to emptyList<Map<String, Any?>>(),
                )
            }

            val translations = mutableMapOf<Int, String>()
            var usedEngine = "mlKitTranslate"

            if (preferredEngine != "offlineTranslator" &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
            ) {
                val nano = geminiNanoTranslator
                val nanoReady = try {
                    nano?.ensureAvailable() == true
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w(TAG, "Gemini Nano ensureAvailable failed", e)
                    if (preferredEngine == "llmOnly") {
                        throw ChannelException(
                            "MODEL_DOWNLOAD_FAILED",
                            "[gemini-download] ${formatError(e)}",
                        )
                    }
                    false
                }

                if (nanoReady && nano != null) {
                    val nanoTranslations = try {
                        nano.translateBlocks(
                            bitmap = bitmap,
                            blocks = blocks.map { it.text },
                            targetLanguageTag = targetLanguage,
                            targetLanguageName = targetLanguageName,
                        )
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        Log.w(TAG, "Gemini Nano translateBlocks failed", e)
                        if (preferredEngine == "llmOnly") {
                            throw ChannelException(
                                "TRANSLATION_FAILED",
                                "[gemini-translate] ${formatError(e)}",
                            )
                        }
                        emptyMap()
                    }

                    if (nanoTranslations.isNotEmpty()) {
                        translations.putAll(nanoTranslations)
                        usedEngine = "geminiNano"
                    } else if (preferredEngine == "llmOnly") {
                        throw ChannelException(
                            "TRANSLATION_FAILED",
                            "Gemini Nano produced no translations",
                        )
                    }
                } else if (preferredEngine == "llmOnly") {
                    throw ChannelException(
                        "MODEL_NOT_DOWNLOADED",
                        "Gemini Nano is unavailable on this device",
                    )
                }
            } else if (preferredEngine == "llmOnly") {
                throw ChannelException(
                    "UNSUPPORTED",
                    "Gemini Nano requires Android 8.0 or later",
                )
            }

            val missingIndices = blocks.indices.filter { it !in translations }
            if (missingIndices.isNotEmpty() && preferredEngine != "llmOnly") {
                val fallbackTranslations = translateWithMlKit(
                    blocks = missingIndices.map { index -> index to blocks[index] },
                    targetLanguageTag = targetLanguage,
                )
                translations.putAll(fallbackTranslations)
                if (usedEngine != "geminiNano" || translations.size == fallbackTranslations.size) {
                    usedEngine = "mlKitTranslate"
                }
            }

            val responseBlocks = blocks.mapIndexedNotNull { index, block ->
                val translated = translations[index]?.trim()
                if (translated.isNullOrEmpty()) return@mapIndexedNotNull null

                mapOf(
                    "left" to (block.box.left / imageWidth).coerceIn(0.0, 1.0),
                    "top" to (block.box.top / imageHeight).coerceIn(0.0, 1.0),
                    "width" to (block.box.width() / imageWidth).coerceIn(0.0, 1.0),
                    "height" to (block.box.height() / imageHeight).coerceIn(0.0, 1.0),
                    "originalText" to block.text,
                    "translatedText" to translated,
                    "sourceLanguage" to block.sourceLanguage,
                    "isVertical" to block.isVertical,
                )
            }

            return mapOf(
                "engine" to usedEngine,
                "targetLanguage" to targetLanguage,
                "imageWidth" to imageWidth,
                "imageHeight" to imageHeight,
                "blocks" to responseBlocks,
            )
        } finally {
            bitmap.recycle()
        }
    }

    private fun decodeBitmap(imagePath: String): Bitmap? {
        val file = File(imagePath)
        if (!file.exists() || !file.isFile) {
            Log.w(TAG, "Image file missing or not a regular file: $imagePath")
            return null
        }

        val decoded = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val source = ImageDecoder.createSource(file)
                ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    val maxSide = max(info.size.width, info.size.height)
                    if (maxSide > MAX_OCR_IMAGE_DIMENSION) {
                        val scale = MAX_OCR_IMAGE_DIMENSION.toFloat() / maxSide.toFloat()
                        val targetW = max(1, (info.size.width * scale).roundToInt())
                        val targetH = max(1, (info.size.height * scale).roundToInt())
                        decoder.setTargetSize(targetW, targetH)
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "ImageDecoder failed for $imagePath, falling back to BitmapFactory", e)
                decodeWithBitmapFactory(imagePath)
            }
        } else {
            decodeWithBitmapFactory(imagePath)
        } ?: return null

        if (decoded.config == Bitmap.Config.ARGB_8888) {
            return decoded
        }

        val converted = decoded.copy(Bitmap.Config.ARGB_8888, false)
        if (converted != null) {
            decoded.recycle()
            return converted
        }

        Log.w(TAG, "Failed to convert bitmap config ${decoded.config} to ARGB_8888")
        return decoded
    }

    private fun decodeWithBitmapFactory(imagePath: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(imagePath, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sampleSize = 1
        val longest = max(bounds.outWidth, bounds.outHeight)
        while (longest / sampleSize > MAX_OCR_IMAGE_DIMENSION) {
            sampleSize *= 2
        }

        val options = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return BitmapFactory.decodeFile(imagePath, options)
    }

    private suspend fun runOcr(bitmap: Bitmap): List<OcrBlock> {
        val inputImage = InputImage.fromBitmap(bitmap, 0)
        val candidates = mutableListOf<OcrCandidate>()

        val recognizers = listOf(
            "ja" to japaneseRecognizer,
            "ko" to koreanRecognizer,
            "zh" to chineseRecognizer,
        )

        for ((scriptTag, recognizer) in recognizers) {
            val result = try {
                recognizer.process(inputImage).awaitResult()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            } ?: continue

            for (block in result.textBlocks) {
                val candidate = buildCandidate(scriptTag, block)
                if (candidate != null) candidates.add(candidate)
            }
        }

        if (candidates.isEmpty()) {
            val latinResult = try {
                latinRecognizer.process(inputImage).awaitResult()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
            if (latinResult != null) {
                for (block in latinResult.textBlocks) {
                    val candidate = buildCandidate("latn", block)
                    if (candidate != null) candidates.add(candidate)
                }
            }
        }

        if (candidates.isEmpty()) return emptyList()

        val sorted = candidates.sortedByDescending { it.score }
        val kept = mutableListOf<OcrCandidate>()

        for (candidate in sorted) {
            val overlaps = kept.any { existing ->
                rectIoU(existing.box, candidate.box) > 0.45 ||
                    smallerOverlapRatio(existing.box, candidate.box) > 0.65
            }
            if (!overlaps) {
                kept.add(candidate)
            }
        }

        return kept
            .sortedWith(compareBy<OcrCandidate> { it.box.top }.thenBy { it.box.left })
            .map { candidate ->
                val detectedLang = identifyLanguage(candidate.text, candidate.recognizedLanguage)
                OcrBlock(
                    box = candidate.box,
                    text = candidate.text,
                    sourceLanguage = detectedLang,
                    isVertical = candidate.isVertical,
                )
            }
    }

    private fun buildCandidate(scriptTag: String, block: Text.TextBlock): OcrCandidate? {
        val box = block.boundingBox ?: return null
        if (box.width() <= 0 || box.height() <= 0) return null

        val lines = block.lines
        val lineTexts = if (lines.isNotEmpty()) {
            lines.mapNotNull { line -> line.text.trim().takeIf { it.isNotEmpty() } }
        } else {
            listOfNotNull(block.text.trim().takeIf { it.isNotEmpty() })
        }
        if (lineTexts.isEmpty()) return null

        val hasCjk = lineTexts.any { line -> line.any(::isCjkOrKanaOrHangul) }
        val joinedText = lineTexts.joinToString(if (hasCjk) "" else " ").trim()
        if (joinedText.isEmpty() || joinedText.none { it.isLetter() }) return null

        val confidences = lines.mapNotNull { line ->
            val confidence = line.confidence
            if (confidence in 0f..1f) confidence else null
        }
        val avgConfidence = if (confidences.isNotEmpty()) {
            confidences.average().toFloat()
        } else {
            0.5f
        }

        var kanaCount = 0
        var hangulCount = 0
        var hanziCount = 0
        for (ch in joinedText) {
            when {
                isKana(ch) -> kanaCount++
                isHangul(ch) -> hangulCount++
                isHanzi(ch) -> hanziCount++
            }
        }

        var score = avgConfidence
        when (scriptTag) {
            "ja" -> if (kanaCount > 0) score += 2.0f
            "ko" -> if (hangulCount > 0) score += 2.0f
            "zh" -> if (hanziCount > 0 && kanaCount == 0 && hangulCount == 0) score += 0.5f
        }
        if (scriptTag != "ja" && kanaCount > 0) score -= 1.0f
        if (scriptTag != "ko" && hangulCount > 0) score -= 1.0f

        val isVertical = box.height() > box.width() * 1.35f && hasCjk

        return OcrCandidate(
            box = box,
            text = joinedText,
            recognizedLanguage = block.recognizedLanguage.takeIf { it.isNotBlank() && it != "und" },
            score = score,
            isVertical = isVertical,
        )
    }

    private suspend fun identifyLanguage(text: String, fallbackLang: String?): String? {
        val identified = try {
            languageIdentifier.identifyLanguage(text).awaitResult()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            "und"
        }

        if (identified.isNotBlank() && identified != "und") {
            return identified
        }
        if (!fallbackLang.isNullOrBlank() && fallbackLang != "und") {
            return fallbackLang
        }

        return when {
            text.any(::isKana) -> "ja"
            text.any(::isHangul) -> "ko"
            text.any(::isHanzi) -> "zh"
            text.any { it in 'A'..'Z' || it in 'a'..'z' } -> "en"
            else -> null
        }
    }

    private suspend fun translateWithMlKit(
        blocks: List<Pair<Int, OcrBlock>>,
        targetLanguageTag: String,
    ): Map<Int, String> {
        val targetLang = mapToMlKitLanguage(targetLanguageTag)
            ?: throw ChannelException(
                "UNSUPPORTED",
                "Target language $targetLanguageTag is not supported by on-device translation",
            )

        val grouped = mutableMapOf<String, MutableList<Pair<Int, String>>>()
        val sameLanguageResults = mutableMapOf<Int, String>()

        for ((index, block) in blocks) {
            val sourceLang = mapToMlKitLanguage(block.sourceLanguage) ?: continue
            if (sourceLang == targetLang) {
                sameLanguageResults[index] = block.text
                continue
            }
            grouped.getOrPut(sourceLang) { mutableListOf() }.add(index to block.text)
        }

        val results = mutableMapOf<Int, String>()
        results.putAll(sameLanguageResults)

        val conditions = DownloadConditions.Builder().build()

        for ((sourceLang, items) in grouped) {
            val options = TranslatorOptions.Builder()
                .setSourceLanguage(sourceLang)
                .setTargetLanguage(targetLang)
                .build()
            val translator = Translation.getClient(options)
            try {
                try {
                    Log.i(TAG, "Ensuring ML Kit model $sourceLang->$targetLang")
                    translator.downloadModelIfNeeded(conditions).awaitResult()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.e(TAG, "ML Kit download failed for $sourceLang->$targetLang", e)
                    throw ChannelException(
                        "MODEL_DOWNLOAD_FAILED",
                        "[mlkit-download $sourceLang->$targetLang] ${formatError(e)}",
                    )
                }

                try {
                    for ((index, text) in items) {
                        val translated = translator.translate(text).awaitResult().trim()
                        if (translated.isNotEmpty()) {
                            results[index] = translated
                        }
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.e(TAG, "ML Kit translate failed for $sourceLang->$targetLang", e)
                    throw ChannelException(
                        "TRANSLATION_FAILED",
                        "[mlkit-translate $sourceLang->$targetLang] ${formatError(e)}",
                    )
                }
            } finally {
                translator.close()
            }
        }

        return results
    }

    private fun mapToMlKitLanguage(tag: String?): String? {
        if (tag.isNullOrBlank() || tag == "und") return null
        val normalized = tag.trim().replace('_', '-')
        TranslateLanguage.fromLanguageTag(normalized)?.let { return it }
        val primary = normalized.substringBefore('-').lowercase()
        return TranslateLanguage.fromLanguageTag(primary)
    }

    private fun rectIoU(a: Rect, b: Rect): Double {
        val interLeft = max(a.left, b.left)
        val interTop = max(a.top, b.top)
        val interRight = min(a.right, b.right)
        val interBottom = min(a.bottom, b.bottom)
        if (interRight <= interLeft || interBottom <= interTop) return 0.0

        val interArea = (interRight - interLeft).toDouble() * (interBottom - interTop).toDouble()
        val areaA = a.width().toDouble() * a.height().toDouble()
        val areaB = b.width().toDouble() * b.height().toDouble()
        val union = areaA + areaB - interArea
        return if (union > 0.0) interArea / union else 0.0
    }

    private fun smallerOverlapRatio(a: Rect, b: Rect): Double {
        val interLeft = max(a.left, b.left)
        val interTop = max(a.top, b.top)
        val interRight = min(a.right, b.right)
        val interBottom = min(a.bottom, b.bottom)
        if (interRight <= interLeft || interBottom <= interTop) return 0.0

        val interArea = (interRight - interLeft).toDouble() * (interBottom - interTop).toDouble()
        val minArea = min(
            a.width().toDouble() * a.height().toDouble(),
            b.width().toDouble() * b.height().toDouble(),
        )
        return if (minArea > 0.0) interArea / minArea else 0.0
    }

    private fun isKana(ch: Char): Boolean =
        ch in '\u3040'..'\u309F' || ch in '\u30A0'..'\u30FF'

    private fun isHangul(ch: Char): Boolean =
        ch in '\uAC00'..'\uD7AF' || ch in '\u1100'..'\u11FF' || ch in '\u3130'..'\u318F'

    private fun isHanzi(ch: Char): Boolean =
        ch in '\u4E00'..'\u9FFF' || ch in '\u3400'..'\u4DBF'

    private fun isCjkOrKanaOrHangul(ch: Char): Boolean =
        isKana(ch) || isHangul(ch) || isHanzi(ch)

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String?) {
        mainHandler.post { result.error(code, message, null) }
    }

    private suspend fun <T> Task<T>.awaitResult(): T = suspendCancellableCoroutine { cont ->
        addOnSuccessListener { value ->
            if (cont.isActive) cont.resume(value)
        }
        addOnFailureListener { error ->
            if (cont.isActive) cont.resumeWithException(error)
        }
        addOnCanceledListener {
            cont.cancel()
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        scope.cancel()
        if (latinRecognizerLazy.isInitialized()) latinRecognizerLazy.value.close()
        if (japaneseRecognizerLazy.isInitialized()) japaneseRecognizerLazy.value.close()
        if (chineseRecognizerLazy.isInitialized()) chineseRecognizerLazy.value.close()
        if (koreanRecognizerLazy.isInitialized()) koreanRecognizerLazy.value.close()
        if (languageIdentifierLazy.isInitialized()) languageIdentifierLazy.value.close()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && geminiNanoLazy.isInitialized()) {
            geminiNanoLazy.value?.close()
        }
    }

    private data class OcrCandidate(
        val box: Rect,
        val text: String,
        val recognizedLanguage: String?,
        val score: Float,
        val isVertical: Boolean,
    )

    private data class OcrBlock(
        val box: Rect,
        val text: String,
        val sourceLanguage: String?,
        val isVertical: Boolean,
    )

    private class ChannelException(
        val code: String,
        override val message: String?,
    ) : Exception(message)

    private fun formatError(e: Throwable): String =
        "${e.javaClass.simpleName}: ${e.message ?: "no message"}"

    companion object {
        private const val TAG = "ImageTranslationChannel"
        private const val CHANNEL_NAME = "image_translation"
        private const val MAX_OCR_IMAGE_DIMENSION = 2048
    }
}

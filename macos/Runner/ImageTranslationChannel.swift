import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import NaturalLanguage
import Vision

#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif

#if canImport(FoundationModels)
import FoundationModels
#endif

#if canImport(Translation)
import Translation
#endif

final class ImageTranslationChannel: @unchecked Sendable {
  private static let channelName = "image_translation"
  private static let maxBatchSize = 10
  private static let maxStyledOcrDimension = 1400

  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
  }

  func register() {
    channel.setMethodCallHandler { [weak self] call, result in
      let box = FlutterResultBox(result)
      guard let self else {
        box.fail(code: "UNAVAILABLE", message: "Channel released")
        return
      }

      switch call.method {
      case "getCapabilities":
        box.succeed(self.queryCapabilities())
      case "prepareModel":
        box.succeed(self.queryCapabilities())
      case "translateImage":
        let arguments = call.arguments as? [String: Any]
        guard
          let imagePath = arguments?["imagePath"] as? String,
          !imagePath.isEmpty,
          let targetLanguage = arguments?["targetLanguage"] as? String,
          !targetLanguage.isEmpty
        else {
          box.fail(
            code: "INVALID_ARGUMENTS",
            message: "Missing imagePath or targetLanguage"
          )
          return
        }

        let targetLanguageName =
          (arguments?["targetLanguageName"] as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? targetLanguage
        let preferredEngine =
          (arguments?["preferredEngine"] as? String) ?? "auto"

        Task.detached(priority: .userInitiated) { [self, box] in
          do {
            let payload = try await self.handleTranslateImage(
              imagePath: imagePath,
              targetLanguage: targetLanguage,
              targetLanguageName: targetLanguageName,
              preferredEngine: preferredEngine
            )
            box.succeed(payload)
          } catch let error as ChannelFailure {
            box.fail(code: error.code, message: error.message)
          } catch {
            box.fail(code: "TRANSLATION_FAILED", message: error.localizedDescription)
          }
        }
      default:
        DispatchQueue.main.async {
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func queryCapabilities() -> [String: Any?] {
    var primaryStatus = "unavailable"
    var fallbackAvailable = false
    var unsupportedReason: String?

    #if canImport(FoundationModels)
    if #available(iOS 26.0, macOS 26.0, *) {
      switch SystemLanguageModel.default.availability {
      case .available:
        primaryStatus = "available"
      case .unavailable(let reason):
        switch reason {
        case .modelNotReady:
          primaryStatus = "downloading"
        case .appleIntelligenceNotEnabled:
          primaryStatus = "unavailable"
          unsupportedReason = "Apple Intelligence is disabled in System Settings"
        case .deviceNotEligible:
          primaryStatus = "unavailable"
        @unknown default:
          primaryStatus = "unavailable"
        }
      @unknown default:
        primaryStatus = "unavailable"
      }
    }
    #endif

    #if canImport(Translation) && compiler(>=6.2)
    if #available(iOS 26.0, macOS 26.0, *) {
      fallbackAvailable = true
    }
    #endif

    let isSupported = primaryStatus != "unavailable" || fallbackAvailable

    return [
      "isSupported": isSupported,
      "primaryEngine": "appleIntelligence",
      "primaryModelStatus": primaryStatus,
      "fallbackEngine": fallbackAvailable ? "appleTranslation" : nil,
      "fallbackAvailable": fallbackAvailable,
      "unsupportedReason": isSupported ? nil : (unsupportedReason ?? "Requires Apple Intelligence or iOS/macOS 26 Translation"),
    ]
  }

  private func handleTranslateImage(
    imagePath: String,
    targetLanguage: String,
    targetLanguageName: String,
    preferredEngine: String
  ) async throws -> [String: Any?] {
    let loaded = try loadOrientedImage(at: imagePath)
    let blocks = try recognizeTextBlocks(
      cgImage: loaded.cgImage,
      orientation: loaded.orientation
    )

    if blocks.isEmpty {
      return [
        "engine": defaultEmptyEngine(preferredEngine: preferredEngine),
        "targetLanguage": targetLanguage,
        "imageWidth": loaded.displayWidth,
        "imageHeight": loaded.displayHeight,
        "blocks": [],
      ]
    }

    var translations: [Int: String] = [:]
    var usedEngine = "appleTranslation"

    if preferredEngine != "offlineTranslator" {
      do {
        if let llmTranslations = try await translateWithAppleIntelligenceIfAvailable(
          blocks: blocks,
          targetLanguage: targetLanguage,
          targetLanguageName: targetLanguageName,
          requireLlm: preferredEngine == "llmOnly"
        ), !llmTranslations.isEmpty {
          translations = llmTranslations
          usedEngine = "appleIntelligence"
        } else if preferredEngine == "llmOnly" {
          throw ChannelFailure(
            code: "TRANSLATION_FAILED",
            message: "Apple Intelligence did not return translations"
          )
        }
      } catch {
        if preferredEngine == "llmOnly" {
          throw error
        }
      }
    }

    let missingIndices = blocks.indices.filter { translations[$0] == nil }
    if !missingIndices.isEmpty && preferredEngine != "llmOnly" {
      let fallback = try await translateWithAppleTranslation(
        blocks: missingIndices.map { ($0, blocks[$0]) },
        targetLanguage: targetLanguage
      )
      for (idx, text) in fallback {
        translations[idx] = text
      }
      if usedEngine != "appleIntelligence" || translations.count == fallback.count {
        usedEngine = "appleTranslation"
      }
    }

    let responseBlocks: [[String: Any?]] = blocks.enumerated().compactMap { index, block in
      guard let translated = translations[index]?.trimmingCharacters(in: .whitespacesAndNewlines),
            !translated.isEmpty else {
        return nil
      }
      return [
        "left": clampUnit(Double(block.rect.minX)),
        "top": clampUnit(Double(block.rect.minY)),
        "width": clampUnit(Double(block.rect.width)),
        "height": clampUnit(Double(block.rect.height)),
        "originalText": block.text,
        "translatedText": translated,
        "sourceLanguage": block.sourceLanguage,
        "isVertical": block.isVertical,
      ]
    }

    return [
      "engine": usedEngine,
      "targetLanguage": targetLanguage,
      "imageWidth": loaded.displayWidth,
      "imageHeight": loaded.displayHeight,
      "blocks": responseBlocks,
    ]
  }

  private func defaultEmptyEngine(preferredEngine: String) -> String {
    if preferredEngine == "offlineTranslator" {
      return "appleTranslation"
    }
    #if canImport(FoundationModels)
    if #available(iOS 26.0, macOS 26.0, *),
       case .available = SystemLanguageModel.default.availability {
      return "appleIntelligence"
    }
    #endif
    return preferredEngine == "llmOnly" ? "appleIntelligence" : "appleTranslation"
  }

  private func loadOrientedImage(at path: String) throws -> LoadedImage {
    let url = URL(fileURLWithPath: path)
    guard
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
      throw ChannelFailure(
        code: "IMAGE_DECODE_FAILED",
        message: "Failed to decode image at \(path)"
      )
    }

    var orientation: CGImagePropertyOrientation = .up
    if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
       let rawOrientation = properties[kCGImagePropertyOrientation] as? UInt32,
       let parsed = CGImagePropertyOrientation(rawValue: rawOrientation) {
      orientation = parsed
    }

    let swapsDimensions: Bool
    switch orientation {
    case .left, .right, .leftMirrored, .rightMirrored:
      swapsDimensions = true
    default:
      swapsDimensions = false
    }

    let width = Double(swapsDimensions ? cgImage.height : cgImage.width)
    let height = Double(swapsDimensions ? cgImage.width : cgImage.height)

    return LoadedImage(
      cgImage: cgImage,
      orientation: orientation,
      displayWidth: width,
      displayHeight: height
    )
  }

  private func recognizeTextBlocks(
    cgImage: CGImage,
    orientation: CGImagePropertyOrientation
  ) throws -> [OcrBlock] {
    var allLines: [VisionLine] = []
    let tileRegions: [CGRect] = [
      CGRect(x: 0.0, y: 0.0, width: 0.6, height: 0.6),
      CGRect(x: 0.4, y: 0.0, width: 0.6, height: 0.6),
      CGRect(x: 0.0, y: 0.4, width: 0.6, height: 0.6),
      CGRect(x: 0.4, y: 0.4, width: 0.6, height: 0.6),
    ]

    // Pass 1: full original image
    allLines.append(
      contentsOf: try performRecognizePass(
        cgImage: cgImage,
        orientation: orientation,
        regionOfInterest: CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0),
        isSynthetic: false,
        scoreOffset: 0.0
      )
    )

    // Pass 2: 2x2 overlapping tiles for small bubbles/text
    for region in tileRegions {
      allLines.append(
        contentsOf: try performRecognizePass(
          cgImage: cgImage,
          orientation: orientation,
          regionOfInterest: region,
          isSynthetic: false,
          scoreOffset: -0.05
        )
      )
    }

    // Pass 3: inverted high-contrast upright image for white/outlined text on dark backgrounds
    if let invertedImage = makeInvertedContrastCGImage(from: cgImage, orientation: orientation) {
      allLines.append(
        contentsOf: try performRecognizePass(
          cgImage: invertedImage,
          orientation: .up,
          regionOfInterest: CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0),
          isSynthetic: true,
          scoreOffset: -0.25
        )
      )
    }

    // Pass 4 & 5: chroma-stroke isolation (full + 2x2 tiles) for colored outlined SFX
    if let chromaImage = makeChromaStrokeCGImage(from: cgImage, orientation: orientation) {
      allLines.append(
        contentsOf: try performRecognizePass(
          cgImage: chromaImage,
          orientation: .up,
          regionOfInterest: CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0),
          isSynthetic: true,
          scoreOffset: -0.25
        )
      )
      for region in tileRegions {
        allLines.append(
          contentsOf: try performRecognizePass(
            cgImage: chromaImage,
            orientation: .up,
            regionOfInterest: region,
            isSynthetic: true,
            scoreOffset: -0.28
          )
        )
      }
    }

    let keptLines = deduplicateVisionLines(allLines)
    guard !keptLines.isEmpty else { return [] }
    return groupVisionLines(keptLines)
  }

  private func performRecognizePass(
    cgImage: CGImage,
    orientation: CGImagePropertyOrientation,
    regionOfInterest: CGRect,
    isSynthetic: Bool,
    scoreOffset: Double
  ) throws -> [VisionLine] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.regionOfInterest = regionOfInterest

    if #available(iOS 16.0, macOS 13.0, *) {
      request.automaticallyDetectsLanguage = true
    } else {
      request.recognitionLanguages = ["en-US", "ja-JP", "zh-Hans", "zh-Hant", "ko-KR"]
    }

    let handler = VNImageRequestHandler(
      cgImage: cgImage,
      orientation: orientation,
      options: [:]
    )
    try handler.perform([request])

    guard let observations = request.results, !observations.isEmpty else {
      return []
    }

    return observations.compactMap { observation in
      guard let candidate = observation.topCandidates(1).first else { return nil }
      let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
      let letterScalars = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
      guard !text.isEmpty, !letterScalars.isEmpty else {
        return nil
      }

      let hasCjk = containsCjkOrKanaOrHangul(text)
      if isSynthetic {
        let minConfidence: Float = hasCjk ? 0.30 : 0.40
        guard candidate.confidence >= minConfidence else { return nil }
        if !hasCjk && letterScalars.count < 2 && candidate.confidence < 0.65 {
          return nil
        }
      }

      let box = observation.boundingBox
      let flipped = CGRect(
        x: clampUnit(Double(box.origin.x)),
        y: clampUnit(Double(1.0 - box.origin.y - box.size.height)),
        width: clampUnit(Double(box.size.width)),
        height: clampUnit(Double(box.size.height))
      )
      guard flipped.width > 0, flipped.height > 0 else { return nil }

      let score = Double(candidate.confidence) + min(Double(text.count), 20.0) * 0.015 + scoreOffset
      return VisionLine(rect: flipped, text: text, score: score)
    }
  }

  private func deduplicateVisionLines(_ lines: [VisionLine]) -> [VisionLine] {
    guard !lines.isEmpty else { return [] }
    let sorted = lines.sorted { $0.score > $1.score }
    var kept: [VisionLine] = []
    for candidate in sorted {
      let overlaps = kept.contains { existing in
        rectIoU(existing.rect, candidate.rect) > 0.35 ||
          smallerOverlapRatio(existing.rect, candidate.rect) > 0.55
      }
      if !overlaps {
        kept.append(candidate)
      }
    }
    return kept
  }

  private func rectIoU(_ a: CGRect, _ b: CGRect) -> Double {
    let inter = a.intersection(b)
    guard !inter.isNull && !inter.isEmpty else { return 0.0 }
    let interArea = Double(inter.width * inter.height)
    let unionArea = Double(a.width * a.height + b.width * b.height) - interArea
    return unionArea > 0.0 ? interArea / unionArea : 0.0
  }

  private func smallerOverlapRatio(_ a: CGRect, _ b: CGRect) -> Double {
    let inter = a.intersection(b)
    guard !inter.isNull && !inter.isEmpty else { return 0.0 }
    let interArea = Double(inter.width * inter.height)
    let minArea = Double(min(a.width * a.height, b.width * b.height))
    return minArea > 0.0 ? interArea / minArea : 0.0
  }

  private func makeInvertedContrastCGImage(
    from cgImage: CGImage,
    orientation: CGImagePropertyOrientation
  ) -> CGImage? {
    makeSyntheticCGImage(
      from: cgImage,
      orientation: orientation,
      maxDimension: Self.maxStyledOcrDimension
    ) { r, g, b, a in
      guard a >= 32 else { return 255 }
      let ur = a == 255 ? Int(r) : min(255, Int(r) * 255 / Int(a))
      let ug = a == 255 ? Int(g) : min(255, Int(g) * 255 / Int(a))
      let ub = a == 255 ? Int(b) : min(255, Int(b) * 255 / Int(a))
      let lum = (299 * ur + 587 * ug + 114 * ub) / 1000
      return UInt8(max(0, min(255, 255 - lum)))
    }
  }

  private func makeChromaStrokeCGImage(
    from cgImage: CGImage,
    orientation: CGImagePropertyOrientation
  ) -> CGImage? {
    makeSyntheticCGImage(
      from: cgImage,
      orientation: orientation,
      maxDimension: Self.maxStyledOcrDimension
    ) { r, g, b, a in
      guard a >= 32 else { return 255 }
      let ur = a == 255 ? Int(r) : min(255, Int(r) * 255 / Int(a))
      let ug = a == 255 ? Int(g) : min(255, Int(g) * 255 / Int(a))
      let ub = a == 255 ? Int(b) : min(255, Int(b) * 255 / Int(a))
      let maxC = max(ur, max(ug, ub))
      let minC = min(ur, min(ug, ub))
      let chroma = maxC - minC
      let sat = maxC > 0 ? Float(chroma) / Float(maxC) : 0.0
      if chroma >= 45 && sat >= 0.30 {
        let shade = max(0, min(255, 255 - ((chroma - 35) * 255 / 110)))
        return UInt8(shade)
      }
      return 255
    }
  }

  private func makeSyntheticCGImage(
    from cgImage: CGImage,
    orientation: CGImagePropertyOrientation,
    maxDimension: Int,
    transform: (UInt8, UInt8, UInt8, UInt8) -> UInt8
  ) -> CGImage? {
    let uprightImage: CGImage
    if orientation == .up {
      uprightImage = cgImage
    } else {
      let ciImage = CIImage(cgImage: cgImage).oriented(orientation)
      let ciContext = CIContext(options: nil)
      guard let rendered = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
        return nil
      }
      uprightImage = rendered
    }

    let width = uprightImage.width
    let height = uprightImage.height
    let maxSide = max(width, height)
    guard maxSide > 0 else { return nil }

    let scale = maxSide > maxDimension ? Double(maxDimension) / Double(maxSide) : 1.0
    let targetWidth = max(1, Int((Double(width) * scale).rounded()))
    let targetHeight = max(1, Int((Double(height) * scale).rounded()))

    var bytes = [UInt8](repeating: 255, count: targetWidth * targetHeight * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

    let drew = bytes.withUnsafeMutableBytes { rawBuffer -> Bool in
      guard
        let baseAddress = rawBuffer.baseAddress,
        let context = CGContext(
          data: baseAddress,
          width: targetWidth,
          height: targetHeight,
          bitsPerComponent: 8,
          bytesPerRow: targetWidth * 4,
          space: colorSpace,
          bitmapInfo: bitmapInfo
        )
      else {
        return false
      }
      context.interpolationQuality = .high
      context.draw(
        uprightImage,
        in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
      )
      return true
    }
    guard drew else { return nil }

    for index in stride(from: 0, to: bytes.count, by: 4) {
      let shade = transform(bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3])
      bytes[index] = shade
      bytes[index + 1] = shade
      bytes[index + 2] = shade
      bytes[index + 3] = 255
    }

    let data = Data(bytes)
    guard let provider = CGDataProvider(data: data as CFData) else { return nil }
    return CGImage(
      width: targetWidth,
      height: targetHeight,
      bitsPerComponent: 8,
      bitsPerPixel: 32,
      bytesPerRow: targetWidth * 4,
      space: colorSpace,
      bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
      provider: provider,
      decode: nil,
      shouldInterpolate: true,
      intent: .defaultIntent
    )
  }

  private func groupVisionLines(_ lines: [VisionLine]) -> [OcrBlock] {
    guard !lines.isEmpty else { return [] }

    let pageHasKana = lines.contains { $0.text.unicodeScalars.contains(where: isKanaScalar) }
    let sorted = lines.sorted { lhs, rhs in
      if abs(lhs.rect.minY - rhs.rect.minY) > 0.01 {
        return lhs.rect.minY < rhs.rect.minY
      }
      return lhs.rect.minX < rhs.rect.minX
    }

    var groups: [[VisionLine]] = []
    for line in sorted {
      var matchedIndex: Int?
      for index in groups.indices {
        if shouldMerge(line: line, into: groups[index]) {
          matchedIndex = index
          break
        }
      }
      if let matchedIndex {
        groups[matchedIndex].append(line)
      } else {
        groups.append([line])
      }
    }

    return groups.compactMap { group in
      let combinedRect = group.reduce(group[0].rect) { acc, item in
        acc.union(item.rect)
      }
      let combinedHasCjk = group.contains { containsCjkOrKanaOrHangul($0.text) }
      let orderedGroup: [VisionLine]
      if combinedHasCjk && combinedRect.height > combinedRect.width * 1.2 {
        // Vertical Japanese/Chinese speech bubbles read right-to-left by column.
        orderedGroup = group.sorted { lhs, rhs in
          if abs(lhs.rect.midX - rhs.rect.midX) > 0.015 {
            return lhs.rect.midX > rhs.rect.midX
          }
          return lhs.rect.minY < rhs.rect.minY
        }
      } else {
        orderedGroup = group.sorted { lhs, rhs in
          if abs(lhs.rect.minY - rhs.rect.minY) > 0.01 {
            return lhs.rect.minY < rhs.rect.minY
          }
          return lhs.rect.minX < rhs.rect.minX
        }
      }

      let joinedText = orderedGroup
        .map(\.text)
        .joined(separator: combinedHasCjk ? "" : " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard !joinedText.isEmpty else { return nil }

      let isVertical = combinedHasCjk && combinedRect.height > combinedRect.width * 1.35
      let sourceLanguage = detectLanguage(for: joinedText, pageHasKana: pageHasKana)

      return OcrBlock(
        rect: combinedRect,
        text: joinedText,
        sourceLanguage: sourceLanguage,
        isVertical: isVertical
      )
    }
  }

  private func shouldMerge(line: VisionLine, into group: [VisionLine]) -> Bool {
    let groupRect = group.reduce(group[0].rect) { $0.union($1.rect) }
    let lineHeight = max(line.rect.height, 0.005)
    let groupLineHeight = max(group.map(\.rect.height).reduce(0, +) / CGFloat(group.count), 0.005)
    let refHeight = max(lineHeight, groupLineHeight)

    let horizontalOverlap = min(groupRect.maxX, line.rect.maxX) - max(groupRect.minX, line.rect.minX)
    let horizontalGap = max(0, max(groupRect.minX - line.rect.maxX, line.rect.minX - groupRect.maxX))
    let verticalGap = max(0, max(groupRect.minY - line.rect.maxY, line.rect.minY - groupRect.maxY))

    if (horizontalOverlap > 0 || horizontalGap <= refHeight * 0.8) && verticalGap <= refHeight * 1.2 {
      return true
    }

    let bothVerticalCjk = containsCjkOrKanaOrHangul(line.text) &&
      group.contains { containsCjkOrKanaOrHangul($0.text) } &&
      line.rect.height > line.rect.width * 1.2
    if bothVerticalCjk {
      let verticalOverlap = min(groupRect.maxY, line.rect.maxY) - max(groupRect.minY, line.rect.minY)
      let refWidth = max(line.rect.width, groupRect.width / CGFloat(group.count))
      if verticalOverlap > 0 && horizontalGap <= refWidth * 1.1 {
        return true
      }
    }

    return false
  }

  private func detectLanguage(for text: String, pageHasKana: Bool = false) -> String? {
    if text.unicodeScalars.contains(where: isKanaScalar) { return "ja" }
    if text.unicodeScalars.contains(where: isHangulScalar) { return "ko" }
    if pageHasKana && text.unicodeScalars.contains(where: isHanziScalar) { return "ja" }

    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    if let dominant = recognizer.dominantLanguage, dominant != .undetermined {
      return dominant.rawValue
    }

    if text.unicodeScalars.contains(where: isHanziScalar) { return "zh" }
    if text.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) && $0.isASCII }) {
      return "en"
    }
    return nil
  }

  private func translateWithAppleIntelligenceIfAvailable(
    blocks: [OcrBlock],
    targetLanguage: String,
    targetLanguageName: String,
    requireLlm: Bool
  ) async throws -> [Int: String]? {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, macOS 26.0, *) {
      switch SystemLanguageModel.default.availability {
      case .available:
        let session = LanguageModelSession()
        var results: [Int: String] = [:]
        var start = 0
        while start < blocks.count {
          let end = min(start + Self.maxBatchSize, blocks.count)
          let batch = (start..<end).map { ($0, blocks[$0].text) }
          let prompt = buildPrompt(
            blocks: batch,
            targetLanguage: targetLanguage,
            targetLanguageName: targetLanguageName
          )
          let response = try await session.respond(to: prompt)
          let parsed = parseNumberedResponse(
            response.content,
            expectedIndices: start..<end
          )
          for (idx, value) in parsed {
            results[idx] = value
          }
          start = end
        }
        return results
      case .unavailable(let reason):
        if requireLlm {
          switch reason {
          case .modelNotReady:
            throw ChannelFailure(
              code: "MODEL_NOT_DOWNLOADED",
              message: "Apple Intelligence model is still downloading"
            )
          case .appleIntelligenceNotEnabled:
            throw ChannelFailure(
              code: "UNSUPPORTED",
              message: "Apple Intelligence is disabled in System Settings"
            )
          case .deviceNotEligible:
            throw ChannelFailure(
              code: "UNSUPPORTED",
              message: "This device does not support Apple Intelligence"
            )
          @unknown default:
            throw ChannelFailure(
              code: "UNSUPPORTED",
              message: "Apple Intelligence is unavailable"
            )
          }
        }
        return nil
      @unknown default:
        if requireLlm {
          throw ChannelFailure(code: "UNSUPPORTED", message: "Apple Intelligence is unavailable")
        }
        return nil
      }
    }
    #endif

    if requireLlm {
      throw ChannelFailure(
        code: "UNSUPPORTED",
        message: "Apple Intelligence requires iOS 26 or macOS 26"
      )
    }
    return nil
  }

  private func translateWithAppleTranslation(
    blocks: [(Int, OcrBlock)],
    targetLanguage: String
  ) async throws -> [Int: String] {
    #if canImport(Translation) && compiler(>=6.2)
    if #available(iOS 26.0, macOS 26.0, *) {
      let targetLocale = Locale.Language(identifier: targetLanguage)
      let targetPrimary = primarySubtag(targetLanguage)
      let availability = LanguageAvailability()

      var grouped: [String: [(Int, String)]] = [:]
      var results: [Int: String] = [:]

      for (index, block) in blocks {
        guard let sourceTag = block.sourceLanguage, !sourceTag.isEmpty else { continue }
        if primarySubtag(sourceTag) == targetPrimary {
          results[index] = block.text
          continue
        }
        grouped[sourceTag, default: []].append((index, block.text))
      }

      var anySupportedNotInstalled = false

      for (sourceTag, items) in grouped {
        let sourceLocale = Locale.Language(identifier: sourceTag)
        let status = await availability.status(from: sourceLocale, to: targetLocale)
        switch status {
        case .installed:
          let session = TranslationSession(installedSource: sourceLocale, target: targetLocale)
          for (index, text) in items {
            let response = try await session.translate(text)
            let translated = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !translated.isEmpty {
              results[index] = translated
            }
          }
        case .supported:
          anySupportedNotInstalled = true
        case .unsupported:
          continue
        @unknown default:
          continue
        }
      }

      if results.isEmpty && anySupportedNotInstalled {
        throw ChannelFailure(
          code: "MODEL_NOT_DOWNLOADED",
          message: "Download the offline translation language pack in System Settings"
        )
      }

      return results
    }
    #endif

    throw ChannelFailure(
      code: "UNSUPPORTED",
      message: "On-device translation requires Apple Intelligence or iOS/macOS 26 Translation"
    )
  }

  private func buildPrompt(
    blocks: [(Int, String)],
    targetLanguage: String,
    targetLanguageName: String
  ) -> String {
    var lines = [
      "Translate each numbered text region from an image into \(targetLanguageName) (\(targetLanguage)).",
      "Include speech bubbles, captions, and sound effects/onomatopoeia naturally.",
      "Fix obvious OCR errors if needed and produce natural, concise translations.",
      "Return ONLY one line per item in the exact format:",
      "[index] translated text",
      "Do not add commentary.",
      "",
    ]
    for (index, text) in blocks {
      let singleLine = text.replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      lines.append("[\(index)] \(singleLine)")
    }
    return lines.joined(separator: "\n")
  }

  private func parseNumberedResponse(
    _ rawResponse: String,
    expectedIndices: Range<Int>
  ) -> [Int: String] {
    var output: [Int: String] = [:]
    var currentIndex: Int?

    for rawLine in rawResponse.components(separatedBy: .newlines) {
      let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
      if line.isEmpty || line.hasPrefix("```") { continue }

      if let (index, text) = matchNumberedLine(line) {
        if expectedIndices.contains(index) {
          currentIndex = index
          output[index] = text
        }
      } else if let activeIndex = currentIndex {
        let existing = output[activeIndex] ?? ""
        output[activeIndex] = existing.isEmpty ? line : "\(existing) \(line)"
      }
    }

    return output.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.value.isEmpty }
  }

  private func matchNumberedLine(_ line: String) -> (Int, String)? {
    if line.hasPrefix("["),
       let closing = line.firstIndex(of: "]") {
      let indexPart = line[line.index(after: line.startIndex)..<closing]
      if let index = Int(indexPart) {
        let rest = line[line.index(after: closing)...]
          .trimmingCharacters(in: .whitespacesAndNewlines)
        return (index, rest)
      }
    }

    let nsLine = line as NSString
    let pattern = "^(\\d+)[).:\\-]\\s+(.*)$"
    if let regex = try? NSRegularExpression(pattern: pattern),
       let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)),
       match.numberOfRanges >= 3 {
      let indexStr = nsLine.substring(with: match.range(at: 1))
      let textStr = nsLine.substring(with: match.range(at: 2))
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if let index = Int(indexStr) {
        return (index, textStr)
      }
    }

    return nil
  }

  private func primarySubtag(_ tag: String) -> String {
    let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "_", with: "-")
      .lowercased()
    return normalized.split(separator: "-").first.map(String.init) ?? normalized
  }

  private func clampUnit(_ value: Double) -> Double {
    min(1.0, max(0.0, value))
  }

  private func containsCjkOrKanaOrHangul(_ text: String) -> Bool {
    text.unicodeScalars.contains {
      isKanaScalar($0) || isHangulScalar($0) || isHanziScalar($0)
    }
  }

  private func isKanaScalar(_ scalar: UnicodeScalar) -> Bool {
    (0x3040...0x309F).contains(scalar.value) || (0x30A0...0x30FF).contains(scalar.value)
  }

  private func isHangulScalar(_ scalar: UnicodeScalar) -> Bool {
    (0xAC00...0xD7AF).contains(scalar.value) ||
      (0x1100...0x11FF).contains(scalar.value) ||
      (0x3130...0x318F).contains(scalar.value)
  }

  private func isHanziScalar(_ scalar: UnicodeScalar) -> Bool {
    (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x34BF).contains(scalar.value)
  }
}

private struct LoadedImage: Sendable {
  let cgImage: CGImage
  let orientation: CGImagePropertyOrientation
  let displayWidth: Double
  let displayHeight: Double
}

private struct VisionLine: Sendable {
  let rect: CGRect
  let text: String
  let score: Double
}

private struct OcrBlock: Sendable {
  let rect: CGRect
  let text: String
  let sourceLanguage: String?
  let isVertical: Bool
}

private struct ChannelFailure: Error, Sendable {
  let code: String
  let message: String?
}

private final class FlutterResultBox: @unchecked Sendable {
  private let result: FlutterResult

  init(_ result: @escaping FlutterResult) {
    self.result = result
  }

  func succeed(_ value: Any?) {
    DispatchQueue.main.async {
      self.result(value)
    }
  }

  func fail(code: String, message: String?) {
    DispatchQueue.main.async {
      self.result(FlutterError(code: code, message: message, details: nil))
    }
  }
}

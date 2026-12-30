import InkfoldCore
import PencilKit
import Vision

/// Reads handwriting on the iPad itself. Nothing is sent anywhere.
enum HandwritingReader {
    private static let letterPixels = 44.0

    /// A picture of some writing and how its pixels map back to the writing.
    private struct Picture {
        let image: CGImage
        let start: Double
        let scale: Double
    }

    private struct Seen {
        let text: String
        let start: Double
        let end: Double
        let confidence: Float
    }

    /// The words in a run of strokes. `angle` is the slope it was written at, in
    /// radians. A word is clear when the reader is sure of it and it is a known word, or
    /// a name or number read the same way without help from a dictionary.
    static func read(_ strokes: [PKStroke], angle: Double, letterHeight: Double) async -> [ReadWord] {
        guard let picture = drawn(strokes, angle: angle, letterHeight: letterHeight) else { return [] }
        let corrected = words(in: picture, usingDictionary: true)
        guard !corrected.isEmpty else { return [] }
        let known = await knownWords(among: corrected.map { bareWord($0.text) })
        let isSettled = corrected.allSatisfy { $0.confidence > 0.9 && known.contains(bareWord($0.text)) }
        let plain = isSettled ? [] : Set(words(in: picture, usingDictionary: false).map { bareWord($0.text) })
        return corrected.map { word in
            let bare = bareWord(word.text)
            let isKnown = known.contains(bare)
            let isRepeated = plain.contains(bare)
            let isClear = word.confidence > 0.9 ? isKnown || isRepeated && canBeUnknown(word.text) : isKnown && isRepeated
            return ReadWord(text: word.text == "i" ? "I" : word.text, start: word.start, end: word.end, isClear: isClear)
        }
    }

    /// Whether a word may be missing from every dictionary: names, short forms in
    /// capitals and anything with a number in it. Other unknown words are misread ones.
    static func canBeUnknown(_ word: String) -> Bool {
        let letters = word.filter(\.isLetter)
        guard let first = letters.first, !word.contains(where: \.isNumber) else { return true }
        let rest = letters.dropFirst()
        return first.isUppercase && !rest.isEmpty && (rest.allSatisfy(\.isLowercase) || rest.allSatisfy(\.isUppercase))
    }

    /// A word without its punctuation, in small letters.
    private static func bareWord(_ word: String) -> String {
        word.trimmingCharacters(in: .punctuationCharacters).lowercased()
    }

    @MainActor
    private static func knownWords(among words: [String]) -> Set<String> {
        let checker = UITextChecker()
        let languages = ["en_GB", "en_US"] + Locale.preferredLanguages.map { $0.replacingOccurrences(of: "-", with: "_") }
        let usable = languages.filter(UITextChecker.availableLanguages.contains)
        return Set(words.filter { word in
            guard word.contains(where: \.isLetter), word.count > 1 || ["a", "i"].contains(word) else { return false }
            let whole = NSRange(location: 0, length: word.utf16.count)
            return usable.contains { language in
                checker.rangeOfMisspelledWord(in: word, range: whole, startingAt: 0, wrap: false, language: language).location == NSNotFound
            }
        })
    }

    private static let supportedLanguages: [String] = {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? []
    }()

    private static func words(in picture: Picture, usingDictionary: Bool) -> [Seen] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = usingDictionary
        request.recognitionLanguages = languages(from: supportedLanguages)
        guard (try? VNImageRequestHandler(cgImage: picture.image, options: [:]).perform([request])) != nil else { return [] }
        return (request.results ?? []).flatMap { found -> [Seen] in
            guard let best = found.topCandidates(1).first else { return [] }
            let text = best.string
            return text.split(whereSeparator: \.isWhitespace).map { word in
                let box = (try? best.boundingBox(for: word.startIndex..<word.endIndex))?.boundingBox ?? found.boundingBox
                let width = Double(picture.image.width) / picture.scale
                return Seen(
                    text: String(word),
                    start: picture.start + Double(box.minX) * width,
                    end: picture.start + Double(box.maxX) * width,
                    confidence: best.confidence
                )
            }
        }
    }

    /// The person's own languages that both the reader and the pen fonts know,
    /// then English.
    static func languages(from supported: [String], preferred: [String] = Locale.preferredLanguages) -> [String] {
        let written: Set<String> = ["en", "fr", "it", "de", "es", "pt", "nl", "da", "sv", "no", "nb", "nn", "pl", "ro", "cs", "tr", "id", "ms"]
        let code = { (name: String) in String(name.prefix { $0 != "-" && $0 != "_" }) }
        var result: [String] = []
        for language in preferred.map(code) + ["en"] where written.contains(language) {
            if let match = supported.first(where: { code($0) == language }), !result.contains(match) {
                result.append(match)
            }
        }
        return result
    }

    /// The strokes in black on white, turned level and at the size reading works best.
    private static func drawn(_ strokes: [PKStroke], angle: Double, letterHeight: Double) -> Picture? {
        guard letterHeight > 0 else { return nil }
        let scale = letterPixels / letterHeight
        let level = CGAffineTransform(rotationAngle: CGFloat(-angle)).concatenating(CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale)))
        let paths = strokes.map { stroke in
            stroke.path.interpolatedPoints(by: .distance(1)).map { $0.location.applying(stroke.transform.concatenating(level)) }
        }.filter { !$0.isEmpty }
        guard !paths.isEmpty else { return nil }
        let bounds = StrokeGeometry.annotationBounds(for: paths.flatMap { $0 }, lineWidth: 0, margin: letterPixels * 1.5).integral
        guard bounds.width < 10_000, bounds.height < 4000 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: bounds.size))
            context.cgContext.translateBy(x: -bounds.minX, y: -bounds.minY)
            UIColor.black.setStroke()
            for points in paths {
                let path = UIBezierPath()
                path.lineWidth = letterPixels * 0.145
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: points[0])
                path.addLine(to: CGPoint(x: points[0].x + 0.1, y: points[0].y))
                points.dropFirst().forEach(path.addLine(to:))
                path.stroke()
            }
        }
        return image.cgImage.map { Picture(image: $0, start: Double(bounds.minX) / scale, scale: scale) }
    }
}

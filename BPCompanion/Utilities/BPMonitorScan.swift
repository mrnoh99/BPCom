import UIKit
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins

/// Systolic / diastolic / pulse read from a photo of a home blood-pressure monitor.
struct BPMonitorReading: Equatable {
    var systolic: Int
    var diastolic: Int
    var pulse: Int?

    var text: String { "\(systolic)/\(diastolic)" + (pulse.map { " · \($0) bpm" } ?? "") }

    /// Plausible human values with systolic above diastolic.
    static func isPlausible(systolic s: Int, diastolic d: Int) -> Bool {
        (60...260).contains(s) && (30...160).contains(d) && s - d >= 10
    }
}

/// What the on-device reading found.
struct BPScanOutcome {
    var reading: BPMonitorReading?
    /// Every number Vision saw (for the "could not read" message), in reading order.
    var seen: [Int] = []
}

/// Reads the display on the device (Apple Vision text recognition): nothing leaves the phone.
/// Home monitors show systolic on top, diastolic below it and the pulse at the bottom, so the
/// numbers are taken in that reading order. Several passes are tried (original, high contrast,
/// inverted; accurate and fast recognition) because seven-segment digits are hard to read.
/// The result is always shown for the person to check.
enum BPMonitorScanner {
    static func scan(_ image: UIImage) async -> BPScanOutcome {
        guard let cg = image.cgImage else { return BPScanOutcome() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) { () -> BPScanOutcome in
            var seenAll: [Int] = []
            for variant in variants(of: cg) {
                for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
                    let ordered = recognise(variant, orientation: orientation, level: level)
                    if seenAll.isEmpty { seenAll = ordered }
                    if let r = pick(ordered) { return BPScanOutcome(reading: r, seen: ordered) }
                }
            }
            return BPScanOutcome(reading: nil, seen: seenAll)
        }.value
    }

    /// The photo as taken, then a grey high-contrast copy, then its negative (light digits on dark).
    private static func variants(of cg: CGImage) -> [CGImage] {
        var out = [cg]
        let ci = CIImage(cgImage: cg)
        let context = CIContext()
        let grey = CIFilter.colorControls()
        grey.inputImage = ci
        grey.saturation = 0
        grey.contrast = 1.8
        grey.brightness = 0
        guard let greyImage = grey.outputImage,
              let greyCG = context.createCGImage(greyImage, from: greyImage.extent) else { return out }
        out.append(greyCG)
        let invert = CIFilter.colorInvert()
        invert.inputImage = greyImage
        if let inverted = invert.outputImage,
           let invertedCG = context.createCGImage(inverted, from: inverted.extent) {
            out.append(invertedCG)
        }
        return out
    }

    /// All numbers in the image, top to bottom, left to right within a line.
    private static func recognise(_ cg: CGImage, orientation: CGImagePropertyOrientation,
                                  level: VNRequestTextRecognitionLevel) -> [Int] {
        let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.02
        try? handler.perform([request])

        var raw: [(value: Int, y: Double, x: Double)] = []
        for o in request.results ?? [] {
            for candidate in o.topCandidates(2) {
                let string = candidate.string
                // Dates and times on the display ("12/24", "08:41") are not measurements.
                if string.range(of: #"\b\d{1,2}\s*[:/]\s*\d{1,2}\b"#, options: .regularExpression) != nil { continue }
                let found = numbers(in: string)
                if found.isEmpty { continue }
                let box = o.boundingBox
                for (i, n) in found.enumerated() {
                    raw.append((n, Double(box.midY), Double(box.minX) + Double(i) * 0.001))
                }
                break   // the first candidate that has numbers is enough
            }
        }
        // Top to bottom (Vision's y grows upwards), left to right within a line.
        return raw.sorted {
            let r0 = Int(($0.y * 25).rounded()), r1 = Int(($1.y * 25).rounded())
            return r0 != r1 ? r0 > r1 : $0.x < $1.x
        }.map { $0.value }
    }

    /// Letters that text recognition often returns for seven-segment digits.
    private static let lookalikes: [Character: Character] = [
        "O": "0", "o": "0", "D": "0", "Q": "0", "I": "1", "l": "1", "|": "1", "i": "1",
        "S": "5", "s": "5", "B": "8", "Z": "2", "z": "2",
    ]

    /// Whole numbers of 2–3 digits in the text; "I28" and "l2O" count as 128 and 120 when the
    /// piece has at least one real digit.
    static func numbers(in s: String) -> [Int] {
        s.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "|") }).compactMap { piece in
            guard (2...3).contains(piece.count),
                  piece.contains(where: { $0.isNumber }),
                  piece.allSatisfy({ $0.isNumber || lookalikes[$0] != nil }) else { return nil }
            return Int(String(piece.map { lookalikes[$0] ?? $0 }))
        }
    }

    /// The first systolic/diastolic pair in reading order, then the pulse that follows. When the
    /// layout is unusual, the largest plausible number is systolic and the largest one below it
    /// diastolic.
    static func pick(_ ordered: [Int]) -> BPMonitorReading? {
        guard ordered.count >= 2 else { return nil }
        for i in 0..<(ordered.count - 1) {
            let s = ordered[i], d = ordered[i + 1]
            guard BPMonitorReading.isPlausible(systolic: s, diastolic: d) else { continue }
            var pulse: Int?
            if i + 2 < ordered.count, (30...200).contains(ordered[i + 2]) { pulse = ordered[i + 2] }
            return BPMonitorReading(systolic: s, diastolic: d, pulse: pulse)
        }
        // Any order: systolic = largest, diastolic = largest at least 10 lower.
        let candidates = ordered.filter { (30...260).contains($0) }
        guard let s = candidates.filter({ $0 >= 70 }).max(),
              let d = candidates.filter({ $0 <= s - 10 && $0 >= 40 && $0 <= 160 }).max(),
              BPMonitorReading.isPlausible(systolic: s, diastolic: d) else { return nil }
        let rest = candidates.filter { $0 != s && $0 != d && (30...200).contains($0) }
        return BPMonitorReading(systolic: s, diastolic: d, pulse: rest.first)
    }
}

/// The same job with the user's AI account — only when the button is tapped, after consent.
/// Helps with displays Apple's text recognition cannot read (7-segment digits, glare).
enum AIBPAnalyzer {
    static let prompt = """
    This photo shows the display of a home blood pressure monitor. Read the three numbers: \
    systolic (SYS, the larger top number, mmHg), diastolic (DIA, mmHg) and pulse (PULSE / heart \
    rate, bpm). Ignore the date, time and memory numbers. If a value is not visible or you \
    are not sure, use 0. Never guess.
    """

    static func analyze(jpeg: Data) async throws
        -> (reading: BPMonitorReading, provider: AIProviderType, isFallback: Bool) {
        let (reading, provider, isFallback) = try await AIProviderChain.run { provider in
            let text = try await provider.read(jpeg: jpeg, prompt: prompt, format: .bloodPressure)
            guard let r = parse(text) else { throw AIError.badAnswer("The AI") }
            return r
        }
        return (reading, provider, isFallback)
    }

    static func parse(_ answer: String) -> BPMonitorReading? {
        var s = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}"), start < end {
            s = String(s[start...end])
        }
        guard let data = s.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func num(_ k: String) -> Int { (o[k] as? Int) ?? Int((o[k] as? Double) ?? 0) }
        let sys = num("systolic"), dia = num("diastolic"), pulse = num("pulse")
        guard BPMonitorReading.isPlausible(systolic: sys, diastolic: dia) else { return nil }
        return BPMonitorReading(systolic: sys, diastolic: dia, pulse: (30...220).contains(pulse) ? pulse : nil)
    }
}

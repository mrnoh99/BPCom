import UIKit
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins

/// Systolic / diastolic / pulse read from a photo of a home blood-pressure monitor.
struct BPMonitorReading: Hashable {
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
    /// What the digit reader saw (shown when nothing could be read).
    var debug: String = ""
    /// True when the numbers came from text recognition (less reliable than the digit reader).
    var fromText = false
    /// The first crop and its mask, for sharing when reading fails.
    var debugImage: UIImage?
}

/// Reads the display on the device (Apple Vision text recognition): nothing leaves the phone.
/// Home monitors show systolic on top, diastolic below it and the pulse at the bottom, so the
/// numbers are taken in that reading order. Several passes are tried (original, high contrast,
/// inverted; accurate and fast recognition) because seven-segment digits are hard to read.
/// The result is always shown for the person to check.
enum BPMonitorScanner {
    static func scan(_ image: UIImage) async -> BPScanOutcome {
        guard let cg = upright(image) else { return BPScanOutcome() }
        return await Task.detached(priority: .userInitiated) { () -> BPScanOutcome in
            // 1. Read the bars of the seven-segment digits directly (text recognition often cannot).
            //    Crops: around the SYS / DIA / PULSE labels, and the display-shaped rectangles.
            let labels = labelCrops(of: cg)
            let segmentCrops = labels + displayCrops(of: cg, insets: [0.03, 0.06, 0.09, 0.12], longSide: nil)
            let debugImage = segmentCrops.first.flatMap { SevenSegmentReader.diagnosticImage($0) }
            let debug = "labels \(labels.isEmpty ? "not found" : "found"); " + SevenSegmentReader.describe(segmentCrops)
            if let r = SevenSegmentReader.vote(segmentCrops) {
                return BPScanOutcome(reading: r, seen: [r.systolic, r.diastolic] + (r.pulse.map { [$0] } ?? []), debug: debug, debugImage: debugImage)
            }
            var seenAll: [Int] = []
            // 2. Text recognition on the display, cut out and enlarged, then on the whole photo.
            let candidates = displayCrops(of: cg, insets: [0, 0.07], longSide: 1200) + [cg]
            for candidate in candidates {
                for variant in variants(of: candidate) {
                    for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
                        let ordered = recognise(variant, orientation: .up, level: level)
                        if seenAll.isEmpty { seenAll = ordered }
                        if let r = pick(ordered) { return BPScanOutcome(reading: r, seen: ordered, debug: debug, fromText: true, debugImage: debugImage) }
                    }
                }
            }
            return BPScanOutcome(reading: nil, seen: seenAll, debug: debug, debugImage: debugImage)
        }.value
    }

    /// The image with its orientation applied, so pixel and Vision coordinates agree.
    private static func upright(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up { return image.cgImage }
        let renderer = UIGraphicsImageRenderer(size: image.size, format: {
            let f = UIGraphicsImageRendererFormat.default()
            f.scale = 1
            return f
        }())
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }.cgImage
    }

    /// Rectangles that look like a monitor display (portrait or landscape, not the whole photo),
    /// each cut out with the given margins trimmed (to drop the dark frame).
    private static func displayCrops(of cg: CGImage, insets: [Double], longSide: Int?) -> [CGImage] {
        let width = Double(cg.width), height = Double(cg.height)
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.4
        request.maximumAspectRatio = 1.0
        request.minimumSize = 0.1
        request.minimumConfidence = 0.4
        request.quadratureTolerance = 25
        request.maximumObservations = 16
        try? VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:]).perform([request])

        var out: [CGImage] = []
        // A display is roughly a sixth of the photo: try the rectangles closest to that size first.
        let found = (request.results ?? []).sorted {
            abs(Double($0.boundingBox.width * $0.boundingBox.height) - 0.17)
                < abs(Double($1.boundingBox.width * $1.boundingBox.height) - 0.17)
        }
        for o in found {
            let b = o.boundingBox
            let area = Double(b.width * b.height)
            guard area > 0.03, area < 0.6 else { continue }       // not a speck, not the whole device
            for inset in insets {
                let dx = Double(b.width) * inset * width, dy = Double(b.height) * inset * height
                let rect = CGRect(x: Double(b.minX) * width + dx,
                                  y: (1 - Double(b.maxY)) * height + dy,
                                  width: Double(b.width) * width - 2 * dx,
                                  height: Double(b.height) * height - 2 * dy).integral
                guard let crop = cg.cropping(to: rect) else { continue }
                if let side = longSide { if let big = scaled(crop, longSide: side) { out.append(big) } }
                else { out.append(crop) }
            }
            if out.count >= 24 { break }
        }
        return out
    }

    /// The printed labels (SYS, DIA, PULSE) are easy for text recognition. The digits sit to their
    /// right, in rows at the same heights, so cut out areas of a few sizes there.
    private static func labelCrops(of cg: CGImage) -> [CGImage] {
        let width = Double(cg.width), height = Double(cg.height)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "ja-JP"]
        try? VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:]).perform([request])

        var sys: CGRect?, dia: CGRect?, pulse: CGRect?
        for o in request.results ?? [] {
            guard let text = o.topCandidates(1).first?.string.uppercased() else { continue }
            if text.contains("SYS") || text.contains("最高") { sys = o.boundingBox }
            else if text.contains("DIA") || text.contains("最低") { dia = o.boundingBox }
            else if text.contains("PULSE") || text.contains("PUL") || text.contains("脈拍") { pulse = o.boundingBox }
        }
        guard let s = sys, dia != nil || pulse != nil else { return [] }
        // Pixel space (y down).
        let sysTop = (1 - Double(s.maxY)) * height
        let bottom: Double
        if let p = pulse {
            bottom = (1 - Double(p.minY)) * height
        } else if let d = dia {
            let diaBottom = (1 - Double(d.minY)) * height
            let sysBottom = (1 - Double(s.minY)) * height
            bottom = diaBottom + (diaBottom - sysBottom)
        } else { return [] }
        let span = bottom - sysTop
        guard span > 20 else { return [] }
        var right = Double(s.maxX)
        if let d = dia { right = max(right, Double(d.maxX)) }
        if let p = pulse { right = max(right, Double(p.maxX)) }
        let left = right * width + 0.02 * span

        var out: [CGImage] = []
        for top in [0.2, 0.1, 0.3] {
            for below in [0.3, 0.2, 0.4] {
                for wide in [1.2, 1.0, 1.4] {
                    let rect = CGRect(x: left, y: sysTop - top * span,
                                      width: wide * span, height: span * (1 + top + below)).integral
                        .intersection(CGRect(x: 0, y: 0, width: width, height: height))
                    if rect.width > 20, rect.height > 20, let crop = cg.cropping(to: rect) { out.append(crop) }
                }
            }
        }
        return out
    }

    /// Enlarged (or reduced) so the longer side is `longSide` pixels.
    private static func scaled(_ cg: CGImage, longSide: Int) -> CGImage? {
        let longest = max(cg.width, cg.height)
        guard longest > 0 else { return nil }
        let factor = Double(longSide) / Double(longest)
        let w = max(Int(Double(cg.width) * factor), 1), h = max(Int(Double(cg.height) * factor), 1)
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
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

/// How often a number read from a monitor photo was saved unchanged (accuracy over time).
enum MonitorScanStats {
    private static let d = UserDefaults.standard
    static let keys = ["deviceSaved", "deviceExact", "aiSaved", "aiExact"]

    /// Called when an entry made from a photo is saved: `exact` = nothing was changed by hand.
    static func record(fromDevice: Bool, exact: Bool) {
        let prefix = fromDevice ? "device" : "ai"
        d.set(d.integer(forKey: "monitorScan.\(prefix)Saved") + 1, forKey: "monitorScan.\(prefix)Saved")
        if exact { d.set(d.integer(forKey: "monitorScan.\(prefix)Exact") + 1, forKey: "monitorScan.\(prefix)Exact") }
    }

    static func summary() -> [String] {
        func line(_ name: String, _ prefix: String) -> String? {
            let saved = d.integer(forKey: "monitorScan.\(prefix)Saved")
            guard saved > 0 else { return nil }
            let exact = d.integer(forKey: "monitorScan.\(prefix)Exact")
            return "\(name): \(exact) of \(saved) saved unchanged (\(Int((Double(exact) / Double(saved) * 100).rounded()))%)"
        }
        return [line("Read on the phone", "device"), line("Read by AI", "ai")].compactMap { $0 }
    }

    static func reset() { for k in keys { d.removeObject(forKey: "monitorScan.\(k)") } }
}

import UIKit
import Vision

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

/// Reads the display on the device (Apple Vision text recognition): nothing leaves the phone.
/// Home monitors show systolic on top, diastolic below it and the pulse at the bottom, so the
/// numbers are taken in that reading order. The result is always shown for the person to check.
enum BPMonitorScanner {
    static func scan(_ image: UIImage) async -> BPMonitorReading? {
        guard let cg = image.cgImage else { return nil }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) { () -> BPMonitorReading? in
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            if let supported = try? request.supportedRecognitionLanguages(), supported.contains("en-US") {
                request.recognitionLanguages = ["en-US"]
            }
            try? handler.perform([request])

            var raw: [(value: Int, y: Double, x: Double)] = []
            for o in request.results ?? [] {
                guard let string = o.topCandidates(1).first?.string else { continue }
                // Dates and times on the display ("12/24", "08:41") are not measurements.
                if string.contains(":") || string.contains("/") || string.contains(".") { continue }
                let box = o.boundingBox
                for (i, n) in numbers(in: string).enumerated() {
                    raw.append((n, Double(box.midY), Double(box.minX) + Double(i) * 0.001))
                }
            }
            // Top to bottom (Vision's y grows upwards), left to right within a line.
            let ordered = raw.sorted {
                let r0 = Int(($0.y * 25).rounded()), r1 = Int(($1.y * 25).rounded())
                return r0 != r1 ? r0 > r1 : $0.x < $1.x
            }.map { $0.value }
            return pick(ordered)
        }.value
    }

    /// Whole numbers of 2–3 digits in the text.
    private static func numbers(in s: String) -> [Int] {
        s.split(whereSeparator: { !$0.isNumber }).compactMap { run in
            (2...3).contains(run.count) ? Int(run) : nil
        }
    }

    /// The first systolic/diastolic pair in reading order, then the pulse that follows.
    static func pick(_ ordered: [Int]) -> BPMonitorReading? {
        guard ordered.count >= 2 else { return nil }
        for i in 0..<(ordered.count - 1) {
            let s = ordered[i], d = ordered[i + 1]
            guard BPMonitorReading.isPlausible(systolic: s, diastolic: d) else { continue }
            var pulse: Int?
            if i + 2 < ordered.count, (30...200).contains(ordered[i + 2]) { pulse = ordered[i + 2] }
            return BPMonitorReading(systolic: s, diastolic: d, pulse: pulse)
        }
        return nil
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

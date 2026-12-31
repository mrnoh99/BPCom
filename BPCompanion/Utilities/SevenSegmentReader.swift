import CoreGraphics
import Foundation
import UIKit

/// Reads the seven-segment digits of a home blood-pressure monitor straight from the pixels.
/// Text recognition (Vision) is built for letters and often cannot read these bar-shaped digits,
/// so this finds the dark digit rows, cuts each digit apart and checks which of its seven bars are
/// dark. It runs on a crop that holds the display: several crops and slants are tried and the
/// most frequent plausible answer wins (see `BPMonitorScanner`). Nothing leaves the phone.
enum SevenSegmentReader {
    /// A grey picture, one Float (0…255) per pixel.
    private struct Grid {
        var w: Int
        var h: Int
        var v: [Float]
    }

    /// Row of digits left to right; nil = a digit that could not be decoded.
    typealias Row = [Int?]

    // MARK: Public

    /// The rows of digits (top to bottom) found in `image`, with the digits slanted back by `skew`
    /// (seven-segment displays are italic).
    static func rows(in image: CGImage, skew: Double) -> [Row] {
        rows(in: image, skews: [skew]).first ?? []
    }

    /// The same for several slants; the picture and its mask are worked out only once.
    @_optimize(speed)
    static func rows(in image: CGImage, skews: [Double]) -> [[Row]] {
        guard var grid = grey(image, height: 260) else { return skews.map { _ in [] } }
        let mask = darkMask(&grid)
        return skews.map { decode(mask: mask, w: grid.w, h: grid.h, skew: $0) }
    }

    /// The most frequent plausible reading over the given crops (each tried at two slants), or nil.
    /// Stops early once one answer clearly leads (unless it has a 1 that might be a 7).
    static func vote(_ crops: [CGImage]) -> BPMonitorReading? {
        var counts: [BPMonitorReading: Int] = [:]
        for crop in crops {
            for found in rows(in: crop, skews: [0.07, 0.12]) {
                if let r = reading(from: found) { counts[r, default: 0] += 1 }
            }
            let ranked = counts.sorted { $0.value > $1.value }
            // Clear lead: stop (a result with a 1 needs more votes, as it may be a 7).
            let needed = digits(of: ranked.first?.key ?? BPMonitorReading(systolic: 0, diastolic: 0, pulse: nil)).contains("1") ? 6 : 3
            if let best = ranked.first, best.value >= needed, best.value >= 2 * (ranked.dropFirst().first?.value ?? 0) {
                return best.key
            }
        }
        let ranked = counts.sorted { $0.value > $1.value }
        guard let best = ranked.first, best.value >= 2 else { return nil }
        // Tie with another answer: no decision.
        if let second = ranked.dropFirst().first, second.value == best.value,
           !isSevenVariant(second.key, of: best.key), !isSevenVariant(best.key, of: second.key) { return nil }
        // A 7 whose top bar is faint looks like a 1 (a narrow shape). A 7 is only read when its top
        // bar is seen, a 1 only from the absence of it, so a seen 7 wins over the same number with a 1, even from a single crop.
        for (candidate, _) in ranked where isSevenVariant(candidate, of: best.key) { return candidate }
        return best.key
    }

    private static func digits(of r: BPMonitorReading) -> String {
        "\(r.systolic)|\(r.diastolic)|" + (r.pulse.map(String.init) ?? "-")
    }

    /// `a` is `b` with some 1s read as 7s (and nothing else different).
    private static func isSevenVariant(_ a: BPMonitorReading, of b: BPMonitorReading) -> Bool {
        let x = Array(digits(of: a)), y = Array(digits(of: b))
        guard x.count == y.count, x != y else { return false }
        for (p, q) in zip(x, y) where p != q {
            if !(p == "7" && q == "1") { return false }
        }
        return true
    }

    /// The crop next to the mask the reader works on (white = dark bar), as one picture for diagnosis.
    static func diagnosticImage(_ crop: CGImage) -> UIImage? {
        guard var grid = grey(crop, height: 260) else { return nil }
        let mask = dropBorderBlobs(darkMask(&grid), w: grid.w, h: grid.h)
        var bytes = mask.map { $0 ? UInt8(255) : UInt8(0) }
        let w = grid.w, h = grid.h
        let maskImage: CGImage? = bytes.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
        }
        guard let maskCG = maskImage else { return nil }
        let size = CGSize(width: w * 2 + 10, height: h)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.red.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: crop).draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            UIImage(cgImage: maskCG).draw(in: CGRect(x: w + 10, y: 0, width: w, height: h))
        }
    }

    /// What the reader saw in the first few crops, for the "could not read" message.
    static func describe(_ crops: [CGImage]) -> String {
        var parts: [String] = []
        for crop in crops.prefix(4) {
            let rows = rows(in: crop, skew: 0.07)
            let text = rows.map { row in row.map { $0.map(String.init) ?? "?" }.joined() }.joined(separator: "/")
            parts.append(text.isEmpty ? "-" : text)
        }
        return "\(crops.count) crops: " + parts.joined(separator: " | ")
    }

    /// Systolic on top, diastolic below, pulse last; all rows fully decoded and plausible.
    static func reading(from allRows: [Row]) -> BPMonitorReading? {
        // A small clock or date line can follow the pulse: only the first three rows count.
        let rows = Array(allRows.prefix(3))
        guard rows.count >= 2 else { return nil }
        var numbers: [Int] = []
        for row in rows {
            guard (2...3).contains(row.count) else { return nil }
            var n = 0
            for digit in row {
                guard let d = digit else { return nil }
                n = n * 10 + d
            }
            numbers.append(n)
        }
        guard BPMonitorReading.isPlausible(systolic: numbers[0], diastolic: numbers[1]) else { return nil }
        var pulse: Int?
        if numbers.count == 3 {
            guard (30...200).contains(numbers[2]) else { return nil }
            pulse = numbers[2]
        }
        return BPMonitorReading(systolic: numbers[0], diastolic: numbers[1], pulse: pulse)
    }

    // MARK: Picture to mask

    private static func grey(_ image: CGImage, height: Int) -> Grid? {
        guard image.width > 8, image.height > 8 else { return nil }
        let h = height
        let w = max(Int((Double(image.width) * Double(h) / Double(image.height)).rounded()), 8)
        var bytes = [UInt8](repeating: 0, count: w * h)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        return Grid(w: w, h: h, v: bytes.map { Float($0) })
    }

    /// Mean over a (2r+1) square window, edge pixels repeated (separable box blur).
    @_optimize(speed)
    private static func boxBlur(_ g: [Float], w: Int, h: Int, r: Int) -> [Float] {
        var horizontal = [Float](repeating: 0, count: w * h)
        let width = Float(2 * r + 1)
        for y in 0..<h {
            let row = y * w
            var sum: Float = 0
            for dx in -r...r { sum += g[row + min(max(dx, 0), w - 1)] }
            for x in 0..<w {
                horizontal[row + x] = sum / width
                sum += g[row + min(x + r + 1, w - 1)] - g[row + max(x - r, 0)]
            }
        }
        var out = [Float](repeating: 0, count: w * h)
        for x in 0..<w {
            var sum: Float = 0
            for dy in -r...r { sum += horizontal[min(max(dy, 0), h - 1) * w + x] }
            for y in 0..<h {
                out[y * w + x] = sum / width
                sum += horizontal[min(y + r + 1, h - 1) * w + x] - horizontal[max(y - r, 0) * w + x]
            }
        }
        return out
    }

    /// Pixels clearly darker than their surroundings (the lit bars), as a mask. The background is
    /// the local average with very dark pixels capped, so a dark bar does not pull it down.
    @_optimize(speed)
    private static func darkMask(_ grid: inout Grid) -> [Bool] {
        let w = grid.w, h = grid.h
        // 60th percentile of the grey levels, from a histogram.
        var histogram = [Int](repeating: 0, count: 256)
        for v in grid.v { histogram[min(max(Int(v), 0), 255)] += 1 }
        var seen = 0
        var cap: Float = 255
        for level in 0..<256 {
            seen += histogram[level]
            if Double(seen) >= 0.60 * Double(grid.v.count) { cap = Float(level); break }
        }
        let capped = grid.v.map { min($0, cap) }
        let background = boxBlur(capped, w: w, h: h, r: max(8, Int(0.1 * Double(max(w, h)))))
        var mask = [Bool](repeating: false, count: w * h)
        for i in 0..<(w * h) { mask[i] = grid.v[i] < background[i] * 0.80 }
        return mask
    }

    /// Removes dark shapes that touch the edge of the crop (the display frame).
    @_optimize(speed)
    private static func dropBorderBlobs(_ mask: [Bool], w: Int, h: Int) -> [Bool] {
        var seen = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        func push(_ x: Int, _ y: Int) {
            let i = y * w + x
            if mask[i] && !seen[i] { seen[i] = true; stack.append(i) }
        }
        for y in 0..<h { push(0, y); push(w - 1, y) }
        for x in 0..<w { push(x, 0); push(x, h - 1) }
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            if x > 0 { push(x - 1, y) }
            if x < w - 1 { push(x + 1, y) }
            if y > 0 { push(x, y - 1) }
            if y < h - 1 { push(x, y + 1) }
        }
        var out = mask
        for i in 0..<(w * h) where seen[i] { out[i] = false }
        return out
    }

    // MARK: Mask to digits

    /// Runs where `profile` stays above `threshold`, allowing gaps shorter than `minGap`.
    private static func bands(_ profile: [Int], minGap: Int, minLen: Int, threshold: Int) -> [(Int, Int)] {
        var out: [(Int, Int)] = []
        var start: Int?
        var gap = 0
        var last = 0
        for (i, value) in profile.enumerated() {
            if value > threshold {
                if start == nil { start = i }
                gap = 0
                last = i
            } else if let s = start {
                gap += 1
                if gap >= minGap {
                    if last - s + 1 >= minLen { out.append((s, last)) }
                    start = nil
                    gap = 0
                }
            }
        }
        if let s = start, last - s + 1 >= minLen { out.append((s, last)) }
        return out
    }

    /// Glare or a reflection can join two rows of digits into one tall band. A band much taller
    /// than the first one is cut at the thinnest line near its middle (repeated for three rows).
    private static func splitTallBands(_ input: [(Int, Int)], profile: [Int]) -> [(Int, Int)] {
        guard let first = input.first else { return input }
        let unit = Double(first.1 - first.0 + 1)
        var out: [(Int, Int)] = []
        for band in input {
            let height = band.1 - band.0 + 1
            let parts = Double(height) > 1.6 * unit ? Int((Double(height) / unit).rounded()) : 1
            if parts < 2 { out.append(band); continue }
            var start = band.0
            for part in 1..<min(parts, 3) {
                let target = band.0 + part * height / parts
                let reach = max(Int(0.25 * unit), 2)
                var cut = target
                var thinnest = Int.max
                for y in max(target - reach, start + 3)...max(min(target + reach, band.1 - 3), max(target - reach, start + 3)) {
                    if profile[y] < thinnest { thinnest = profile[y]; cut = y }
                }
                out.append((start, cut - 1))
                start = cut + 1
            }
            out.append((start, band.1))
        }
        return out
    }

    @_optimize(speed)
    private static func decode(mask rawMask: [Bool], w: Int, h: Int, skew: Double) -> [Row] {
        var mask = dropBorderBlobs(rawMask, w: w, h: h)
        let margin = Int(0.04 * Double(min(w, h)))
        for y in 0..<h {
            for x in 0..<w where y < margin || y >= h - margin || x < margin || x >= w - margin {
                mask[y * w + x] = false
            }
        }
        var rowProfile = [Int](repeating: 0, count: h)
        for y in 0..<h {
            var n = 0
            for x in 0..<w where mask[y * w + x] { n += 1 }
            rowProfile[y] = n
        }
        var rowBands = bands(rowProfile, minGap: Int(0.015 * Double(h)) + 1, minLen: Int(0.08 * Double(h)),
                             threshold: Int(0.02 * Double(w)))
        rowBands = splitTallBands(rowBands, profile: rowProfile)
        var result: [Row] = []
        for (y0, y1) in rowBands {
            let bh = y1 - y0 + 1
            // Straighten the italic slant: shift each line left by skew × (distance from the bottom).
            let extra = Int(skew * Double(bh)) + 2
            let dw = w + extra
            var deskewed = [Bool](repeating: false, count: dw * bh)
            for y in 0..<bh {
                let shift = Int((skew * Double(bh - y)).rounded())
                for x in 0..<w where mask[(y0 + y) * w + x] {
                    let nx = x + shift
                    if nx >= 0 && nx < dw { deskewed[y * dw + nx] = true }
                }
            }
            var colProfile = [Int](repeating: 0, count: dw)
            for y in 0..<bh {
                for x in 0..<dw where deskewed[y * dw + x] { colProfile[x] += 1 }
            }
            let colBands = bands(colProfile, minGap: 2, minLen: 3, threshold: 1)
            let edge = Int(0.03 * Double(dw))
            var row: Row = []
            for (x0, x1) in colBands {
                if x0 < edge || x1 > dw - 1 - edge { continue }
                // Vertical extent of this shape.
                var top = -1, bottom = -1, rowsWithInk = 0
                for y in 0..<bh {
                    var any = false
                    for x in x0...x1 where deskewed[y * dw + x] { any = true; break }
                    if any { if top < 0 { top = y }; bottom = y; rowsWithInk += 1 }
                }
                guard top >= 0, Double(rowsWithInk) >= 0.6 * Double(bh) else { continue }
                let cw = x1 - x0 + 1, ch = bottom - top + 1
                if Double(cw) / Double(ch) < 0.38 { row.append(1); continue }
                // Two or three digits that touch (e.g. "88") come out as one wide shape: split it
                // into equal parts, as a digit is about 0.6 as wide as it is tall.
                let parts = max(1, Int((Double(cw) / (0.62 * Double(ch))).rounded()))
                for part in 0..<min(parts, 3) {
                    let px0 = x0 + part * cw / parts, px1 = x0 + (part + 1) * cw / parts
                    row.append(digit(deskewed, stride: dw, x0: px0, y0: top, w: max(px1 - px0, 1), h: ch))
                }
            }
            if !row.isEmpty { result.append(row) }
        }
        return result
    }

    /// Which of the seven bars are dark in this digit's box, looked up as a digit.
    private static func digit(_ m: [Bool], stride: Int, x0: Int, y0: Int, w: Int, h: Int) -> Int? {
        func fraction(_ ax: Double, _ bx: Double, _ ay: Double, _ by: Double) -> Double {
            let xa = Int(ax * Double(w)), xb = max(Int(bx * Double(w)), xa + 1)
            let ya = Int(ay * Double(h)), yb = max(Int(by * Double(h)), ya + 1)
            var on = 0, total = 0
            let yEnd = min(yb, h), xEnd = min(xb, w)
            guard ya < yEnd, xa < xEnd else { return 0 }
            for y in ya..<yEnd {
                for x in xa..<xEnd {
                    total += 1
                    if m[(y0 + y) * stride + x0 + x] { on += 1 }
                }
            }
            return total == 0 ? 0 : Double(on) / Double(total)
        }
        let zones: [(Character, Double, Double, Double, Double)] = [
            ("a", 0.2, 0.8, 0.0, 0.18), ("g", 0.2, 0.8, 0.41, 0.59), ("d", 0.2, 0.8, 0.82, 1.0),
            ("f", 0.0, 0.25, 0.12, 0.46), ("b", 0.75, 1.0, 0.12, 0.46),
            ("e", 0.0, 0.25, 0.54, 0.88), ("c", 0.75, 1.0, 0.54, 0.88),
        ]
        let ordered = zones.sorted(by: { $0.0 < $1.0 })
        let values = ordered.map { fraction($0.1, $0.2, $0.3, $0.4) }
        // Normal threshold first, then a looser and a stricter one for faint or smudged bars.
        for threshold in [0.28, 0.35, 0.22, 0.45] {
            var lit = ""
            for (i, zone) in ordered.enumerated() where values[i] > threshold { lit.append(zone.0) }
            if let d = table[lit] { return d }
        }
        // One bar missing or extra (a bar merged into the frame): accept when only one digit is that close.
        let normal = ordered.enumerated().filter { values[$0.offset] > 0.35 }.map { String($0.element.0) }.joined()
        var near = Set<Int>()
        for flip in "abcdefg" {
            var set = Set(normal)
            if set.contains(flip) { set.remove(flip) } else { set.insert(flip) }
            if let d = table[String(set.sorted())] { near.insert(d) }
        }
        return near.count == 1 ? near.first : nil
    }

    /// Lit bars (alphabetical) → digit.
    private static let table: [String: Int] = [
        "abcdef": 0, "bc": 1, "abdeg": 2, "abcdg": 3, "bcfg": 4, "acdfg": 5, "acdefg": 6,
        "abc": 7, "abcf": 7, "bcf": 7, "abcdefg": 8, "abcdfg": 9, "abcfg": 9,
    ]
}

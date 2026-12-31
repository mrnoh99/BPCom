import SwiftUI
import UIKit
import Vision
import ImageIO

/// What the photo of a meal or a food package tells us.
struct FoodScanResult {
    /// Kinds of food recognised in the picture (Apple's on-device classifier, English names).
    var foods: [String] = []
    /// Text read from labels and packages (brand, product name …), Korean and English.
    var texts: [String] = []
    /// Product found through its barcode.
    var product: Product?

    struct Product {
        var name: String
        var brand: String
        var quantity: String
        var barcode: String
    }

    var isEmpty: Bool { foods.isEmpty && texts.isEmpty && product == nil }
}

/// Reads a photo on the device: food classification, text (OCR) and barcodes (Vision).
/// Only when a barcode is found is its number sent to Open Food Facts (a public product
/// database, no account) to get the product name, brand and package size.
enum FoodScanner {
    static func scan(_ image: UIImage) async -> FoodScanResult {
        guard let cg = image.cgImage else { return FoodScanResult() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)

        let (found, codes) = await Task.detached(priority: .userInitiated) { () -> (FoodScanResult, [String]) in
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
            let classify = VNClassifyImageRequest()
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = true
            if let supported = try? text.supportedRecognitionLanguages() {
                let wanted = ["ko-KR", "en-US"].filter { supported.contains($0) }
                if !wanted.isEmpty { text.recognitionLanguages = wanted }
            }
            let barcode = VNDetectBarcodesRequest()
            try? handler.perform([classify, text, barcode])

            var r = FoodScanResult()

            // Food kinds: confident labels without the generic scene words.
            let generic: Set<String> = [
                "food", "structure", "indoor", "outdoor", "people", "adult", "child", "baby", "sky", "plant",
                "tree", "vehicle", "furniture", "table", "material", "wood processed", "container", "tableware",
                "plate", "bowl", "dish", "cloth", "textile", "text", "document", "label", "paper", "machine",
                "hand", "finger", "skin", "clothing", "screen", "electronics", "kitchen", "countertop",
            ]
            let labels = (classify.results ?? [])
                .filter { $0.hasMinimumRecall(0.01, forPrecision: 0.7) }
                .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
                .filter { !generic.contains($0) }
            r.foods = Array(labels.prefix(6))

            // Text on labels.
            var seen = Set<String>()
            var lines: [String] = []
            for o in text.results ?? [] {
                guard let c = o.topCandidates(1).first, c.confidence > 0.4 else { continue }
                let s = c.string.trimmingCharacters(in: .whitespacesAndNewlines)
                let letters = s.filter { $0.isLetter }.count
                guard s.count >= 2, s.count <= 40, letters >= 2, seen.insert(s.lowercased()).inserted else { continue }
                lines.append(s)
            }
            r.texts = Array(lines.prefix(10))

            // Product barcodes (EAN/UPC are digits only).
            let codes = (barcode.results ?? [])
                .compactMap { $0.payloadStringValue }
                .filter { $0.allSatisfy(\.isNumber) && (8...14).contains($0.count) }
            return (r, codes)
        }.value

        var result = found
        if let code = codes.first { result.product = await lookup(code) }
        return result
    }

    /// Product name, brand and package size from Open Food Facts.
    static func lookup(_ code: String) async -> FoodScanResult.Product? {
        guard var comps = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json") else { return nil }
        comps.queryItems = [URLQueryItem(name: "fields",
                                         value: "product_name,product_name_ko,generic_name,brands,quantity")]
        guard let url = comps.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("BPCompanion/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["status"] as? Int) == 1,
              let p = json["product"] as? [String: Any] else { return nil }

        func str(_ key: String) -> String {
            (p[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        let name = [str("product_name_ko"), str("product_name"), str("generic_name")].first { !$0.isEmpty } ?? ""
        guard !name.isEmpty else { return nil }
        let brand = str("brands").split(separator: ",").first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return FoodScanResult.Product(name: name, brand: brand, quantity: str("quantity"), barcode: code)
    }
}

extension UIImage {
    /// Scaled so the longer side is at most `maxSide` (also bakes in the orientation).
    func resized(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1   // pixels, not points × screen scale (3x more pixels than asked)
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

// MARK: - Camera

/// The system camera (not available on a Mac or a device without a camera).
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

// MARK: - Wrapping chips

/// Lays out small views left to right and wraps to the next line.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

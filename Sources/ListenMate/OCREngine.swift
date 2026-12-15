import Foundation
import Vision
import CoreGraphics

struct OCRResult {
    let text: String
    let lines: [String]
}

/// 使用 Vision 做本地 OCR（英文 + 简体中文），自动按阅读顺序排序。
enum OCREngine {
    static func recognize(cgImage: CGImage, languages: [String] = ["en-US", "zh-Hans"]) throws -> OCRResult {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        guard let observations = request.results else {
            return OCRResult(text: "", lines: [])
        }

        // VN 坐标系原点在左下角：按 y 从大到小（从上到下）排序，同一行内按 x 从左到右
        let sorted = observations.sorted { a, b in
            let ay = a.boundingBox.maxY
            let by = b.boundingBox.maxY
            if abs(ay - by) > 0.010 { return ay > by }
            return a.boundingBox.minX < b.boundingBox.minX
        }

        let lines = sorted.compactMap { $0.topCandidates(1).first?.string }
        return OCRResult(text: lines.joined(separator: "\n"), lines: lines)
    }
}

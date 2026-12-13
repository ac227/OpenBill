import AppKit
import Foundation
import ImageIO
import PDFKit
import Vision

/// Turns a dropped bill into text plus optional page images. Everything here
/// runs locally; only the returned values are sent to the configured endpoint.
public struct DocumentExtractor: Sendable {
    public enum DocumentError: LocalizedError {
        case tooLarge(String, Int64)
        case unsupported(String)
        case unreadable(String)
        case pdfFailed(String)

        public var errorDescription: String? {
            switch self {
            case .tooLarge(let name, let bytes):
                let mb = Double(bytes) / 1_048_576
                return AppLocalization.format("%@ 超过 20MB（%@MB），请先拆分或压缩。", name, String(format: "%.1f", mb))
            case .unsupported(let name):
                return AppLocalization.format("暂不支持 %@ 的文件类型。请使用 CSV、TXT、PDF、图片或 XLSX。", name)
            case .unreadable(let name):
                return AppLocalization.format("无法读取 %@，文件可能已损坏或编码不受支持。", name)
            case .pdfFailed(let name):
                return AppLocalization.format("无法打开 PDF %@。", name)
            }
        }
    }

    public let maxFileSize: Int64
    public let maxTextCharacters: Int
    public let maxImagesPerFile: Int

    public init(
        maxFileSize: Int64 = 20 * 1024 * 1024,
        maxTextCharacters: Int = 60_000,
        maxImagesPerFile: Int = 8
    ) {
        self.maxFileSize = maxFileSize
        self.maxTextCharacters = maxTextCharacters
        self.maxImagesPerFile = maxImagesPerFile
    }

    public func extract(urls: [URL]) throws -> [ExtractedDocument] {
        try urls.map(extract(url:))
    }

    public func extract(url: URL) throws -> ExtractedDocument {
        let name = url.lastPathComponent
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        if let size = values?.fileSize, Int64(size) > maxFileSize {
            throw DocumentError.tooLarge(name, Int64(size))
        }

        let ext = url.pathExtension.lowercased()
        var warnings: [String] = []

        switch ext {
        case "csv", "txt", "tsv", "json", "md", "log", "text":
            return try textDocument(url: url, name: name, warnings: &warnings)
        case "pdf":
            return try pdfDocument(url: url, name: name, warnings: &warnings)
        case "png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tiff", "bmp":
            return try imageDocument(url: url, name: name, warnings: &warnings)
        case "xlsx":
            let text = try XLSXReader.read(url: url)
            return ExtractedDocument(
                fileName: name,
                text: limited(text, name: name, warnings: &warnings),
                warnings: warnings,
                localURL: url
            )
        default:
            if let data = try? Data(contentsOf: url), let decoded = Self.decodeText(data) {
                return ExtractedDocument(
                    fileName: name,
                    text: limited(decoded, name: name, warnings: &warnings),
                    warnings: warnings,
                    localURL: url
                )
            }
            throw DocumentError.unsupported(name)
        }
    }

    // MARK: - Text

    private func textDocument(
        url: URL,
        name: String,
        warnings: inout [String]
    ) throws -> ExtractedDocument {
        guard let data = try? Data(contentsOf: url), let decoded = Self.decodeText(data) else {
            throw DocumentError.unreadable(name)
        }
        return ExtractedDocument(
            fileName: name,
            text: limited(decoded, name: name, warnings: &warnings),
            warnings: warnings,
            localURL: url
        )
    }

    static func decodeText(_ data: Data) -> String? {
        if data.isEmpty { return "" }
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        // 仅在存在 BOM 时按 UTF-16 解码；任意偶数字节数据都能被当成 UTF-16 解出乱码，
        // 会挡住后面的 GB18030 探测。
        let bytes = [UInt8](data.prefix(2))
        if bytes == [0xFF, 0xFE], let text = String(data: data, encoding: .utf16LittleEndian) {
            return text
        }
        if bytes == [0xFE, 0xFF], let text = String(data: data, encoding: .utf16BigEndian) {
            return text
        }
        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        if let text = String(data: data, encoding: gb18030) {
            return text
        }
        if let text = String(data: data, encoding: .isoLatin1) {
            return text
        }
        return nil
    }

    private func limited(_ text: String, name: String, warnings: inout [String]) -> String {
        guard text.count > maxTextCharacters else { return text }
        let half = maxTextCharacters / 2
        warnings.append(
            AppLocalization.format(
                "%@ 内容较长，只发送了前 %lld 和最后 %lld 个字符（共 %lld 字符）。",
                name, half, half, text.count
            )
        )
        return String(text.prefix(half))
            + "\n\n…（中间内容已省略）…\n\n"
            + String(text.suffix(half))
    }

    // MARK: - PDF

    private func pdfDocument(
        url: URL,
        name: String,
        warnings: inout [String]
    ) throws -> ExtractedDocument {
        guard let document = PDFDocument(url: url) else {
            throw DocumentError.pdfFailed(name)
        }

        var textParts: [String] = []
        for index in 0..<document.pageCount {
            if let page = document.page(at: index), let text = page.string, !text.isEmpty {
                textParts.append(text)
            }
        }
        let rawText = textParts.joined(separator: "\n\n")
        if rawText.trimmingCharacters(in: .whitespacesAndNewlines).count < 200 {
            warnings.append(AppLocalization.format("%@ 的文本很少，已把页面渲染成图片发送。", name))
        }

        var images: [AIImage] = []
        let pageCount = min(document.pageCount, maxImagesPerFile)
        for index in 0..<pageCount {
            if let page = document.page(at: index), let image = Self.render(page: page) {
                images.append(image)
            }
        }
        if document.pageCount > maxImagesPerFile {
            warnings.append(
                AppLocalization.format("PDF 共 %lld 页，只发送前 %lld 页图片。", document.pageCount, maxImagesPerFile)
            )
        }

        return ExtractedDocument(
            fileName: name,
            text: limited(rawText, name: name, warnings: &warnings),
            images: images,
            warnings: warnings,
            localURL: url
        )
    }

    private static func render(page: PDFPage) -> AIImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let scale: CGFloat = 1.6
        let width = max(1, Int(bounds.width * scale))
        let height = max(1, Int(bounds.height * scale))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        rep.size = NSSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
        context.cgContext.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: context.cgContext)
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            return nil
        }
        return AIImage(data: data, mimeType: "image/jpeg")
    }

    // MARK: - Images

    private func imageDocument(
        url: URL,
        name: String,
        warnings: inout [String]
    ) throws -> ExtractedDocument {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = Self.thumbnail(from: source) else {
            throw DocumentError.unreadable(name)
        }

        var text = ""
        do {
            text = try Self.recognizeText(in: image)
        } catch {
            warnings.append(AppLocalization.format("%@ 的本地文字识别失败，仍会尝试发送图片。", name))
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            warnings.append(AppLocalization.format("%@ 没有识别出文字，将依赖模型的图片理解。", name))
        }

        guard let data = Self.jpegData(from: image) else {
            throw DocumentError.unreadable(name)
        }
        return ExtractedDocument(
            fileName: name,
            text: limited(text, name: name, warnings: &warnings),
            images: [AIImage(data: data, mimeType: "image/jpeg")],
            warnings: warnings,
            localURL: url
        )
    }

    private static func thumbnail(from source: CGImageSource) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func jpegData(from image: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    private static func recognizeText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en-US"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            // Some systems do not ship the Chinese recognizer; retry with defaults.
            let fallback = VNRecognizeTextRequest()
            fallback.recognitionLevel = .accurate
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try handler.perform([fallback])
            return (fallback.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
        }

        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}

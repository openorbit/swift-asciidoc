// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import SwiftPDF

enum ImageAlignment: String, Codable { case left, center, right }

struct ImageRequest {
    let target: String
    let alt: String
    let width: String?
    let height: String?
    let alignment: ImageAlignment

    init(_ macro: AdocBlockMacro) throws {
        let attributes = macro.meta.attributes.merging(macro.attributes, uniquingKeysWith: { _, new in new })
        guard let target = macro.target, !target.isEmpty,
              Set(attributes.keys).isSubset(of: ["alt", "width", "height", "align", "collect", "order", "captionpos", "captionalign"]), macro.meta.options.isEmpty else {
            throw NativePDFError.unsupported("Block images need a local target and supported dimension, alignment, caption, or collection attributes.")
        }
        guard let alignment = ImageAlignment(rawValue: attributes["align"] ?? "center") else {
            throw NativePDFError.unsupported("Image alignment must be left, center, or right.")
        }
        self.target = target
        alt = attributes["alt"] ?? URL(fileURLWithPath: target).deletingPathExtension().lastPathComponent
        width = attributes["width"]
        height = attributes["height"]
        self.alignment = alignment
    }

    static func points(_ text: String, percentageOf reference: Double? = nil) throws -> Double {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let value: Double
        if raw.hasSuffix("%"), let reference, let percent = Double(raw.dropLast()) {
            value = reference * percent / 100
        } else if raw.hasSuffix("px"), let pixels = Double(raw.dropLast(2).trimmingCharacters(in: .whitespaces)) {
            value = pixels * 0.75
        } else if let pixels = Double(raw) {
            value = pixels * 0.75
        } else {
            value = try PageGeometry.points(raw)
        }
        guard value.isFinite, value > 0 else { throw NativePDFError.invalidPageGeometry }
        return value
    }
}

struct ImageAssetRecord: Codable {
    let key: String
    let sourcePath: String
    let format: String
    let pixelWidth: Int
    let pixelHeight: Int
    let dataFingerprint: String
    let maskFingerprint: String?
}

struct MeasuredImage {
    let assetKey: String
    let width: Double
    let height: Double
    let captionHeight: Double
    var captionGap: Double = 6
    var totalHeight: Double { height + (captionHeight > 0 ? captionGap + captionHeight : 0) }
}

struct PositionedImage: Codable {
    let blockID: Int
    let assetKey: String
    var page: Int
    let column: Int
    var x: Double
    let top: Double
    let width: Double
    let height: Double
    var regionX: Double
    let regionWidth: Double
    let captionTop: Double?
    let captionHeight: Double
    let alignment: ImageAlignment
    let alt: String
    let listItemID: Int?
    let listDepth: Int
    var captionPosition: NativePDFCaptionPolicy.Position = .bottom
    var captionAlignment: NativePDFCaptionPolicy.Alignment? = nil
}

final class ImageCatalog {
    private let directory: URL
    private var keysByURL: [URL: String] = [:]
    private var rasters: [String: PDFImageData] = [:]
    private var metadata: [String: ImageAssetRecord] = [:]
    var records: [ImageAssetRecord] { metadata.values.sorted { $0.key < $1.key } }

    init(document: AdocDocument, sourceURL: URL) throws {
        guard sourceURL.isFileURL else { throw NativePDFError.unsupported("Image source documents must be local files.") }
        let base = sourceURL.deletingLastPathComponent().standardizedFileURL
        let imagesdir = (document.attributes["imagesdir"] ?? nil) ?? ""
        directory = try Self.localURL(imagesdir, relativeTo: base)
    }

    private static func localURL(_ path: String, relativeTo base: URL) throws -> URL {
        guard !path.contains("://"), !path.lowercased().hasPrefix("data:") else {
            throw NativePDFError.unsupported("This renderer reads local files only.")
        }
        if NSString(string: path).isAbsolutePath { return URL(fileURLWithPath: path).standardizedFileURL }
        return base.appendingPathComponent(path).standardizedFileURL
    }

    func raster(for key: String) -> PDFImageData? { rasters[key] }

    func load(_ request: ImageRequest) throws -> ImageAssetRecord {
        let url = try Self.localURL(request.target, relativeTo: directory)
        if let key = keysByURL[url] { return metadata[key]! }
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw NativePDFError.unsupported("Cannot read image at \(url.path): \(error.localizedDescription)") }
        let raster: PDFImageData
        let format: String
        do {
            if data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) {
                guard data.count <= 24 || data[24] != 16 else {
                    throw NativePDFError.unsupported("16-bit PNG color conversion is outside this renderer; use an 8-bit PNG.")
                }
                raster = try PDFImageLoader.png(data); format = "png"
            } else if data.starts(with: [255, 216]) {
                raster = try PDFImageLoader.jpeg(data); format = "jpeg"
            } else {
                throw NativePDFError.unsupported("Only PNG and JPEG block images are supported: \(url.path)")
            }
        } catch { throw NativePDFError.unsupported("Cannot decode PNG/JPEG image at \(url.path): \(error)") }
        let record = ImageAssetRecord(key: raster.key, sourcePath: url.path, format: format,
            pixelWidth: raster.width, pixelHeight: raster.height,
            dataFingerprint: Self.fingerprint(raster.data), maskFingerprint: raster.softMask.map { Self.fingerprint($0.data) })
        keysByURL[url] = raster.key
        rasters[raster.key] = raster
        metadata[raster.key] = record
        return record
    }

    func fit(_ request: ImageRequest, width: Double, maximumHeight: Double, captionHeight: Double, captionGap: Double = 6) throws -> MeasuredImage {
        let asset = try load(request)
        let imageHeight = maximumHeight - (captionHeight > 0 ? captionGap + captionHeight : 0)
        guard width > 0, imageHeight > 0 else { throw NativePDFError.invalidPageGeometry }
        let naturalWidth = Double(asset.pixelWidth) * 0.75
        let naturalHeight = Double(asset.pixelHeight) * 0.75
        let boundWidth = try request.width.map { min(width, try ImageRequest.points($0, percentageOf: width)) } ?? width
        let boundHeight = try request.height.map { min(imageHeight, try ImageRequest.points($0)) } ?? imageHeight
        var scale = min(boundWidth / naturalWidth, boundHeight / naturalHeight)
        if request.width == nil && request.height == nil { scale = min(1, scale) }
        return .init(assetKey: asset.key, width: naturalWidth * scale, height: naturalHeight * scale, captionHeight: captionHeight, captionGap: captionGap)
    }

    static func fingerprint<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }
}

//
//  SupportPictures.swift
//  URnetwork
//
//  The pictures the person picks for support, each made again: what goes is
//  the picture they see and nothing else of the file, neither its name nor
//  where it was taken. A PNG, which keeps a screen's text sharp, or a JPEG
//  where the PNG is past the bound.
//

import Foundation
import ImageIO
import UniformTypeIdentifiers
import URnetworkSdk

/// How a picture is made before it goes to support, within the sdk's bounds
/// (DESIGN-COMPUTE 28.7, 28.14).
struct SupportPictureSettings {
    /// one picture's bytes as sent
    var maxByteCount = Int(SdkSidecarSupportPictureMaxByteCount)
    /// its longest side as sent, in pixels: a tall phone screen's own, so its
    /// text stays readable
    var maxEdge = Int(SdkSidecarSupportPictureMaxEdgePixelCount)
    /// the qualities tried in order where the PNG is past `maxByteCount`
    var jpegQualities = [0.92, 0.80, 0.65]
    /// a thumbnail's longest side, in pixels
    var thumbnailEdge = 320
}

final class SupportPictures: @unchecked Sendable {
    static let shared = SupportPictures(settings: SupportPictureSettings())

    let settings: SupportPictureSettings
    /// the app's own folder of them, in no backup; nil where there is none to
    /// be made
    let directory: URL?

    private let lock = NSLock()
    /// what each open controller names
    private var held: [ObjectIdentifier: Set<String>] = [:]
    /// those a closed one named, for the message that outlives it
    private var kept: Set<String> = []
    /// those no message has had the time to name
    private var fresh: Set<String> = []

    init(settings: SupportPictureSettings) {
        self.settings = settings
        directory = Self.makeDirectory()
    }

    /// The copy of a picture under a name of the app's own; nil for one that
    /// can't be read or made small enough. It takes a while: not on the main
    /// actor.
    func copy(_ data: Data) -> URL? {
        guard let directory, let picture = Self.encode(data, settings: settings) else { return nil }
        let name = "screenshot-\(UUID().uuidString.prefix(8).lowercased()).\(picture.type == .png ? "png" : "jpg")"
        let file = directory.appendingPathComponent(name)
        lock.withLock { _ = fresh.insert(file.path) }
        do {
            try picture.data.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    /// A controller names `paths`, and no more than those. Once nothing is on
    /// its way, the copies nobody names are deleted.
    func hold(_ paths: Set<String>, by owner: AnyObject, isSettled: Bool) {
        lock.withLock {
            let before = held.updateValue(paths, forKey: ObjectIdentifier(owner))
            fresh.subtract(paths)
            guard isSettled else { return }
            kept = []
            if before != paths {
                sweep()
            }
        }
    }

    /// The form shows no pictures and keeps those of the message it took from
    /// the conversation, which goes on with them.
    func holdKept(by owner: AnyObject) {
        lock.withLock { held[ObjectIdentifier(owner)] = kept }
    }

    func release(by owner: AnyObject) {
        lock.withLock {
            kept.formUnion(held.removeValue(forKey: ObjectIdentifier(owner)) ?? [])
        }
    }

    private func sweep() {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        let named = held.values.reduce(kept.union(fresh)) { $0.union($1) }
        let names = Set(named.map { URL(fileURLWithPath: $0).lastPathComponent })
        for file in files where !names.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func makeDirectory() -> URL? {
        do {
            var directory = try FileManager.default
                .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("SupportFiles", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            return directory
        } catch {
            return nil
        }
    }

    // MARK: making one

    struct Encoded {
        let data: Data
        let type: UTType
    }

    static func encode(_ data: Data, settings: SupportPictureSettings) -> Encoded? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = image(of: source, maxEdge: settings.maxEdge)
        else { return nil }
        if let png = encode(image, as: .png, quality: nil), png.count <= settings.maxByteCount {
            return Encoded(data: png, type: .png)
        }
        for quality in settings.jpegQualities {
            if let jpeg = encode(image, as: .jpeg, quality: quality), jpeg.count <= settings.maxByteCount {
                return Encoded(data: jpeg, type: .jpeg)
            }
        }
        return nil
    }

    /// The picture at `path`, decoded no larger than it is shown.
    static func thumbnail(path: String, maxEdge: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return image(of: source, maxEdge: maxEdge)
    }

    /// Turned as the file says it stands, and never made larger.
    private static func image(of source: CGImageSource, maxEdge: Int) -> CGImage? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              0 < width, 0 < height
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxEdge, max(width, height)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func encode(_ image: CGImage, as type: UTType, quality: Double?) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        // the pixels alone: what the file said of itself stays behind
        let options = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, image, options)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

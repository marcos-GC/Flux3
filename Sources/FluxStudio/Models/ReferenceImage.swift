import AppKit
import AVFoundation
import ImageIO
import FluxCore
import UniformTypeIdentifiers

/// Imagen de referencia añadida a la barra de prompt ("Image 1", "Image 2"…).
struct ReferenceImage: Identifiable {
    let id = UUID()
    let sourceURL: URL
    var thumbnail: NSImage?
    var encoded: ImageEncoder.Encoded?
    var error: String?

    var isReady: Bool { encoded != nil }
    var isProcessing: Bool { encoded == nil && error == nil }

    static func isSupported(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) { return true }
        // Sin extensión reconocible (p. ej. una copia temporal): se mira el contenido.
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let identifier = CGImageSourceGetType(source) as String?,
              let type = UTType(identifier) else { return false }
        return type.conforms(to: .image)
    }
}

/// Miniaturas en segundo plano, con caché.
enum ThumbnailLoader {
    /// Caché en memoria con tope (~400 MB de píxeles): las imágenes grandes se sueltan solas.
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 400 * 1024 * 1024
        return cache
    }()

    private static func store(_ image: NSImage, key: NSString) {
        let rep = image.representations.first
        let cost = (rep?.pixelsWide ?? Int(image.size.width)) * (rep?.pixelsHigh ?? Int(image.size.height)) * 4
        cache.setObject(image, forKey: key, cost: max(cost, 1))
    }

    static func load(_ url: URL, maxPixelSize: Int = 512) async -> NSImage? {
        let key = "\(url.path)#\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        if VideoModel.isVideo(url) {
            // Fotograma de vídeo (a medio segundo) como miniatura.
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
            guard let frame = try? await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)) else { return nil }
            let image = NSImage(cgImage: frame.image, size: NSSize(width: frame.image.width, height: frame.image.height))
            store(image, key: key)
            return image
        }
        let image = await Task.detached(priority: .utility) { () -> NSImage? in
            guard let cg = ImageEncoder.thumbnail(fileURL: url, maxPixelSize: maxPixelSize) else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }.value
        if let image { store(image, key: key) }
        return image
    }
}

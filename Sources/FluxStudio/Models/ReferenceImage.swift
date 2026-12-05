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
            // Las miniaturas pequeñas (tira e Historial) se guardan en disco: al abrir la app
            // no hay que volver a decodificar cada imagen a tamaño completo.
            let cached = maxPixelSize <= ThumbnailDiskCache.maxPixelSize ? ThumbnailDiskCache.fileURL(for: url, maxPixelSize: maxPixelSize) : nil
            if let cached, let cg = ThumbnailDiskCache.read(cached) {
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
            guard let cg = ImageEncoder.thumbnail(fileURL: url, maxPixelSize: maxPixelSize) else { return nil }
            if let cached { ThumbnailDiskCache.write(cg, to: cached) }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }.value
        if let image { store(image, key: key) }
        return image
    }
}

/// Miniaturas guardadas en ~/Library/Caches. La clave incluye la fecha y el tamaño del
/// original, así que si el archivo cambia se vuelve a generar sola.
enum ThumbnailDiskCache {
    /// Solo se guardan las miniaturas de la tira y del Historial, no las vistas grandes.
    static let maxPixelSize = 640

    private static let folder: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = caches
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.grupocosmic.fluxstudio", isDirectory: true)
            .appendingPathComponent("miniaturas", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    static func fileURL(for source: URL, maxPixelSize: Int) -> URL? {
        guard let folder,
              let attributes = try? FileManager.default.attributesOfItem(atPath: source.path) else { return nil }
        let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let key = "\(source.path)|\(Int64(modified))|\(size)|\(maxPixelSize)"
        return folder.appendingPathComponent(stableHash(key)).appendingPathExtension("jpg")
    }

    static func read(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    static func write(_ image: CGImage, to file: URL) {
        // Con transparencia (recortes del collage) no se guarda: el JPEG la perdería.
        let opaque: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast]
        guard opaque.contains(image.alphaInfo) else { return }
        guard let destination = CGImageDestinationCreateWithURL(
            file as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        CGImageDestinationFinalize(destination)
    }

    /// FNV-1a de 64 bits: igual en cada arranque (el `hashValue` de Swift cambia cada vez).
    private static func stableHash(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }
}

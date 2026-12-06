import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Máscara en grises (un byte por píxel, filas de arriba abajo). Blanco = objeto.
/// Sirve para saber qué objeto hay bajo un punto, unir máscaras y calcular su caja.
public struct GrayMask: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public private(set) var bytes: [UInt8]

    /// A partir de este valor un píxel cuenta como «dentro».
    public static let insideThreshold: UInt8 = 128

    public init?(width: Int, height: Int, bytes: [UInt8]) {
        guard width > 0, height > 0, bytes.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// Dibuja `image` en grises a `width × height` (por defecto, su tamaño). Lo transparente queda negro.
    public init?(_ image: CGImage, width: Int? = nil, height: Int? = nil) {
        let w = width ?? image.width, h = height ?? image.height
        guard w > 0, h > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: w * h)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        self.width = w
        self.height = h
        self.bytes = buffer
    }

    /// Tamaño con el lado largo ≤ `maxSide` y la misma proporción (nunca amplía).
    public static func fittedSize(width: Int, height: Int, maxSide: Int) -> (width: Int, height: Int) {
        let longSide = max(width, height)
        guard longSide > maxSide, longSide > 0 else { return (max(1, width), max(1, height)) }
        let scale = Double(maxSide) / Double(longSide)
        return (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
    }

    /// Valor en un punto normalizado (0–1 con el origen arriba a la izquierda). Fuera de la imagen, 0.
    public func value(u: Double, v: Double) -> UInt8 {
        guard u >= 0, v >= 0, u <= 1, v <= 1 else { return 0 }
        let x = min(width - 1, Int(u * Double(width)))
        let y = min(height - 1, Int(v * Double(height)))
        return bytes[y * width + x]
    }

    public func contains(u: Double, v: Double) -> Bool {
        value(u: u, v: v) >= Self.insideThreshold
    }

    /// Número de píxeles «dentro».
    public var area: Int {
        var count = 0
        for b in bytes where b >= Self.insideThreshold { count += 1 }
        return count
    }

    /// Caja (en píxeles, origen arriba) de los píxeles con valor mayor que `threshold`; nil si no hay ninguno.
    public func bounds(threshold: UInt8 = 16) -> CGRect? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        bytes.withUnsafeBufferPointer { p in
            for y in 0..<height {
                let row = y * width
                for x in 0..<width where p[row + x] > threshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// Unión (el máximo en cada píxel) con otra máscara del mismo tamaño.
    public func union(_ other: GrayMask) -> GrayMask? {
        guard other.width == width, other.height == height else { return nil }
        var out = bytes
        out.withUnsafeMutableBufferPointer { o in
            other.bytes.withUnsafeBufferPointer { s in
                for i in 0..<o.count where s[i] > o[i] { o[i] = s[i] }
            }
        }
        return GrayMask(width: width, height: height, bytes: out)
    }

    /// Píxeles que están dentro de las dos máscaras (del mismo tamaño; 0 si no coinciden).
    public func overlap(with other: GrayMask) -> Int {
        guard other.width == width, other.height == height else { return 0 }
        var count = 0
        bytes.withUnsafeBufferPointer { a in
            other.bytes.withUnsafeBufferPointer { b in
                for i in 0..<a.count where a[i] >= Self.insideThreshold && b[i] >= Self.insideThreshold { count += 1 }
            }
        }
        return count
    }

    /// Solo 0 o 255.
    public var binarized: GrayMask {
        var copy = self
        copy.bytes = bytes.map { $0 >= Self.insideThreshold ? 255 : 0 }
        return copy
    }

    public func cgImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// PNG en grises (lo que esperan las APIs como máscara).
    public func pngData() -> Data? {
        MaskFill.grayPNG(bytes, width: width, height: height)
    }
}

/// «Separar en capas»: cálculos para convertir objetos de la base en capas y limpiar el hueco.
public enum CollageSplit {
    /// Margen alrededor del objeto al recortar su capa (fracción de su lado largo) y mínimo en píxeles.
    public static let marginFraction = 0.05
    public static let minMargin = 8.0
    /// `dilate_pixels` que se pide a Borrar al limpiar la base (0–25): algo más que el valor por
    /// defecto, para llevarse también el halo y el borde suave del objeto.
    public static let eraseDilate = 16

    /// Rectángulo (en píxeles enteros de la base) que se recorta para la capa de un objeto:
    /// la caja de su máscara con un margen, sin salirse de la imagen. El margen deja sitio para
    /// «Ajustar borde» y «Recuperar». La capa se coloca con este mismo rectángulo como cuadrilátero,
    /// así queda exactamente donde estaba.
    public static func cropRect(bounds: CGRect, imageWidth: Int, imageHeight: Int,
                                marginFraction: Double = marginFraction, minMargin: Double = minMargin) -> CGRect? {
        guard imageWidth > 0, imageHeight > 0, bounds.width > 0, bounds.height > 0 else { return nil }
        let margin = max(minMargin, Double(max(bounds.width, bounds.height)) * marginFraction)
        let image = CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight)
        let rect = bounds.insetBy(dx: -margin, dy: -margin).integral.intersection(image)
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return nil }
        return rect
    }

    /// Índice de la máscara que hay bajo un punto normalizado (0–1). Si hay varias (un objeto
    /// encima de otro o dentro de él), gana la más pequeña: es la más difícil de señalar.
    public static func hitIndex(u: Double, v: Double, masks: [GrayMask], areas: [Int]? = nil) -> Int? {
        var best: Int?
        var bestArea = Int.max
        for (i, mask) in masks.enumerated() where mask.contains(u: u, v: v) {
            let area = areas.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? mask.area
            if area < bestArea {
                best = i
                bestArea = area
            }
        }
        return best
    }

    /// Unión de varias máscaras, todas llevadas a `width × height`.
    public static func union(_ masks: [CGImage], width: Int, height: Int) -> GrayMask? {
        var result: GrayMask?
        for image in masks {
            guard let mask = GrayMask(image, width: width, height: height) else { continue }
            result = result.flatMap { $0.union(mask) } ?? mask
        }
        return result
    }

    /// Máscara para `flux-tools/erase-v1` (blanco = borrar), al tamaño exacto de la imagen que se envía.
    public static func eraseMaskPNG(union: GrayMask, width: Int, height: Int) -> Data? {
        if union.width == width, union.height == height { return union.binarized.pngData() }
        guard let image = union.cgImage(), let scaled = GrayMask(image, width: width, height: height) else { return nil }
        return scaled.binarized.pngData()
    }

    /// Cuánto hay que agrandar la zona al pegar (en píxeles de la base) para cubrir lo que Borrar
    /// ha dilatado en la imagen enviada (`sentWidth` puede ser menor que la base).
    public static func pasteGrow(dilate: Int, baseWidth: Int, sentWidth: Int) -> Int {
        let scale = Double(baseWidth) / Double(max(sentWidth, 1))
        return Int((Double(dilate) * max(scale, 1)).rounded(.up)) + 2
    }

    /// Base limpia: la base original con el resultado de Borrar pegado solo en la zona de los
    /// objetos (agrandada `grow` píxeles y con el borde fundido en `feather`). Fuera de esa zona
    /// la base queda idéntica, píxel a píxel, aunque Borrar haya devuelto otra resolución.
    public static func cleanBase(original: CGImage, erased: CGImage, mask: GrayMask, grow: Int, feather: Int) -> CGImage? {
        guard mask.width == original.width, mask.height == original.height else { return nil }
        let alpha = MaskFill.featheredAlpha(mask: mask.bytes, width: mask.width, height: mask.height,
                                            grow: grow, feather: feather)
        return MaskFill.composite(original: original, generated: erased, alpha: alpha)
    }
}

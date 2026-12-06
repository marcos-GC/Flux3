import CoreGraphics
import Foundation

/// Inpaint dentro del Collage: se envía solo la imagen de una capa (o la base) y del resultado
/// solo se pega la zona pintada sobre esa misma imagen. El resultado es una capa nueva.
public enum CollageInpaint {
    /// Nombre de la capa nueva: «Inpaint – Fondo», «Inpaint – Lámpara»…
    public static func title(for name: String) -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return "Inpaint – \(clean.isEmpty ? "Capa" : clean)"
    }

    /// Opacidad con la que se pega el resultado (0–255 por píxel, `width × height`): la zona pintada,
    /// algo agrandada y con el borde fundido. Mismas medidas que «Pintar y rellenar» de Editar
    /// (pensadas para ~2000 px y ajustadas al tamaño real).
    public static func alpha(strokes: [MaskStroke], inverted: Bool, width: Int, height: Int,
                             grow: Int = MaskFill.defaultGrow, feather: Int = MaskFill.defaultFeather) -> [UInt8] {
        guard width > 0, height > 0 else { return [] }
        let mask = MaskRenderer.renderBitmap(strokes: strokes, inverted: inverted, width: width, height: height)
        guard mask.count == width * height else { return [] }
        let factor = max(Double(max(width, height)) / 2000, 0.25)
        return MaskFill.featheredAlpha(mask: mask, width: width, height: height,
                                       grow: Int((Double(grow) * factor).rounded()),
                                       feather: Int((Double(feather) * factor).rounded()))
    }

    /// La imagen de la capa con el resultado del modelo pegado solo en la zona pintada. Mide lo
    /// mismo que `original` (venga el resultado a la resolución que venga) y fuera de la zona
    /// queda idéntica, píxel a píxel: así la capa nueva ocupa exactamente el sitio de la anterior.
    public static func paste(original: CGImage, generated: CGImage, strokes: [MaskStroke], inverted: Bool) -> CGImage? {
        let a = alpha(strokes: strokes, inverted: inverted, width: original.width, height: original.height)
        guard !a.isEmpty else { return nil }
        return MaskFill.composite(original: original, generated: generated, alpha: a)
    }

    /// Recorte de la capa nueva: el de la capa de origen (blanco = se ve) más la zona rellenada,
    /// para que lo nuevo no quede escondido si se pintó fuera del recorte. nil = todo visible.
    public static func visibleMask(existing: CGImage?, strokes: [MaskStroke], inverted: Bool,
                                   width: Int, height: Int) -> CGImage? {
        guard let existing, let old = GrayMask(existing, width: width, height: height) else { return nil }
        let a = alpha(strokes: strokes, inverted: inverted, width: width, height: height)
        guard let painted = GrayMask(width: width, height: height, bytes: a) else { return existing }
        return old.union(painted)?.cgImage() ?? existing
    }
}

/// Ampliar el lienzo del Collage arrastrando el marco fuera de la base (`flux-tools/outpainting-v1`).
/// Todo son cuentas de píxeles: cuánto se pide, dónde queda la base y cuánto se desplazan las capas
/// para que sigan exactamente en su sitio.
public enum CollageExpand {
    /// Cuánto crece el lienzo por cada lado, en píxeles de la base.
    public struct Insets: Equatable, Sendable {
        public var left: Double
        public var top: Double
        public var right: Double
        public var bottom: Double

        public init(left: Double = 0, top: Double = 0, right: Double = 0, bottom: Double = 0) {
            self.left = left
            self.top = top
            self.right = right
            self.bottom = bottom
        }

        public var isEmpty: Bool { left < 1 && top < 1 && right < 1 && bottom < 1 }

        /// Sin negativos y como mucho `limit` por lado.
        public func clamped(limit: Double) -> Insets {
            func c(_ v: Double) -> Double { min(max(0, v.rounded()), max(0, limit)) }
            return Insets(left: c(left), top: c(top), right: c(right), bottom: c(bottom))
        }

        /// El marco tras arrastrar un tirador `delta` píxeles de la base. `horizontal`/`vertical`:
        /// -1 = lado izquierdo/superior, 1 = derecho/inferior, 0 = ese eje no se mueve.
        public func dragged(horizontal: Int, vertical: Int, by delta: CGVector, limit: Double) -> Insets {
            var next = self
            if horizontal < 0 { next.left -= delta.dx } else if horizontal > 0 { next.right += delta.dx }
            if vertical < 0 { next.top -= delta.dy } else if vertical > 0 { next.bottom += delta.dy }
            return next.clamped(limit: limit)
        }
    }

    /// Límite de la API para el lienzo de Ampliar (4 MP); se deja margen para el redondeo a 16.
    public static let maxRequestPixels = 4_000_000
    static let targetPixels = 3_880_000.0
    /// Precio de Ampliar por megapíxel del lienzo pedido (BFL, 5-12-2026).
    public static let pricePerMegapixel = 0.10
    /// Lo mínimo que cobra BFL por una ampliación en alta calidad, pida lo que pida: el 6-12-2026
    /// cobró 20 créditos tanto por un lienzo de 1,19 MP como por uno de 1,97 MP.
    public static let minimumCost = 0.20
    /// Lo máximo que puede crecer cada lado: el doble del lado correspondiente de la base.
    public static func maxInset(baseSize: CGSize) -> Double { Double(max(baseSize.width, baseSize.height)) }

    /// Lado largo máximo al que hay que enviar la base para que el lienzo pedido no pase de 4 MP
    /// (ni la imagen del máximo habitual de envío).
    public static func sendDimension(baseSize: CGSize, insets: Insets, maxDimension: Int = ImageEncoder.defaultMaxDimension) -> Int {
        let w = Double(baseSize.width), h = Double(baseSize.height)
        guard w > 0, h > 0 else { return maxDimension }
        let total = (w + insets.left + insets.right) * (h + insets.top + insets.bottom)
        let scale = min(1, Double(maxDimension) / max(w, h), (targetPixels / max(total, 1)).squareRoot())
        return max(64, Int((max(w, h) * scale).rounded(.down)))
    }

    public struct Plan: Equatable, Sendable {
        /// `width` y `height` de la petición (píxeles de la imagen enviada; múltiplos de 16).
        public let requestWidth: Int
        public let requestHeight: Int
        /// `reference_offset_x/y`: esquina superior izquierda de la imagen enviada dentro del lienzo pedido.
        public let offsetX: Int
        public let offsetY: Int
        /// Tamaño del lienzo nuevo del collage, en píxeles de la base (a su resolución).
        public let canvasWidth: Int
        public let canvasHeight: Int
        /// Dónde queda la esquina superior izquierda de la base dentro del lienzo nuevo. Es también
        /// lo que hay que sumar a todas las capas para que no se muevan respecto a la foto.
        public let originX: Int
        public let originY: Int

        public var shift: CGVector { CGVector(dx: originX, dy: originY) }
        public var megapixels: Double { Double(requestWidth * requestHeight) / 1_000_000 }
        public var cost: Double { max(CollageExpand.minimumCost, megapixels * CollageExpand.pricePerMegapixel) }
    }

    /// Cuentas de una ampliación. `sentSize` es el tamaño real de la imagen que se envía (la base,
    /// quizá reducida). Lo que sobra por redondear a 16 se añade a la derecha y abajo.
    public static func plan(baseSize: CGSize, insets: Insets, sentSize: CGSize) -> Plan? {
        let w = Double(baseSize.width), h = Double(baseSize.height)
        let sw = Double(sentSize.width), sh = Double(sentSize.height)
        guard w >= 1, h >= 1, sw >= 1, sh >= 1, !insets.isEmpty else { return nil }
        let sx = sw / w, sy = sh / h
        let offsetX = Int((max(0, insets.left) * sx).rounded())
        let offsetY = Int((max(0, insets.top) * sy).rounded())
        let requestWidth = max(64, roundUp16(Int(sw) + offsetX + Int((max(0, insets.right) * sx).rounded())))
        let requestHeight = max(64, roundUp16(Int(sh) + offsetY + Int((max(0, insets.bottom) * sy).rounded())))
        let originX = Int((Double(offsetX) / sx).rounded())
        let originY = Int((Double(offsetY) / sy).rounded())
        // El lienzo nuevo, a la resolución de la base; nunca deja fuera a la propia base.
        let canvasWidth = max(Int((Double(requestWidth) / sx).rounded()), originX + Int(w))
        let canvasHeight = max(Int((Double(requestHeight) / sy).rounded()), originY + Int(h))
        return Plan(requestWidth: requestWidth, requestHeight: requestHeight, offsetX: offsetX, offsetY: offsetY,
                    canvasWidth: canvasWidth, canvasHeight: canvasHeight, originX: originX, originY: originY)
    }

    static func roundUp16(_ v: Int) -> Int { (v + 15) / 16 * 16 }

    /// Una capa tras ampliar: las mismas esquinas, desplazadas lo que se ha movido la base.
    public static func shifted(_ quad: CollageQuad, by plan: Plan) -> CollageQuad {
        quad.translated(by: plan.shift)
    }

    /// La base nueva: el resultado de Ampliar llevado al tamaño del lienzo nuevo, con la base
    /// original pegada encima en su sitio, a su resolución y sin tocar ni un píxel.
    public static func compose(result: CGImage, original: CGImage, plan: Plan) -> CGImage? {
        padded(original, canvasWidth: plan.canvasWidth, canvasHeight: plan.canvasHeight,
               originX: plan.originX, originY: plan.originY, background: result)
    }

    /// `image` colocada en (`originX`, `originY`) de un lienzo de `canvasWidth × canvasHeight`
    /// (origen arriba a la izquierda). El resto es `background` estirado a todo el lienzo o, sin
    /// él, transparente. Sirve también para ver una versión anterior del fondo, más pequeña.
    public static func padded(_ image: CGImage, canvasWidth: Int, canvasHeight: Int, originX: Int, originY: Int,
                              background: CGImage? = nil) -> CGImage? {
        guard canvasWidth > 0, canvasHeight > 0,
              let ctx = CGContext(data: nil, width: canvasWidth, height: canvasHeight, bitsPerComponent: 8,
                                  bytesPerRow: canvasWidth * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if let background {
            ctx.interpolationQuality = .high
            ctx.draw(background, in: CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
        }
        ctx.interpolationQuality = .none
        // El contexto cuenta la y desde abajo.
        let y = canvasHeight - originY - image.height
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: originX, y: y, width: image.width, height: image.height))
        return ctx.makeImage()
    }
}

/// «Mantener el fondo» en «Hacer realista»: el modelo solo puede cambiar la zona de los objetos más
/// un margen (para sombras de contacto, reflejos y bordes) y fuera de ella se pega el collage
/// original, píxel a píxel. Así el punto de vista de la cámara no puede moverse.
public enum CollageKeepBackground {
    /// Margen alrededor de cada objeto, en fracción del lado corto del collage.
    public static let marginFraction = 0.05

    /// Margen (zona que se repinta entera) y fundido del borde, en píxeles, para un lienzo de este tamaño.
    public static func margins(width: Int, height: Int) -> (grow: Int, feather: Int) {
        let short = Double(max(1, min(width, height)))
        let total = max(12, Int((short * marginFraction).rounded()))
        let feather = max(4, total / 3)
        return (total - feather, feather)
    }

    /// Píxeles dentro de algún objeto (255) o fuera (0), `width × height`, fila 0 arriba.
    /// `quads` en píxeles del collage; `scale` los lleva a otro tamaño (p. ej. la imagen que se envía).
    public static func objectMask(quads: [CollageQuad], width: Int, height: Int, scale: Double = 1) -> [UInt8] {
        guard width > 0, height > 0 else { return [] }
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            context.setFillColor(gray: 1, alpha: 1)
            context.setShouldAntialias(false)
            for quad in quads {
                // Core Graphics cuenta la y desde abajo.
                let points = quad.corners.map { CGPoint(x: $0.x * scale, y: Double(height) - $0.y * scale) }
                context.beginPath()
                context.addLines(between: points)
                context.closePath()
                context.fillPath()
            }
        }
        return pixels
    }

    /// Opacidad con la que se pega el resultado: los objetos y su margen, con el borde fundido.
    public static func alpha(quads: [CollageQuad], width: Int, height: Int, scale: Double = 1) -> [UInt8] {
        let mask = objectMask(quads: quads, width: width, height: height, scale: scale)
        guard !mask.isEmpty else { return [] }
        // El margen se calcula en píxeles del collage y se escala igual que los objetos.
        let m = margins(width: Int(Double(width) / scale), height: Int(Double(height) / scale))
        return MaskFill.featheredAlpha(mask: mask, width: width, height: height,
                                       grow: Int((Double(m.grow) * scale).rounded()),
                                       feather: Int((Double(m.feather) * scale).rounded()))
    }

    /// Máscara para FLUX 3.1 (blanco = se repinta), al tamaño exacto de la imagen enviada.
    public static func maskPNG(quads: [CollageQuad], collageWidth: Int, sentWidth: Int, sentHeight: Int) -> Data? {
        guard collageWidth > 0 else { return nil }
        let a = alpha(quads: quads, width: sentWidth, height: sentHeight, scale: Double(sentWidth) / Double(collageWidth))
        return a.isEmpty ? nil : MaskFill.grayPNG(a, width: sentWidth, height: sentHeight)
    }

    /// El collage con el resultado del modelo pegado solo en los objetos y su margen. Mide lo mismo
    /// que el collage, venga el resultado al tamaño que venga.
    public static func paste(collage: CGImage, generated: CGImage, quads: [CollageQuad]) -> CGImage? {
        let a = alpha(quads: quads, width: collage.width, height: collage.height)
        guard !a.isEmpty else { return nil }
        return MaskFill.composite(original: collage, generated: generated, alpha: a)
    }
}

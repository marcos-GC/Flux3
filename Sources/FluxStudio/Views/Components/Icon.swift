import AppKit
import FluxCore
import SwiftUI

/// Icono de la app con el estilo de FLUX Studio de BFL: Lucide (lineal, trazo fino y
/// extremos redondeados). Recibe el nombre del SF Symbol de siempre y dibuja su equivalente
/// de Lucide; si no lo hay, usa el SF Symbol, así nunca falta un icono.
///
/// Se dibuja como imagen-plantilla (vectorial, a la resolución de la pantalla), así que toma
/// el color de `foregroundStyle` y funciona también dentro de menús y selectores de macOS.
struct Icon: View {
    let symbol: String
    var size: CGFloat
    var weight: Font.Weight

    init(_ symbol: String, size: CGFloat = 13, weight: Font.Weight = .regular) {
        self.symbol = symbol
        self.size = size
        self.weight = weight
    }

    var body: some View {
        if symbol == AppIcon.nanoBanana {
            // Nano Banana no tiene icono en Lucide ni en SF Symbols: el plátano, en trazo.
            BananaShape()
                .stroke(style: StrokeStyle(lineWidth: size * (weight == .regular || weight == .light ? 0.09 : 0.11),
                                           lineCap: .round, lineJoin: .round))
                .frame(width: size * 1.15, height: size * 1.15)
                .accessibilityHidden(true)
        } else {
            Self.image(symbol, size: size, weight: weight)
        }
    }

    /// El icono como `Image` a secas: para menús, selectores segmentados y etiquetas de macOS,
    /// que solo muestran imágenes y texto.
    static func image(_ symbol: String, size: CGFloat = 13, weight: Font.Weight = .regular) -> Image {
        if let image = LucideImages.image(symbol: symbol, size: size, weight: weight) {
            return Image(nsImage: image)
        }
        // Sin equivalente en Lucide: el SF Symbol, con el tamaño y grosor pedidos.
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: NSFont.Weight(weight))
        if let symbolImage = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            return Image(nsImage: symbolImage)
        }
        return Image(systemName: symbol)
    }
}

private extension NSFont.Weight {
    init(_ weight: Font.Weight) {
        switch weight {
        case .ultraLight: self = .ultraLight
        case .thin: self = .thin
        case .light: self = .light
        case .medium: self = .medium
        case .semibold: self = .semibold
        case .bold: self = .bold
        case .heavy: self = .heavy
        case .black: self = .black
        default: self = .regular
        }
    }
}

/// Imágenes de Lucide ya dibujadas, por icono, tamaño y grosor.
enum LucideImages {
    /// Grosor de trazo de FLUX Studio (stroke-width 1.75 en la rejilla de 24).
    static let strokeWidth: CGFloat = 1.75

    private static var cache: [String: NSImage] = [:]

    static func image(symbol: String, size: CGFloat, weight: Font.Weight) -> NSImage? {
        guard let lucide = LucideData.symbols[symbol] else { return nil }
        // Un poco mayor que el texto, como en la web (iconos de 16 px junto a texto de 14 px).
        let side = max(8, (size * 1.2).rounded())
        let factor = weightFactor(weight)
        let key = "\(lucide.name)|\(side)|\(factor)|\(lucide.filled)"
        if let cached = cache[key] { return cached }
        guard let path = LucidePath.path(named: lucide.name) else { return nil }

        let scale = side / LucidePath.gridSize
        // En la rejilla de 24: con iconos pequeños el trazo no baja de ~0,9 pt en pantalla.
        let line = max(strokeWidth * factor, 0.9 / scale)
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: scale, y: scale)
            context.setLineWidth(line)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setFillColor(NSColor.black.cgColor)
            if lucide.filled {
                context.addPath(path)
                context.fillPath()
            }
            context.addPath(path)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        cache[key] = image
        return image
    }

    private static func weightFactor(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .ultraLight, .thin: return 0.7
        case .light: return 0.85
        case .medium: return 1.08
        case .semibold: return 1.18
        case .bold, .heavy, .black: return 1.3
        default: return 1
        }
    }
}

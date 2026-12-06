import CoreGraphics
import Foundation

/// Lazo poligonal de la Goma y de Recuperar en las capas del Collage: lados rectos, para recortar
/// con exactitud muebles, marcos, ventanas…
public enum LayerLasso {
    /// Qué parte se borra (o se recupera): lo de dentro del lazo o todo lo de fuera.
    public enum Area: String, CaseIterable, Sendable {
        case inside, outside
    }

    /// La máscara de la capa (gris, blanco = se ve) tras aplicar el lazo. `polygon` en píxeles de la
    /// imagen de la capa, con la y hacia abajo; puede salirse de la imagen. `visible` = recuperar.
    public static func apply(mask: CGImage?, polygon: [CGPoint], width: Int, height: Int,
                             visible: Bool, area: Area) -> CGImage? {
        guard polygon.count >= 3, width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if let mask {
            ctx.draw(mask, in: rect)
        } else {
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(rect)
        }
        // Core Graphics cuenta la y desde abajo.
        let points = polygon.map { CGPoint(x: $0.x, y: CGFloat(height) - $0.y) }
        ctx.setFillColor(gray: visible ? 1 : 0, alpha: 1)
        ctx.beginPath()
        if area == .outside { ctx.addRect(rect.insetBy(dx: -1, dy: -1)) }
        ctx.addLines(between: points)
        ctx.closePath()
        ctx.fillPath(using: area == .outside ? .evenOdd : .winding)
        return ctx.makeImage()
    }

    /// Punto siguiente con ⇧: el lado queda horizontal, vertical o a 45° respecto al anterior.
    public static func snapped(_ point: CGPoint, from last: CGPoint) -> CGPoint {
        let dx = point.x - last.x, dy = point.y - last.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0 else { return point }
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        // Se conserva la proyección sobre la dirección elegida (así el punto no salta de más).
        let along = dx * cos(angle) + dy * sin(angle)
        return CGPoint(x: last.x + along * cos(angle), y: last.y + along * sin(angle))
    }
}

import CoreGraphics
import Foundation

/// Nombres de las capas y de las versiones del fondo del Collage, y dónde entran las capas nuevas.
public enum CollageNaming {
    /// `title` si no está usado; si lo está, «title 2», «title 3»… (sin distinguir mayúsculas).
    /// Si `title` ya acaba en número («Imagen 2»), se sigue esa cuenta («Imagen 3») en vez de
    /// añadirle otro («Imagen 2 2»).
    public static func unique(_ title: String, existing: [String]) -> String {
        let used = Set(existing.map { $0.lowercased() })
        guard used.contains(title.lowercased()) else { return title }
        var stem = title
        var number = 2
        if let space = title.lastIndex(of: " "),
           let last = Int(title[title.index(after: space)...]), last >= 2, last < 10_000 {
            let head = title[..<space].trimmingCharacters(in: .whitespaces)
            if !head.isEmpty {
                stem = head
                number = last + 1
            }
        }
        while used.contains("\(stem) \(number)".lowercased()) { number += 1 }
        return "\(stem) \(number)"
    }

    /// Nombre legible a partir del archivo de una capa, o nil si el nombre no dice nada: los
    /// resultados de la app («flux3-klein_143523_7edcc6d2_1»), capturas con fecha y nombres de cámara.
    public static func friendlyName(fileName: String) -> String? {
        let stem = (fileName as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stem.isEmpty else { return nil }
        let patterns = [
            #"_[0-9]{6}_[0-9a-f]{8}_[0-9]+$"#,          // resultados de FLUX Studio
            #"^(IMG|DSC|DSCF|DSCN|PXL|MVIMG|P)[_-]?[0-9]{3,}"#, // cámaras y móviles
            #"^(?=.*[0-9])[0-9a-fA-F-]{16,}$"#,         // identificadores (con algún dígito)
            #"^(collage|pegada|recorte)_[0-9-]+_[0-9]+"#,
            #"^(captura de pantalla|captura|screenshot|screen shot)\b"#,
        ]
        for pattern in patterns where stem.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            return nil
        }
        return stem.count > 40 ? String(stem.prefix(39)) + "…" : stem
    }

    /// Primera letra en mayúscula, el resto como está.
    public static func capitalizedFirst(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}

extension LayerSeparation {
    /// Ajusta una capa a lo que de verdad se ve en ella. `content` es el rectángulo opaco dentro de
    /// la imagen de la capa (en píxeles, origen arriba) y `rect` dónde está la imagen entera en el
    /// lienzo. Devuelve el recorte en píxeles y su sitio en el lienzo, con un pequeño margen; nil
    /// si ya ocupa (casi) toda la imagen o no hay nada que ajustar.
    public static func fitted(content: CGRect, imageWidth: Int, imageHeight: Int, rect: CGRect,
                              margin: Double = 0.02) -> (crop: CGRect, rect: CGRect)? {
        let w = CGFloat(imageWidth), h = CGFloat(imageHeight)
        guard w >= 1, h >= 1, content.width >= 1, content.height >= 1 else { return nil }
        let pad = (max(content.width, content.height) * CGFloat(margin)).rounded(.up)
        let crop = content.insetBy(dx: -pad, dy: -pad)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        guard crop.width >= 4, crop.height >= 4 else { return nil }
        // Si apenas se gana nada, se deja como está.
        guard crop.width * crop.height < w * h * 0.9 else { return nil }
        let sx = rect.width / w, sy = rect.height / h
        let placed = CGRect(x: rect.minX + crop.minX * sx, y: rect.minY + crop.minY * sy,
                            width: crop.width * sx, height: crop.height * sy)
        return (crop, placed)
    }
}

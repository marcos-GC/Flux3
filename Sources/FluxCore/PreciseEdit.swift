import Foundation

/// Rectángulo en píxeles de la imagen original (origen arriba a la izquierda).
public struct PixelRect: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
}

/// Tipo de región (modo avanzado).
public enum RegionKind: String, CaseIterable, Sendable, Codable {
    /// Cambiar lo que hay dentro de la caja: fila «New» (`from: null`, `tgt_bbox`, `desc`).
    case edit
    /// Crear un elemento nuevo: fila «New» (`from: null`, `src_bbox: null`, `tgt_bbox`, `desc`).
    case new
    /// Mover un elemento: fila «Move» (`src_bbox` origen y `tgt_bbox` destino).
    case move
    /// Quitar un elemento: fila «Remove» (`src_bbox` origen y `tgt_bbox: null`).
    case remove
    /// Mantener la zona sin cambios: fila «Keep» (`src_bbox` igual a `tgt_bbox`).
    case anchor

    public var spanishName: String {
        switch self {
        case .edit: return "Editar"
        case .new: return "Nuevo"
        case .move: return "Mover"
        case .anchor: return "Proteger"
        case .remove: return "Quitar"
        }
    }
}

/// Una región tal como entra en el prompt.
public struct EditRegionSpec: Sendable, Equatable {
    public var number: Int
    public var kind: RegionKind
    /// Caja origen (Editar, Mover, Quitar, Proteger).
    public var source: PixelRect?
    /// Caja destino (Nuevo, Mover).
    public var target: PixelRect?
    public var instruction: String
    /// Posición en `images` de la imagen de referencia de esta región (1, 2…), o nil.
    public var referenceImageIndex: Int?
    /// Cajas duplicadas: la misma instrucción (y la misma referencia) en otros sitios.
    /// Valen para Editar, Nuevo, Quitar y Proteger; en Mover se ignoran.
    public var copies: [PixelRect]

    public init(number: Int, kind: RegionKind = .edit, source: PixelRect? = nil, target: PixelRect? = nil,
                instruction: String, referenceImageIndex: Int? = nil, copies: [PixelRect] = []) {
        self.number = number
        self.copies = copies
        self.kind = kind
        self.source = source
        self.target = target
        self.instruction = instruction
        self.referenceImageIndex = referenceImageIndex
    }

    public var id: String { "region_\(number)" }

    /// Identificador de cada caja: la principal es `region_N` y las copias `region_N_2`, `region_N_3`…
    public func boxID(_ index: Int) -> String { index == 0 ? id : "\(id)_\(index + 1)" }

    /// Si la región aporta algo al prompt (una región de edición sin instrucción no aporta nada).
    public var isUsable: Bool {
        let hasText = !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch kind {
        case .edit: return source != nil && hasText
        case .new: return target != nil && hasText
        case .move: return source != nil && target != nil
        case .anchor, .remove: return source != nil
        }
    }
}

/// Construcción del prompt de "Editar con precisión". Las frases replican la herramienta oficial
/// flux-tools.bfl.ai/precise-editing; las filas de cajas siguen la tabla de la documentación de
/// FLUX 3 Image (docs.bfl.ml, «Edit an image box by box»): Keep, Move y New, con
/// `id`, `from`, `src_bbox`, `tgt_bbox` y `desc` en todas.
public enum PreciseEdit {
    /// Texto para la celda central de la cuadrícula 3×3, tal como lo escribe la herramienta
    /// oficial: "…to the marked area <region_1> in the centre of the frame: …".
    public static let centerWord = "centre of the frame"

    public static let closingSentence =
        "Keep everything else — composition, lighting, other subjects, and style — exactly as in the reference image."

    /// Tamaño mínimo fiable según la documentación (~40×25 px).
    public static let minimumReliableSize = (long: 40.0, short: 25.0)

    /// `[y0, x0, y1, x1]` normalizado a 0–1000 y redondeado.
    public static func bbox(_ r: PixelRect, imageWidth: Double, imageHeight: Double) -> [Int] {
        func n(_ v: Double, _ total: Double) -> Int {
            guard total > 0 else { return 0 }
            return min(1000, max(0, Int((v / total * 1000).rounded())))
        }
        return [n(r.y, imageHeight), n(r.x, imageWidth), n(r.maxY, imageHeight), n(r.maxX, imageWidth)]
    }

    /// Posición en la cuadrícula 3×3 según el centro de la caja.
    public static func position(of r: PixelRect, imageWidth: Double, imageHeight: Double) -> String {
        func third(_ v: Double, _ total: Double) -> Int {
            guard total > 0 else { return 1 }
            let f = v / total
            return f < 1.0 / 3.0 ? 0 : (f < 2.0 / 3.0 ? 1 : 2)
        }
        let row = third(r.midY, imageHeight)
        let col = third(r.midX, imageWidth)
        if row == 1 && col == 1 { return centerWord }
        let rows = ["upper", "middle", "lower"]
        let cols = ["left", "middle", "right"]
        return "\(rows[row]) \(cols[col])"
    }

    /// Avisa de cajas muy pequeñas (elementos de ~40×25 px suelen fallar).
    public static func isTooSmall(_ r: PixelRect) -> Bool {
        max(r.width, r.height) < minimumReliableSize.long || min(r.width, r.height) < minimumReliableSize.short
    }

    /// Una caja tal como la entiende el modelo, antes de escribirla en su formato.
    struct BoxRow: Equatable {
        var id: String
        /// `ref_image_N` de donde sale el elemento, o nil para generarlo en la caja («New»/`target`).
        var from: String?
        var source: PixelRect?
        /// El elemento es la imagen de referencia entera (`src_bbox` = toda la imagen).
        var sourceIsWholeImage = false
        var target: PixelRect?
        /// Quitar el elemento (`tgt_bbox: null`).
        var removes = false
        var desc: String
    }

    /// Frases y cajas de la edición. Es igual para los dos modelos; solo cambian la frase de
    /// apertura, la de cierre y cómo se escriben las cajas.
    static func plan(
        globalInstruction: String, regions: [EditRegionSpec], imageWidth: Double, imageHeight: Double,
        extraReferenceIndices: [Int], opening: String, closing: String
    ) -> (sentences: [String], rows: [BoxRow]) {
        var sentences = [opening]
        let global = globalInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !global.isEmpty {
            sentences.append(endWithPeriod(global))
        }

        var rows: [BoxRow] = []
        for region in regions where region.isUsable {
            let text = quoted(region.instruction)
            let instruction = region.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
            let refClause = region.referenceImageIndex.map { ", using <ref_image_\($0)> as the reference" } ?? ""
            // Fila «New»: genera `desc` en la caja (añade, sustituye o recolorea). Con imagen de
            // referencia, el elemento sale de esa imagen (entera) y va a la caja.
            func newRow(id: String, target: PixelRect) -> BoxRow {
                BoxRow(id: id, from: region.referenceImageIndex.map { "ref_image_\($0)" }, source: nil,
                       sourceIsWholeImage: region.referenceImageIndex != nil, target: target, desc: instruction)
            }
            // Cajas principales más las duplicadas (no en Mover).
            func boxes(_ main: PixelRect) -> [(id: String, rect: PixelRect)] {
                ([main] + region.copies).enumerated().map { (id: region.boxID($0.offset), rect: $0.element) }
            }
            // «<region_1> in the upper left, <region_1_2> in the lower right and <region_1_3> in …»
            func areas(_ list: [(id: String, rect: PixelRect)]) -> String {
                let parts = list.map { "<\($0.id)> in the \(position(of: $0.rect, imageWidth: imageWidth, imageHeight: imageHeight))" }
                guard parts.count > 1 else { return parts.first ?? "" }
                return parts.dropLast().joined(separator: ", ") + " and " + parts.last!
            }
            switch region.kind {
            case .edit:
                let list = boxes(region.source!)
                if list.count == 1 {
                    sentences.append("Apply this edit to the marked area \(areas(list))\(refClause): \(text).")
                } else {
                    sentences.append("Apply this same edit to each of the marked areas \(areas(list))\(refClause): \(text).")
                }
                for box in list { rows.append(newRow(id: box.id, target: box.rect)) }
            case .new:
                let list = boxes(region.target!)
                if list.count == 1 {
                    sentences.append("Add a new element in the marked area \(areas(list))\(refClause): \(text).")
                } else {
                    sentences.append("Add the same new element in each of the marked areas \(areas(list))\(refClause): \(text).")
                }
                for box in list { rows.append(newRow(id: box.id, target: box.rect)) }
            case .move:
                let src = region.source!, tgt = region.target!
                let from = position(of: src, imageWidth: imageWidth, imageHeight: imageHeight)
                let to = position(of: tgt, imageWidth: imageWidth, imageHeight: imageHeight)
                sentences.append("Move the element in the marked area <\(region.id)> from the \(from) to the \(to)"
                    + (instruction.isEmpty ? "." : ": \(quoted(instruction))."))
                rows.append(BoxRow(id: region.id, from: "ref_image_0", source: src, target: tgt,
                                   desc: instruction.isEmpty ? "The element in this area, moved without changing its appearance." : instruction))
            case .remove:
                let list = boxes(region.source!)
                let what = instruction.isEmpty ? "" : ": \(text)"
                if list.count == 1 {
                    sentences.append("Remove the element in the marked area \(areas(list))\(what). Fill the area with what was behind it, removing its shadow and reflection too.")
                } else {
                    sentences.append("Remove the element in each of the marked areas \(areas(list))\(what). Fill each area with what was behind it, removing its shadow and reflection too.")
                }
                for item in list {
                    rows.append(BoxRow(id: item.id, from: "ref_image_0", source: item.rect, target: nil, removes: true,
                                       desc: instruction.isEmpty ? "The element in this area, together with its shadow and reflection." : instruction))
                }
            case .anchor:
                let list = boxes(region.source!)
                if list.count == 1 {
                    sentences.append("Keep the marked area \(areas(list)) unchanged.")
                } else {
                    sentences.append("Keep the marked areas \(areas(list)) unchanged.")
                }
                for item in list {
                    rows.append(BoxRow(id: item.id, from: "ref_image_0", source: item.rect, target: item.rect,
                                       desc: instruction.isEmpty ? "The existing content of this area, kept exactly as it is." : instruction))
                }
            }
        }

        if !extraReferenceIndices.isEmpty {
            let list = extraReferenceIndices.map { "<ref_image_\($0)>" }.joined(separator: ", ")
            sentences.append("Use \(list) as additional reference.")
        }
        sentences.append(closing)
        return (sentences, rows)
    }

    /// Prompt completo que se envía a FLUX 3 Image (con la imagen original en `images[0]`).
    /// Las cajas van al final del prompt como filas JSON en una cuadrícula 0–1000.
    public static func buildPrompt(
        globalInstruction: String,
        regions: [EditRegionSpec],
        imageWidth: Double,
        imageHeight: Double,
        extraReferenceIndices: [Int] = []
    ) -> String {
        let (sentences, rows) = plan(
            globalInstruction: globalInstruction, regions: regions, imageWidth: imageWidth, imageHeight: imageHeight,
            extraReferenceIndices: extraReferenceIndices, opening: "Edit the first reference image.", closing: closingSentence
        )
        var prompt = sentences.joined(separator: " ")
        if !rows.isEmpty {
            let rendered = rows.map { r -> String in
                let source: RowValue
                if r.sourceIsWholeImage {
                    source = .bbox([0, 0, 1000, 1000])
                } else {
                    source = r.source.map { .bbox(bbox($0, imageWidth: imageWidth, imageHeight: imageHeight)) } ?? .null
                }
                let target: RowValue = r.removes ? .null
                    : (r.target.map { .bbox(bbox($0, imageWidth: imageWidth, imageHeight: imageHeight)) } ?? .null)
                return row([
                    ("id", .string(r.id)),
                    ("from", r.from.map { .string($0) } ?? .null),
                    ("src_bbox", source),
                    ("tgt_bbox", target),
                    ("desc", .string(r.desc)),
                ])
            }
            prompt += " [" + rendered.joined(separator: ",") + "]"
        }
        return prompt
    }

    // MARK: - FLUX 3.1

    /// Frase de cierre en FLUX 3.1 (la imagen original se cita como `<ref_image_0>`, como en su documentación).
    public static let closingSentence31 =
        "Keep everything else — composition, lighting, other subjects, and style — exactly as in <ref_image_0>."

    /// Prompt y cajas de FLUX 3.1 Image: las cajas van en el campo `bounding_boxes`, con
    /// coordenadas 0–1, y el prompt las cita con `<id>`.
    public struct Flux31Edit: Equatable, Sendable {
        public var prompt: String
        public var boxes: [Flux31BoundingBox]
        /// Cajas que no caben (la API admite como mucho 32).
        public var droppedBoxes: Int
    }

    /// `[y0, x0, y1, x1]` normalizado a 0–1 con 3 decimales.
    public static func bbox01(_ r: PixelRect, imageWidth: Double, imageHeight: Double) -> [Double] {
        func n(_ v: Double, _ total: Double) -> Double {
            guard total > 0 else { return 0 }
            return min(1, max(0, (v / total * 1000).rounded() / 1000))
        }
        return [n(r.y, imageHeight), n(r.x, imageWidth), n(r.maxY, imageHeight), n(r.maxX, imageWidth)]
    }

    public static func buildFlux31(
        globalInstruction: String,
        regions: [EditRegionSpec],
        imageWidth: Double,
        imageHeight: Double,
        extraReferenceIndices: [Int] = []
    ) -> Flux31Edit {
        let (sentences, rows) = plan(
            globalInstruction: globalInstruction, regions: regions, imageWidth: imageWidth, imageHeight: imageHeight,
            extraReferenceIndices: extraReferenceIndices, opening: "Edit <ref_image_0>.", closing: closingSentence31
        )
        let boxes = rows.map { r in
            Flux31BoundingBox(
                id: r.id,
                desc: r.desc,
                from: r.from ?? "target",
                srcBbox: r.sourceIsWholeImage ? [0, 0, 1, 1]
                    : r.source.map { bbox01($0, imageWidth: imageWidth, imageHeight: imageHeight) },
                tgtBbox: r.target.map { bbox01($0, imageWidth: imageWidth, imageHeight: imageHeight) },
                removes: r.removes
            )
        }
        let limit = ImageModel.maxBoundingBoxes
        return Flux31Edit(prompt: sentences.joined(separator: " "), boxes: Array(boxes.prefix(limit)),
                          droppedBoxes: max(0, boxes.count - limit))
    }

    /// Las cajas de FLUX 3.1 en JSON legible (para «Ver prompt»).
    public static func describe(_ boxes: [Flux31BoundingBox]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return boxes.compactMap { box in
            (try? encoder.encode(box)).flatMap { String(data: $0, encoding: .utf8) }
        }.joined(separator: "\n")
    }

    // MARK: - JSON compacto con el orden de claves de la herramienta oficial

    enum RowValue {
        case string(String)
        case bbox([Int])
        case null
    }

    static func row(_ fields: [(String, RowValue)]) -> String {
        let body = fields.map { key, value -> String in
            let v: String
            switch value {
            case .string(let s): v = jsonString(s)
            case .bbox(let b): v = "[" + b.map(String.init).joined(separator: ",") + "]"
            case .null: v = "null"
            }
            return "\(jsonString(key)):\(v)"
        }.joined(separator: ",")
        return "{\(body)}"
    }

    static func jsonString(_ s: String) -> String {
        let data = (try? JSONEncoder().encode(s)) ?? Data("\"\"".utf8)
        return String(data: data, encoding: .utf8)?.replacingOccurrences(of: "\\/", with: "/") ?? "\"\""
    }

    /// Instrucción entre comillas dobles (las comillas internas pasan a simples).
    static func quoted(_ s: String) -> String {
        "\"" + s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\"", with: "'") + "\""
    }

    static func endWithPeriod(_ s: String) -> String {
        guard let last = s.last else { return s }
        return ".!?".contains(last) ? s : s + "."
    }
}

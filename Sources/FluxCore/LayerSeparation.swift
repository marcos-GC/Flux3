import CoreGraphics
import Foundation

// MARK: - Peticiones y respuestas de fal.ai

/// Imagen devuelta por fal (URL pública del CDN, válida al menos 7 días).
public struct FalImage: Decodable, Equatable, Sendable {
    public let url: String
    public let contentType: String?
    public let width: Int?
    public let height: Int?

    enum CodingKeys: String, CodingKey {
        case url, width, height
        case contentType = "content_type"
    }
}

/// `POST fal-ai/sam-3/image`: segmenta lo que describe `prompt` (una sola cadena por petición).
public struct Sam3Request: Encodable, Equatable, Sendable {
    public var imageURL: String
    public var prompt: String
    /// false = máscaras puras; true (valor por defecto de fal) las aplica sobre la imagen.
    public var applyMask: Bool
    /// Una máscara por cada objeto encontrado (hasta `maxMasks`), no solo la mejor.
    public var returnMultipleMasks: Bool
    public var maxMasks: Int
    public var includeScores: Bool
    public var includeBoxes: Bool
    public var outputFormat: String

    enum CodingKeys: String, CodingKey {
        case prompt
        case imageURL = "image_url"
        case applyMask = "apply_mask"
        case returnMultipleMasks = "return_multiple_masks"
        case maxMasks = "max_masks"
        case includeScores = "include_scores"
        case includeBoxes = "include_boxes"
        case outputFormat = "output_format"
    }

    public init(imageURL: String, prompt: String, maxMasks: Int = 8) {
        self.imageURL = imageURL
        self.prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        self.applyMask = false
        self.returnMultipleMasks = true
        self.maxMasks = min(32, max(1, maxMasks))
        self.includeScores = true
        self.includeBoxes = true
        self.outputFormat = "png"
    }
}

/// Un clic sobre la base en «Elegir», normalizado (0–1, origen arriba a la izquierda).
/// `positive` = es parte del objeto (clic o ⇧-clic); false = no lo es (⌥-clic).
public struct PickPoint: Equatable, Sendable {
    public var u: Double
    public var v: Double
    public var positive: Bool

    public init(u: Double, v: Double, positive: Bool = true) {
        self.u = u
        self.v = v
        self.positive = positive
    }

    /// El punto en píxeles de una imagen de `width` × `height` (dentro de la imagen).
    public func pixel(width: Int, height: Int) -> (x: Int, y: Int) {
        func clamp(_ t: Double, _ size: Int) -> Int {
            guard size > 0, t.isFinite else { return 0 }
            return Swift.min(size - 1, Swift.max(0, Int((t * Double(size)).rounded(.down))))
        }
        return (clamp(u, width), clamp(v, height))
    }
}

/// `POST fal-ai/sam-3/image` con clics en vez de texto: recorta el objeto que hay bajo los puntos.
/// Sin texto (`prompt` vacío) SAM 3 segmenta lo señalado (comprobado el 8-12-2026: un clic sobre un
/// camión devuelve una sola máscara del camión entero, del tamaño de la imagen enviada).
public struct Sam3PointRequest: Encodable, Equatable, Sendable {
    public struct Point: Encodable, Equatable, Sendable {
        public var x: Int
        public var y: Int
        /// 1 = parte del objeto, 0 = fuera de él.
        public var label: Int
        /// Todos los puntos refinan el mismo objeto.
        public var objectID: Int

        enum CodingKeys: String, CodingKey {
            case x, y, label
            case objectID = "object_id"
        }
    }

    public var imageURL: String
    public var prompt: String
    public var pointPrompts: [Point]
    public var applyMask: Bool
    public var returnMultipleMasks: Bool
    public var maxMasks: Int
    public var includeScores: Bool
    public var outputFormat: String

    enum CodingKeys: String, CodingKey {
        case prompt
        case imageURL = "image_url"
        case pointPrompts = "point_prompts"
        case applyMask = "apply_mask"
        case returnMultipleMasks = "return_multiple_masks"
        case maxMasks = "max_masks"
        case includeScores = "include_scores"
        case outputFormat = "output_format"
    }

    /// `width` × `height`: tamaño en píxeles de la imagen que va en `imageURL` (la enviada, que
    /// puede ser más pequeña que la base).
    public init(imageURL: String, points: [PickPoint], width: Int, height: Int) {
        self.imageURL = imageURL
        self.prompt = ""
        self.pointPrompts = points.map { point in
            let p = point.pixel(width: width, height: height)
            return Point(x: p.x, y: p.y, label: point.positive ? 1 : 0, objectID: 1)
        }
        self.applyMask = false
        self.returnMultipleMasks = false
        self.maxMasks = 1
        self.includeScores = true
        self.outputFormat = "png"
    }
}

public struct Sam3Response: Decodable, Equatable, Sendable {
    public let masks: [FalImage]
    public let scores: [Double?]?

    /// Puntuación en la posición `index` de `scores`. Ojo: fal ordena `scores` y `boxes` de mayor
    /// a menor puntuación, que no siempre es el orden de `masks` (comprobado el 5-12-2026).
    public func score(at index: Int) -> Double? {
        guard let scores, scores.indices.contains(index) else { return nil }
        return scores[index]
    }
}

/// `POST bytedance/seedream/v5/pro/layerize` y `bytedance/seedream/v5.5/layerize`.
public struct LayerizeRequest: Encodable, Equatable, Sendable {
    public var imageURL: String
    /// Qué separar (opcional: vacío = el modelo separa los elementos principales).
    public var prompt: String?
    public var imageSize: String
    public var outputFormat: String
    /// Solo Seedream 5.5: máximo de imágenes devueltas, contando la base (2–100).
    public var maxImages: Int?

    enum CodingKeys: String, CodingKey {
        case prompt
        case imageURL = "image_url"
        case imageSize = "image_size"
        case outputFormat = "output_format"
        case maxImages = "max_images"
    }

    public init(imageURL: String, prompt: String, engine: SeparationEngine) {
        self.imageURL = imageURL
        self.prompt = LayerSeparation.layerizePrompt(prompt)
        self.imageSize = "auto"
        self.outputFormat = "png"
        // 5 Pro devuelve como mucho base + 16 capas; a 5.5 (hasta 100) se le pide el mismo tope
        // para que el coste no se dispare.
        self.maxImages = engine == .seedream55 ? LayerSeparation.maxSeedreamLayers + 1 : nil
    }
}

public struct LayerizeResponse: Decodable, Equatable, Sendable {
    public struct BoundingBox: Decodable, Equatable, Sendable {
        /// [izquierda, arriba, derecha, abajo] en píxeles de la base devuelta.
        public let absolute: [Double]?
        /// Lo mismo, normalizado a enteros 0–1000.
        public let normalized: [Double]?
    }

    public struct Layer: Decodable, Equatable, Sendable {
        public let image: FalImage
        /// 0 = la base; después, de abajo arriba. (El ejemplo de la documentación lo omite.)
        public let zIndex: Int?
        /// No viene en la base.
        public let boundingBox: BoundingBox?
        public let name: String?

        enum CodingKeys: String, CodingKey {
            case image, name
            case zIndex = "z_index"
            case boundingBox = "bounding_box"
        }

        public var isBase: Bool { zIndex == 0 || (zIndex == nil && boundingBox == nil) }
    }

    public let layers: [Layer]

    /// La base (fondo reconstruido): `z_index` 0 o, si no viene, la primera sin caja.
    public var base: Layer? { layers.first(where: \.isBase) ?? layers.first }

    /// Las capas separadas, de abajo arriba.
    public var objects: [Layer] {
        guard let base else { return [] }
        return layers.filter { $0 != base }.enumerated()
            .sorted { ($0.element.zIndex ?? $0.offset + 1, $0.offset) < ($1.element.zIndex ?? $1.offset + 1, $1.offset) }
            .map(\.element)
    }
}

/// `POST fal-ai/qwen-image-layered`: descompone la foto en capas RGBA sin que haga falta decir qué
/// separar. Comprobado el 8-12-2026 con un salón de 1338 × 883: devuelve `num_layers` imágenes de
/// 800 × 512 (unos 0,4 MP y otra proporción); la primera es el fondo reconstruido y cada una de las
/// demás, un objeto a lienzo completo sobre transparente. Estiradas al tamaño de la foto encajan con
/// ella (no van recortadas), así que su alfa sirve de máscara sobre los píxeles originales.
public struct QwenLayeredRequest: Encodable, Equatable, Sendable {
    public var imageURL: String
    /// Descripción de la foto (opcional); nil = el modelo la deduce.
    public var prompt: String?
    /// Imágenes devueltas, contando el fondo.
    public var numLayers: Int
    public var outputFormat: String

    enum CodingKeys: String, CodingKey {
        case prompt
        case imageURL = "image_url"
        case numLayers = "num_layers"
        case outputFormat = "output_format"
    }

    public init(imageURL: String, prompt: String, layers: Int) {
        self.imageURL = imageURL
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        self.prompt = clean.isEmpty ? nil : clean
        self.numLayers = LayerSeparation.clampedQwenLayers(layers)
        self.outputFormat = "png"
    }
}

public struct QwenLayeredResponse: Decodable, Equatable, Sendable {
    public let images: [FalImage]

    /// Las capas de objetos (todas menos la primera, que es el fondo reconstruido).
    public var objects: [FalImage] { Array(images.dropFirst()) }
}

// MARK: - Motores de separación por texto

/// Con qué se separa por texto en el Collage.
public enum SeparationEngine: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Devuelve máscaras: las capas conservan los píxeles originales y la base la limpia Borrar.
    case sam3
    /// Devuelven la base reconstruida y las capas ya hechas, todo regenerado por el modelo.
    case seedreamPro
    case seedream55
    /// Qwen Image Layered: encuentra los objetos sin texto y devuelve una capa por cada uno; se usa
    /// su alfa como máscara, así que (como SAM 3) las capas conservan los píxeles originales.
    case qwenLayered
    /// Nano Banana 3 de Google: encuentra los objetos solo y devuelve el fondo reconstruido y una
    /// capa RGBA por objeto, alineadas con la original. No usa fal.ai: va con la clave de Google.
    case nanoBanana

    public var id: String { rawValue }

    /// Lo sirve Google (API de Gemini) en vez de fal.ai.
    public var isGoogle: Bool { self == .nanoBanana }

    /// Modelo de fal.ai, o nil si el motor no es de fal (Nano Banana 3).
    public var endpoint: FalEndpoint? {
        switch self {
        case .nanoBanana: return nil
        case .sam3: return .sam3Image
        case .seedreamPro: return .seedreamLayerizePro
        case .seedream55: return .seedreamLayerize55
        case .qwenLayered: return .qwenImageLayered
        }
    }

    public var displayName: String {
        switch self {
        case .sam3: return "SAM 3"
        case .seedreamPro: return "Seedream 5 Pro"
        case .seedream55: return "Seedream 5.5"
        case .qwenLayered: return "Qwen Layered"
        case .nanoBanana: return "Nano Banana 3"
        }
    }

    /// Las capas y el fondo salen del modelo (pueden no coincidir con la foto original).
    public var regenerates: Bool { self == .seedreamPro || self == .seedream55 || self == .nanoBanana }

    /// Hay que escribir qué buscar (SAM 3). Los demás separan solos; el texto es opcional.
    public var needsPrompts: Bool { self == .sam3 }
}

public enum LayerSeparation {
    /// Seedream 5 Pro devuelve como mucho 16 capas además de la base.
    public static let maxSeedreamLayers = 16
    /// Objetos distintos que se buscan de una vez con SAM 3 (una petición por objeto).
    public static let maxPrompts = 8
    /// Capas que se piden a Qwen Image Layered, contando el fondo (fal admite de 1 a 10).
    public static let qwenLayerRange = 2...10
    public static let defaultQwenLayers = 6

    public static func clampedQwenLayers(_ layers: Int) -> Int {
        Swift.min(qwenLayerRange.upperBound, Swift.max(qwenLayerRange.lowerBound, layers))
    }

    // MARK: Texto

    /// Parte «la mesa y la lámpara» en objetos: SAM 3 admite una sola cadena por petición.
    /// Separa por comas, punto y coma, saltos de línea y por «y», «e», «and», «&»; quita los
    /// artículos iniciales y los repetidos.
    public static func splitPrompts(_ text: String, limit: Int = maxPrompts) -> [String] {
        var normalized = text.replacingOccurrences(of: "\n", with: ",").replacingOccurrences(of: ";", with: ",")
        for joiner in [" y ", " e ", " and ", " & ", " + "] {
            normalized = normalized.replacingOccurrences(of: joiner, with: ",", options: .caseInsensitive)
        }
        let articles: Set<String> = ["el", "la", "los", "las", "un", "una", "unos", "unas", "the", "a", "an"]
        var seen = Set<String>()
        var result: [String] = []
        for piece in normalized.split(separator: ",") {
            var words = piece.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            while let first = words.first, words.count > 1, articles.contains(first.lowercased()) { words.removeFirst() }
            let clean = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ".«»\"' "))
            guard !clean.isEmpty, seen.insert(clean.lowercased()).inserted else { continue }
            result.append(clean)
            if result.count >= limit { break }
        }
        return result
    }

    /// Prompt para Layerize: lo que haya escrito el usuario (si hay algo) y que los nombres de
    /// las capas vengan en español.
    public static func layerizePrompt(_ text: String) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = "Return layer names in Spanish."
        guard !clean.isEmpty else { return names }
        let sentence = ".!?".contains(clean.last!) ? clean : clean + "."
        return "Separate into layers: \(sentence) \(names)"
    }

    /// Nombre de una capa de Layerize. Seedream 5 Pro devuelve nombres cortos en el idioma pedido;
    /// Seedream 5.5 ignora la petición y devuelve descripciones largas en chino (comprobado el
    /// 5-12-2026). Sin un nombre corto y legible, la capa se llama «Capa N».
    public static func layerTitle(name: String?, number: Int, maxLength: Int = 40) -> String {
        let fallback = "Capa \(number)"
        guard let clean = name?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return fallback }
        // Solo alfabeto latino (con acentos) y signos corrientes.
        guard clean.unicodeScalars.allSatisfy({ $0.value < 0x250 || (0x2000...0x206F).contains($0.value) }) else { return fallback }
        return clean.count > maxLength ? String(clean.prefix(maxLength - 1)) + "…" : clean
    }

    /// `data:` URI para el campo `image_url` (fal lo acepta en lugar de una URL).
    public static func dataURI(base64: String, isPNG: Bool) -> String {
        "data:image/\(isPNG ? "png" : "jpeg");base64,\(base64)"
    }

    // MARK: Coste

    public struct Cost: Equatable, Sendable {
        /// En dólares.
        public let min: Double
        public let max: Double

        /// «≈ 0,01 $» o «0,07–0,57 $».
        public var text: String {
            func money(_ v: Double) -> String {
                // Céntimos; por debajo de 0,10 $, milésimas (sin el cero final).
                var s = String(format: v < 0.1 ? "%.3f" : "%.2f", v)
                if v < 0.1, s.hasSuffix("0") { s.removeLast() }
                return s.replacingOccurrences(of: ".", with: ",")
            }
            return max - min < 0.0005 ? "≈ \(money(min)) $" : "\(money(min))–\(money(max)) $"
        }
    }

    /// Precio por petición de SAM 3 (fal, 5-12-2026).
    public static let sam3PerRequest = 0.005
    /// Seedream 5 Pro: por capa generada, según el área de la base devuelta.
    public static let seedreamProPerLayer = (small: 0.03375, large: 0.0675)
    public static let seedreamProAreaLimit = 1536 * 1536
    /// Seedream 5.5: por imagen devuelta (base incluida) más la imagen de entrada.
    public static let seedream55PerImage = (small: 0.03, large: 0.0405)
    public static let seedream55Input = 0.012
    public static let seedream55AreaLimit = 2_610_000
    /// Qwen Image Layered: por imagen devuelta, fondo incluido (fal, 8-12-2026).
    public static let qwenPerImage = 0.05

    /// Coste aproximado antes de lanzar. `objectCount` = objetos escritos (SAM 3: una petición
    /// cada uno); con Qwen, las capas pedidas (fondo incluido). Seedream cobra por capa generada y no se sabe cuántas saldrán: se da el
    /// intervalo entre la base con una capa y el máximo (base + 16).
    public static func estimatedCost(engine: SeparationEngine, objectCount: Int, basePixels: Int) -> Cost {
        switch engine {
        case .sam3:
            let total = Double(Swift.max(1, objectCount)) * sam3PerRequest
            return Cost(min: total, max: total)
        case .seedreamPro:
            let rate = basePixels > seedreamProAreaLimit ? seedreamProPerLayer.large : seedreamProPerLayer.small
            return Cost(min: rate * 2, max: rate * Double(maxSeedreamLayers + 1))
        case .seedream55:
            let rate = basePixels > seedream55AreaLimit ? seedream55PerImage.large : seedream55PerImage.small
            return Cost(min: seedream55Input + rate * 2, max: seedream55Input + rate * Double(maxSeedreamLayers + 1))
        case .qwenLayered:
            let total = Double(clampedQwenLayers(objectCount)) * qwenPerImage
            return Cost(min: total, max: total)
        case .nanoBanana:
            // Cada capa es una imagen de salida (1K o 2K) más el razonamiento: de 2 a 8 objetos.
            let resolution = basePixels > 1_600_000 ? "2k" : "1k"
            return Cost(
                min: NanoBanana.estimatedCost(resolution: resolution, inputImages: 1, outputImages: 3, thoughtTokens: 5_000),
                max: NanoBanana.estimatedCost(resolution: resolution, inputImages: 1,
                                              outputImages: NanoBananaLayers.maxLayers + 1, thoughtTokens: 18_000)
            )
        }
    }

    /// Lo que cuesta (aproximadamente, en dólares) una petición ya hecha: con SAM 3, una búsqueda
    /// por objeto escrito; con Seedream, las capas devueltas más la base; con Qwen, `returnedLayers`
    /// son todas las imágenes devueltas (el fondo incluido).
    public static func spent(engine: SeparationEngine, objectCount: Int, returnedLayers: Int, basePixels: Int) -> Double {
        let images = Double(Swift.max(1, returnedLayers) + 1)
        switch engine {
        case .sam3:
            return Double(Swift.max(1, objectCount)) * sam3PerRequest
        case .seedreamPro:
            return (basePixels > seedreamProAreaLimit ? seedreamProPerLayer.large : seedreamProPerLayer.small) * images
        case .seedream55:
            return seedream55Input + (basePixels > seedream55AreaLimit ? seedream55PerImage.large : seedream55PerImage.small) * images
        case .qwenLayered:
            return Double(Swift.max(1, returnedLayers)) * qwenPerImage
        case .nanoBanana:
            // El importe real sale del consumo que devuelve Google; esto es solo una aproximación.
            return NanoBanana.estimatedCost(resolution: basePixels > 1_600_000 ? "2k" : "1k", inputImages: 1,
                                            outputImages: Int(images), thoughtTokens: 12_000)
        }
    }

    // MARK: Geometría de las capas de Seedream

    /// Dónde va una capa de Seedream en el lienzo del collage. La caja viene en píxeles de la base
    /// que devuelve el modelo (`baseSize`), que puede no medir lo mismo que la nuestra: se lleva a
    /// `canvas` en proporción. Si falta la caja absoluta se usa la normalizada (0–1000).
    public static func canvasRect(box: LayerizeResponse.BoundingBox, baseSize: CGSize, canvas: CGSize) -> CGRect? {
        var unit: [Double]?
        if let a = box.absolute, a.count == 4, baseSize.width > 0, baseSize.height > 0 {
            unit = [a[0] / baseSize.width, a[1] / baseSize.height, a[2] / baseSize.width, a[3] / baseSize.height]
        } else if let n = box.normalized, n.count == 4 {
            unit = n.map { $0 / 1000 }
        }
        guard let u = unit, u[2] > u[0], u[3] > u[1] else { return nil }
        return CGRect(x: u[0] * canvas.width, y: u[1] * canvas.height,
                      width: (u[2] - u[0]) * canvas.width, height: (u[3] - u[1]) * canvas.height)
    }

    /// La documentación no dice si el PNG de cada capa viene recortado a su caja o a lienzo
    /// completo. Se decide por la forma: si mide lo mismo que la base (y la caja es claramente
    /// menor), es a lienzo completo y ocupa todo el lienzo; si no, va dentro de su caja.
    public static func isFullCanvas(layerSize: CGSize, baseSize: CGSize, rect: CGRect, canvas: CGSize) -> Bool {
        guard layerSize.width > 0, layerSize.height > 0, baseSize.width > 0, baseSize.height > 0,
              rect.width > 0, rect.height > 0 else { return false }
        let sameSize = abs(layerSize.width - baseSize.width) <= 2 && abs(layerSize.height - baseSize.height) <= 2
        let boxIsSmaller = rect.width < canvas.width * 0.95 || rect.height < canvas.height * 0.95
        guard sameSize, boxIsSmaller else { return false }
        // Una capa recortada a su caja tiene la proporción de la caja; a lienzo completo, la de la base.
        let layerAspect = layerSize.width / layerSize.height
        let boxAspect = rect.width / rect.height
        let baseAspect = baseSize.width / baseSize.height
        return abs(layerAspect - baseAspect) <= abs(layerAspect - boxAspect)
    }
}

// MARK: - Máscaras devueltas por un modelo

extension GrayMask {
    /// Máscara a partir de una imagen devuelta por un modelo de segmentación, llevada a
    /// `width × height`. Si la imagen tiene transparencia de verdad (un recorte sobre fondo
    /// transparente), la máscara es su alfa; si es opaca (blanco sobre negro), su luminosidad.
    public static func fromModelOutput(_ image: CGImage, width: Int, height: Int) -> GrayMask? {
        guard width > 0, height > 0 else { return nil }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = rgba.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var usesAlpha = false
        var i = 3
        while i < rgba.count {
            if rgba[i] < 250 { usesAlpha = true; break }
            i += 4
        }
        var bytes = [UInt8](repeating: 0, count: width * height)
        for p in 0..<(width * height) {
            let o = p * 4
            if usesAlpha {
                bytes[p] = rgba[o + 3]
            } else {
                // Luminosidad (Rec. 601) con enteros.
                bytes[p] = UInt8((Int(rgba[o]) * 77 + Int(rgba[o + 1]) * 150 + Int(rgba[o + 2]) * 29) >> 8)
            }
        }
        return GrayMask(width: width, height: height, bytes: bytes)
    }

    /// La misma máscara sin los valores por debajo de `threshold`. Las capas de Qwen traen un
    /// velo de alfa muy bajo (1–7) por toda la imagen que, si no, se llevaría píxeles sueltos.
    public func droppingFaint(below threshold: UInt8) -> GrayMask {
        GrayMask(width: width, height: height, bytes: bytes.map { $0 < threshold ? 0 : $0 }) ?? self
    }
}

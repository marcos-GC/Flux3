import Foundation

/// Nano Banana 3 de Google (`gemini-nano-banana-3`), por la API de Gemini (Interactions).
/// Una sola llamada síncrona: `POST /v1beta/interactions`; la imagen vuelve en base64 dentro de la respuesta.
public enum NanoBanana {
    public static let modelID = "gemini-nano-banana-3"
    public static let host = "generativelanguage.googleapis.com"
    public static let apiRevision = "2026-05-20"

    /// Frase que acompaña a las cajas dentro del prompt (mismo formato JSON que FLUX 3): sin ella el
    /// modelo no sabe en qué orden van las coordenadas.
    public static let boxLegend = "Boxes are [ymin, xmin, ymax, xmax] normalized to 0-1000 on the first image; never draw the boxes."

    /// Lado largo máximo de la imagen que se edita con máscara (la API rechaza máscaras mayores de 2K).
    public static let maxMaskDimension = 2048

    /// Tipo MIME de una imagen en base64, por sus primeros bytes.
    public static func mimeType(base64: String) -> String {
        if base64.hasPrefix("iVBOR") { return "image/png" }
        if base64.hasPrefix("UklGR") { return "image/webp" }
        return "image/jpeg"
    }

    /// «1k» → «1K» (valor de `image_size`). Nil si la app no tiene esa resolución en este modelo.
    public static func imageSize(_ resolution: String) -> String? {
        switch resolution.lowercased() {
        case "1k": return "1K"
        case "2k": return "2K"
        case "4k": return "4K"
        case "8k": return "8K"
        default: return nil
        }
    }

    /// Nivel de razonamiento: «Rápido» apenas piensa; «Calidad» planifica antes de dibujar.
    public static func thinkingLevel(_ quality: QualityMode) -> String {
        quality == .fast ? "minimal" : "medium"
    }

    /// Añade la leyenda de las cajas si el prompt lleva filas JSON de cajas (formato de Editar con FLUX 3).
    public static func promptWithBoxLegend(_ prompt: String) -> String {
        guard prompt.contains("\"tgt_bbox\"") || prompt.contains("\"src_bbox\""), !prompt.contains(boxLegend) else { return prompt }
        return prompt + " " + boxLegend
    }

    // MARK: Precio

    /// Dólares por token (precio estándar de la API de Gemini, diciembre de 2026).
    public static let inputTokenPrice = 1.5e-6
    public static let textTokenPrice = 7.5e-6
    public static let imageTokenPrice = 30e-6
    /// Tokens que cuesta cada imagen de entrada.
    public static let inputImageTokens = 1120

    /// Tokens de una imagen de salida a esa resolución.
    public static func outputImageTokens(resolution: String) -> Int {
        switch resolution.lowercased() {
        case "2k": return 1680
        case "4k": return 3780
        case "8k": return 11340
        default: return 1120
        }
    }

    /// Estimación en dólares antes de enviar: imágenes de entrada + imágenes de salida + algo de razonamiento.
    public static func estimatedCost(resolution: String, inputImages: Int = 0, outputImages: Int = 1,
                                     thoughtTokens: Int = 400) -> Double {
        Double(inputImages * inputImageTokens) * inputTokenPrice
            + Double(thoughtTokens) * textTokenPrice
            + Double(outputImages * outputImageTokens(resolution: resolution)) * imageTokenPrice
    }
}

/// Cuerpo de `POST /v1beta/interactions` para Nano Banana 3.
public struct NanoBananaRequest: Encodable, Sendable, Equatable {
    /// Trabajos especiales (`generation_config.image_config.task`).
    public enum Job: String, Sendable { case upscale }

    public var prompt: String
    /// Imágenes en base64 (sin prefijo `data:`). Con máscara, la primera es la que se edita.
    public var images: [String]
    /// Máscara PNG en base64, del tamaño de la primera imagen: blanco = se puede cambiar.
    public var mask: String?
    /// Nil = la decide el modelo (en ediciones, la de la imagen 1).
    public var aspectRatio: String?
    /// «1K», «2K», «4K» u «8K». Nil = por defecto del modelo.
    public var imageSize: String?
    public var outputFormat: ToolOutputFormat
    public var transparentBackground: Bool
    /// «minimal», «medium» o «high». Nil = por defecto del modelo.
    public var thinkingLevel: String?
    /// Deja que el modelo busque en Google (texto e imágenes) antes de generar.
    public var searches: Bool
    /// Pide también texto en la respuesta (p. ej. la lista de capas).
    public var returnsText: Bool
    public var task: Job?

    public init(prompt: String, images: [String] = [], mask: String? = nil, aspectRatio: String? = nil,
                imageSize: String? = "1K", outputFormat: ToolOutputFormat = .jpeg,
                transparentBackground: Bool = false, thinkingLevel: String? = nil, searches: Bool = false,
                returnsText: Bool = false, task: Job? = nil) {
        self.prompt = prompt
        self.images = Array(images.prefix(ImageModel.nanoBanana3.maxReferences))
        self.mask = mask
        self.aspectRatio = aspectRatio.flatMap { ImageModel.nanoBananaAspectRatios.contains($0) ? $0 : nil }
        self.imageSize = imageSize
        // El fondo transparente necesita canal alfa: siempre PNG. WebP no existe en esta API.
        self.outputFormat = transparentBackground || outputFormat == .png ? .png : .jpeg
        self.transparentBackground = transparentBackground
        self.thinkingLevel = thinkingLevel
        self.searches = searches
        self.returnsText = returnsText
        self.task = task
    }

    /// El cuerpo tal como lo espera la API.
    public var json: JSONValue {
        var input: [JSONValue] = []
        for (index, image) in images.enumerated() {
            var part: [String: JSONValue] = [
                "type": .string("image"),
                "mime_type": .string(NanoBanana.mimeType(base64: image)),
                "data": .string(image),
            ]
            if mask != nil, index == 0 {
                part["annotations"] = .array([Self.annotation("base_image")])
            }
            input.append(.object(part))
            if let mask, index == 0 {
                input.append(.object([
                    "type": .string("image"), "mime_type": .string("image/png"), "data": .string(mask),
                    "annotations": .array([Self.annotation("mask")]),
                ]))
            }
        }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { input.append(.object(["type": .string("text"), "text": .string(text)])) }

        var image: [String: JSONValue] = [
            "type": .string("image"),
            "mime_type": .string(outputFormat == .png ? "image/png" : "image/jpeg"),
        ]
        // Con máscara el resultado sale al tamaño de la imagen 1: la API rechaza (400) pedir otro.
        if mask == nil {
            if let aspectRatio { image["aspect_ratio"] = .string(aspectRatio) }
            if let imageSize { image["image_size"] = .string(imageSize) }
        }
        if transparentBackground { image["background"] = .string("transparent") }

        var body: [String: JSONValue] = [
            "model": .string(NanoBanana.modelID),
            "input": .array(input),
            "response_format": returnsText
                ? .array([.object(["type": .string("text")]), .object(image)])
                : .object(image),
        ]
        var config: [String: JSONValue] = [:]
        if let thinkingLevel, task == nil { config["thinking_level"] = .string(thinkingLevel) }
        if let task { config["image_config"] = .object(["task": .string(task.rawValue)]) }
        if !config.isEmpty { body["generation_config"] = .object(config) }
        if searches, task == nil {
            body["tools"] = .array([.object([
                "type": .string("google_search"),
                "search_types": .array([.string("web_search"), .string("image_search")]),
            ])])
        }
        return .object(body)
    }

    private static func annotation(_ reference: String) -> JSONValue {
        .object(["type": .string("image_metadata"), "reference_type": .string(reference)])
    }

    public func encode(to encoder: Encoder) throws {
        try json.encode(to: encoder)
    }

    /// Escalar una imagen (sin prompt): 2K, 4K u 8K.
    public static func upscale(image: String, imageSize: String, outputFormat: ToolOutputFormat = .jpeg) -> NanoBananaRequest {
        NanoBananaRequest(prompt: "", images: [image], imageSize: imageSize, outputFormat: outputFormat, task: .upscale)
    }
}

/// Respuesta de `POST /v1beta/interactions`. Solo se leen las imágenes, el texto y el consumo:
/// los bloques de razonamiento (`signature`, varios MB) se ignoran.
public struct NanoBananaResponse: Decodable, Sendable, Equatable {
    public struct Image: Sendable, Equatable {
        public let mimeType: String
        public let base64: String
        public var data: Data? { Data(base64Encoded: base64, options: .ignoreUnknownCharacters) }
    }

    public struct Usage: Decodable, Sendable, Equatable {
        public var inputTokens = 0
        public var outputTokens = 0
        public var imageOutputTokens = 0
        public var thoughtTokens = 0

        struct Modality: Decodable {
            let modality: String?
            let tokens: Int?
        }

        enum CodingKeys: String, CodingKey {
            case input = "total_input_tokens"
            case output = "total_output_tokens"
            case thought = "total_thought_tokens"
            case outputByModality = "output_tokens_by_modality"
        }

        public init(inputTokens: Int = 0, outputTokens: Int = 0, imageOutputTokens: Int = 0, thoughtTokens: Int = 0) {
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
            self.imageOutputTokens = imageOutputTokens
            self.thoughtTokens = thoughtTokens
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            inputTokens = (try? c.decodeIfPresent(Int.self, forKey: .input)) ?? 0
            outputTokens = (try? c.decodeIfPresent(Int.self, forKey: .output)) ?? 0
            thoughtTokens = (try? c.decodeIfPresent(Int.self, forKey: .thought)) ?? 0
            let modalities = (try? c.decodeIfPresent([Modality].self, forKey: .outputByModality)) ?? []
            imageOutputTokens = modalities.filter { $0.modality == "image" }.reduce(0) { $0 + ($1.tokens ?? 0) }
        }

        /// Importe en dólares: entrada + (razonamiento y texto) + imágenes de salida.
        public var dollars: Double {
            let text = max(0, outputTokens - imageOutputTokens) + thoughtTokens
            return Double(inputTokens) * NanoBanana.inputTokenPrice
                + Double(text) * NanoBanana.textTokenPrice
                + Double(imageOutputTokens) * NanoBanana.imageTokenPrice
        }
    }

    public let id: String
    public let status: String?
    public let images: [Image]
    /// Todo el texto que ha devuelto el modelo, en orden.
    public let text: String
    public let usage: Usage

    private struct Step: Decodable {
        let type: String?
        let content: [Block]?
    }

    private struct Block: Decodable {
        let type: String?
        let text: String?
        let mimeType: String?
        let data: String?
        enum CodingKeys: String, CodingKey {
            case type, text, data
            case mimeType = "mime_type"
        }
    }

    enum CodingKeys: String, CodingKey { case id, status, steps, usage }

    public init(id: String, status: String? = "completed", images: [Image], text: String = "", usage: Usage = Usage()) {
        self.id = id
        self.status = status
        self.images = images
        self.text = text
        self.usage = usage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        usage = (try? c.decodeIfPresent(Usage.self, forKey: .usage)) ?? Usage()
        let steps = (try? c.decodeIfPresent([Step].self, forKey: .steps)) ?? []
        var images: [Image] = []
        var texts: [String] = []
        for step in steps where step.type == "model_output" {
            for block in step.content ?? [] {
                if block.type == "image", let data = block.data, !data.isEmpty {
                    images.append(Image(mimeType: block.mimeType ?? NanoBanana.mimeType(base64: data), base64: data))
                } else if block.type == "text", let text = block.text, !text.isEmpty {
                    texts.append(text)
                }
            }
        }
        self.images = images
        self.text = texts.joined(separator: "\n")
    }
}

/// Separar una imagen en capas con Nano Banana 3: fondo reconstruido + un PNG transparente por
/// objeto, todos en el lienzo completo y alineados con la original.
public enum NanoBananaLayers {
    /// Una fila de la lista que devuelve el modelo después de las imágenes.
    public struct Entry: Sendable, Equatable {
        public let name: String
        /// Caja del objeto en la imagen original, `[ymin, xmin, ymax, xmax]` de 0 a 1000.
        public let box: [Double]?

        public init(name: String, box: [Double]? = nil) {
            self.name = name
            self.box = box
        }

        /// La caja en fracción de la imagen (origen arriba a la izquierda), o nil si no es válida.
        public var unitRect: CGRect? {
            guard let box, box.count == 4 else { return nil }
            let y0 = min(box[0], box[2]) / 1000, y1 = max(box[0], box[2]) / 1000
            let x0 = min(box[1], box[3]) / 1000, x1 = max(box[1], box[3]) / 1000
            guard x1 - x0 > 0.001, y1 - y0 > 0.001 else { return nil }
            return CGRect(x: max(0, x0), y: max(0, y0), width: min(1, x1) - max(0, x0), height: min(1, y1) - max(0, y0))
        }
    }

    /// Como mucho, estas capas de objeto por petición (cada una es una imagen de salida que se cobra).
    public static let maxLayers = 8

    /// Prompt de separación. `objects` es lo que ha escrito el usuario (opcional): qué sacar como capas.
    /// La proporción, el «no centrar ni agrandar» y la lista JSON final son imprescindibles: sin ellos
    /// el modelo devuelve cada objeto recentrado y ampliado, y no se puede volver a montar la escena.
    public static func prompt(aspectRatio: String, objects: String = "", maxLayers: Int = maxLayers) -> String {
        let wanted = objects.trimmingCharacters(in: .whitespacesAndNewlines)
        let which = wanted.isEmpty
            ? "Then one RGBA layer per main movable object (at most \(maxLayers)), back to front."
            : "Then one RGBA layer for each of these objects, back to front (at most \(maxLayers)): \(wanted)."
        return [
            "Decompose this \(aspectRatio) image into aligned layers on the original canvas.",
            "Layer 1: a clean inpainted background with every extracted object removed and the area behind it rebuilt.",
            which,
            "Every layer must use the full original canvas, with each object at its exact original position, scale and perspective, pixel-aligned with the source image, so that stacking all layers reproduces the original image.",
            "Do not center, enlarge or re-crop any object. Rebuild the hidden parts of each object. Keep each object's own shadow out of its layer.",
            "After the images, output a JSON array with one entry per layer in order: {\"name\": short Spanish name, \"box_2d\": [ymin, xmin, ymax, xmax] of the object in the original image, normalized 0-1000}.",
        ].joined(separator: " ")
    }

    /// Petición completa. La imagen va en base64; `width`/`height` son los de la imagen que se envía.
    public static func request(image: String, width: Int, height: Int, objects: String = "") -> NanoBananaRequest {
        let ratio = ImageModel.nearestNanoBananaAspectRatio(width: Double(width), height: Double(height))
        let resolution = ImageModel.nanoBanana3.suggestedEditResolution(width: Double(width), height: Double(height))
        return NanoBananaRequest(
            prompt: prompt(aspectRatio: ratio, objects: objects), images: [image], aspectRatio: ratio,
            // Como mucho 2K: cada capa es una imagen de salida y a 4K la separación se dispara de precio.
            imageSize: resolution == "1k" ? "1K" : "2K",
            outputFormat: .png, thinkingLevel: "high", returnsText: true
        )
    }

    /// Estimación en dólares (el razonamiento de una separación ronda los 10 000–17 000 tokens).
    public static func estimatedCost(width: Int, height: Int, layers: Int = 4) -> Double {
        let resolution = ImageModel.nanoBanana3.suggestedEditResolution(width: Double(width), height: Double(height))
        return NanoBanana.estimatedCost(resolution: resolution == "1k" ? "1k" : "2k", inputImages: 1,
                                        outputImages: layers + 1, thoughtTokens: 12_000)
    }

    /// Lee la lista JSON del texto de la respuesta (puede venir dentro de un bloque ```json).
    public static func parseManifest(_ text: String) -> [Entry] {
        guard let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start < end,
              let data = String(text[start...end]).data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .array(let rows) = value else { return [] }
        return rows.compactMap { row in
            guard case .object(let fields) = row else { return nil }
            let name = (fields["name"]?.stringValue ?? fields["label"]?.stringValue ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var box: [Double]?
            if case .array(let numbers)? = fields["box_2d"] ?? fields["box"] {
                let values = numbers.compactMap(\.numberValue)
                if values.count == 4 { box = values }
            }
            return Entry(name: name, box: box)
        }
    }

    /// Nombre de cada imagen devuelta. La lista suele incluir el fondo como primera fila; si trae
    /// una fila menos que imágenes, es que lo ha omitido.
    public static func names(manifest: [Entry], imageCount: Int) -> [String?] {
        guard imageCount > 0 else { return [] }
        let offset = manifest.count == imageCount - 1 ? 1 : 0
        return (0..<imageCount).map { index in
            let row = index - offset
            guard manifest.indices.contains(row) else { return nil }
            let name = manifest[row].name
            return name.isEmpty ? nil : name
        }
    }
}

/// «Escalar» con Nano Banana 3 (`image_config.task: upscale`): sube la imagen a 2K, 4K u 8K
/// sin prompt y sin cambiar el contenido.
public enum NanoBananaUpscale {
    public static let sizes = ["2K", "4K", "8K"]
    /// Lado mayor al que se envía la imagen como mucho (la API admite hasta 8192 px).
    public static let maxInputDimension = 4096
    /// Para llegar a 8K hay que partir de unos 2K o más.
    public static let minLongSideFor8K = 2000

    /// Lado mayor aproximado del resultado.
    public static func longSide(_ size: String) -> Int {
        switch size.uppercased() {
        case "2K": return 2048
        case "4K": return 4096
        case "8K": return 8192
        default: return 1024
        }
    }

    /// Por qué no se puede escalar una imagen de ese tamaño, o nil si se puede.
    public static func unavailableReason(width: Int, height: Int) -> String? {
        let long = max(width, height), short = min(width, height)
        guard short >= 16 else { return "La imagen es demasiado pequeña para escalarla (mínimo 16 px por lado)." }
        guard long <= short * 8 else { return "La imagen es demasiado alargada para escalarla (máximo 8:1)." }
        if availableSizes(width: width, height: height).isEmpty { return "La imagen ya mide 8K o más." }
        return nil
    }

    /// Tamaños que de verdad agrandan una imagen de esas medidas.
    public static func availableSizes(width: Int, height: Int) -> [String] {
        let long = max(width, height), short = min(width, height)
        guard short >= 16, long <= short * 8 else { return [] }
        return sizes.filter { size in
            // Un margen del 5 %: escalar una imagen de 2000 px «a 2K» no aporta nada.
            guard Double(longSide(size)) > Double(long) * 1.05 else { return false }
            return size != "8K" || long >= minLongSideFor8K
        }
    }

    /// Estimación en dólares: la imagen de entrada más la de salida (no hay razonamiento).
    public static func estimatedCost(size: String) -> Double {
        NanoBanana.estimatedCost(resolution: size, inputImages: 1, outputImages: 1, thoughtTokens: 0)
    }
}

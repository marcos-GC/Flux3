import Foundation

/// Opciones de FLUX 3 Image según la documentación (se conservan por compatibilidad;
/// lo que depende del modelo elegido está en `ImageModel`).
public enum Flux3Image {
    public static let aspectRatios = ImageModel.flux3.aspectRatios
    public static let resolutions = ImageModel.flux3.resolutions
    /// En ediciones también vale `match_input`: el tamaño de la imagen 1 (como mucho 4 MP).
    public static let editResolutions = ImageModel.flux3.editResolutions
    public static let maxReferenceImages = ImageModel.maxReferenceImages

    public static func resolutionLabel(_ value: String) -> String {
        ImageModel.resolutionLabel(value)
    }
}

/// Cuerpo de `POST /v1/flux-3-image`. Solo se envían los campos con valor distinto
/// del de por defecto: la API rechaza (422) campos que no conoce.
public struct Flux3ImageRequest: Encodable, Sendable, Equatable {
    public var prompt: String
    public var images: [String]?
    public var aspectRatio: String?
    public var resolution: String?
    public var safetyTolerance: Int?
    public var grounding: Bool?
    public var width: Int?
    public var height: Int?

    enum CodingKeys: String, CodingKey {
        case prompt, images, resolution, grounding, width, height
        case aspectRatio = "aspect_ratio"
        case safetyTolerance = "safety_tolerance"
    }

    public init(
        prompt: String,
        images: [String] = [],
        aspectRatio: String = "auto",
        resolution: String = "1k",
        safetyTolerance: Int = SafetyTolerance.defaultValue,
        grounding: Bool = true,
        width: Int? = nil,
        height: Int? = nil
    ) {
        self.prompt = prompt
        self.images = images.isEmpty ? nil : Array(images.prefix(Flux3Image.maxReferenceImages))
        if let width, let height,
           ImageModel.flux3.isValidExactSize(width: width, height: height, withReferences: !images.isEmpty) {
            // `width` y `height` mandan sobre proporción y resolución.
            self.width = width
            self.height = height
            self.aspectRatio = nil
            self.resolution = nil
        } else {
            self.aspectRatio = aspectRatio == "auto" ? nil : aspectRatio
            self.resolution = resolution
        }
        self.safetyTolerance = SafetyTolerance.clamp(safetyTolerance, for: .flux3Image)
        self.grounding = grounding ? nil : false
    }
}

// MARK: - Klein

/// Cuerpo de `POST /v1/flux-3-image-klein`. Igual que FLUX 3 Image pero sin `grounding` ni
/// `match_input`, y con `seed`, `steps` y `output_format`. El esquema no admite campos extra.
public struct Flux3KleinImageRequest: Encodable, Sendable, Equatable {
    public static let seedRange: ClosedRange<Int> = 0...4_294_967_295
    public static let stepsRange = 1...16
    public static let defaultSteps = 16

    public var prompt: String
    public var images: [String]?
    public var aspectRatio: String?
    public var resolution: String?
    public var safetyTolerance: Int?
    public var seed: Int?
    public var steps: Int?
    public var outputFormat: String?
    public var width: Int?
    public var height: Int?

    enum CodingKeys: String, CodingKey {
        case prompt, images, resolution, seed, steps, width, height
        case aspectRatio = "aspect_ratio"
        case safetyTolerance = "safety_tolerance"
        case outputFormat = "output_format"
    }

    public init(
        prompt: String,
        images: [String] = [],
        aspectRatio: String = "auto",
        resolution: String = "1k",
        safetyTolerance: Int = SafetyTolerance.defaultValue,
        seed: Int? = nil,
        steps: Int? = nil,
        outputFormat: ToolOutputFormat = .jpeg,
        width: Int? = nil,
        height: Int? = nil
    ) {
        self.prompt = prompt
        self.images = images.isEmpty ? nil : Array(images.prefix(ImageModel.maxReferenceImages))
        if let width, let height,
           ImageModel.klein.isValidExactSize(width: width, height: height, withReferences: !images.isEmpty) {
            self.width = width
            self.height = height
            self.aspectRatio = nil
            self.resolution = nil
        } else {
            self.aspectRatio = aspectRatio == "auto" ? nil : aspectRatio
            // `match_input` no existe en Klein: se deja la resolución por defecto.
            self.resolution = ImageModel.klein.resolutions.contains(resolution) ? resolution : "1k"
        }
        self.safetyTolerance = SafetyTolerance.clamp(safetyTolerance, for: .flux3ImageKlein)
        self.seed = seed.map { min(max($0, Self.seedRange.lowerBound), Self.seedRange.upperBound) }
        let clampedSteps = steps.map { min(max($0, Self.stepsRange.lowerBound), Self.stepsRange.upperBound) }
        self.steps = clampedSteps == Self.defaultSteps ? nil : clampedSteps
        self.outputFormat = outputFormat == .png ? "png" : nil
    }
}

// MARK: - FLUX 3.1

/// Una caja de `bounding_boxes` (FLUX 3.1 Image). Coordenadas `[y_min, x_min, y_max, x_max]`
/// normalizadas a 0–1 desde la esquina superior izquierda.
///
/// - Composición: `bbox` y `desc`.
/// - Edición (con `images`): `from` (`ref_image_N` o `target`), `src_bbox` y `tgt_bbox`.
///   Con `from: "target"` no se envía `src_bbox` (la API devuelve 422). Para quitar un
///   elemento, `tgt_bbox` va explícitamente a `null`.
public struct Flux31BoundingBox: Encodable, Sendable, Equatable {
    public var id: String?
    public var desc: String?
    public var bbox: [Double]?
    public var from: String?
    public var srcBbox: [Double]?
    public var tgtBbox: [Double]?
    /// Quitar el elemento: `tgt_bbox: null`.
    public var removes: Bool

    public static let maxDescriptionLength = 1000

    enum CodingKeys: String, CodingKey {
        case id, desc, bbox, from
        case srcBbox = "src_bbox"
        case tgtBbox = "tgt_bbox"
    }

    public init(id: String? = nil, desc: String? = nil, bbox: [Double]? = nil, from: String? = nil,
                srcBbox: [Double]? = nil, tgtBbox: [Double]? = nil, removes: Bool = false) {
        self.id = id
        self.desc = desc.map { String($0.prefix(Self.maxDescriptionLength)) }
        self.bbox = bbox
        self.from = from
        self.srcBbox = from == "target" ? nil : srcBbox
        self.tgtBbox = removes ? nil : tgtBbox
        self.removes = removes
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encodeIfPresent(from, forKey: .from)
        try c.encodeIfPresent(bbox, forKey: .bbox)
        try c.encodeIfPresent(srcBbox, forKey: .srcBbox)
        if removes {
            try c.encodeNil(forKey: .tgtBbox)
        } else {
            try c.encodeIfPresent(tgtBbox, forKey: .tgtBbox)
        }
        try c.encodeIfPresent(desc, forKey: .desc)
    }
}

/// Cuerpo de `POST /v1/flux-3.1-image`. Como en FLUX 3, solo se envían los campos con valor
/// distinto del de por defecto (la API rechaza con 422 los campos que no conoce).
public struct Flux31ImageRequest: Encodable, Sendable, Equatable {
    public var prompt: String
    public var images: [String]?
    public var mask: String?
    public var aspectRatio: String?
    public var resolution: String?
    public var width: Int?
    public var height: Int?
    public var safetyTolerance: Int
    public var grounding: String?
    public var boundingBoxes: [Flux31BoundingBox]?
    public var mode: String?
    public var outputFormat: String?

    enum CodingKeys: String, CodingKey {
        case prompt, images, mask, resolution, width, height, grounding, mode
        case aspectRatio = "aspect_ratio"
        case safetyTolerance = "safety_tolerance"
        case boundingBoxes = "bounding_boxes"
        case outputFormat = "output_format"
    }

    /// Tamaño exacto admitido: de 0,25 a 16,82 MP, lado mínimo 177 px y proporción hasta 8:1.
    public static func isValidSize(width: Int, height: Int) -> Bool {
        guard width >= 177, height >= 177 else { return false }
        let area = width * height
        let ratio = Double(max(width, height)) / Double(min(width, height))
        return (250_000...16_822_272).contains(area) && ratio <= 8
    }

    public init(
        prompt: String,
        images: [String] = [],
        mask: String? = nil,
        aspectRatio: String = "auto",
        resolution: String = "auto",
        width: Int? = nil,
        height: Int? = nil,
        safetyTolerance: Int = SafetyTolerance.defaultValue,
        grounding: GroundingMode = .off,
        boundingBoxes: [Flux31BoundingBox] = [],
        mode: QualityMode = .quality,
        outputFormat: ToolOutputFormat = .jpeg
    ) {
        self.prompt = prompt
        let limit = mask == nil ? ImageModel.maxReferenceImages : ImageModel.maxReferenceImagesWithMask
        self.images = images.isEmpty ? nil : Array(images.prefix(limit))
        // La máscara se aplica sobre la imagen 1: sin imágenes no tiene sentido.
        self.mask = images.isEmpty ? nil : mask
        if let width, let height, Self.isValidSize(width: width, height: height) {
            // `width` y `height` mandan sobre proporción y resolución.
            self.width = width
            self.height = height
            self.aspectRatio = nil
            self.resolution = nil
        } else {
            self.aspectRatio = aspectRatio == "auto" ? nil : aspectRatio
            self.resolution = resolution == "auto" ? nil : resolution
        }
        self.safetyTolerance = SafetyTolerance.clamp(safetyTolerance, for: .flux31Image)
        self.grounding = grounding == .off ? nil : grounding.rawValue
        self.boundingBoxes = boundingBoxes.isEmpty ? nil : Array(boundingBoxes.prefix(ImageModel.maxBoundingBoxes))
        self.mode = mode == .quality ? nil : mode.rawValue
        self.outputFormat = outputFormat == .png ? "png" : nil
    }
}

// MARK: - Petición según el modelo

/// Opciones comunes de una petición de imagen; cada modelo usa las que admite.
public struct FluxImageOptions: Sendable, Equatable {
    public var aspectRatio: String
    public var resolution: String
    public var safetyTolerance: Int
    public var grounding: GroundingMode
    public var quality: QualityMode
    public var outputFormat: ToolOutputFormat
    public var width: Int?
    public var height: Int?
    /// Solo Klein: semilla para repetir un resultado y pasos (1–16, menos = más rápido).
    public var seed: Int?
    public var steps: Int?
    /// Solo Nano Banana 3: fondo transparente (PNG con canal alfa).
    public var transparentBackground = false

    public init(aspectRatio: String = "auto", resolution: String = "1k",
                safetyTolerance: Int = SafetyTolerance.defaultValue, grounding: GroundingMode = .auto,
                quality: QualityMode = .quality, outputFormat: ToolOutputFormat = .jpeg,
                width: Int? = nil, height: Int? = nil, seed: Int? = nil, steps: Int? = nil) {
        self.aspectRatio = aspectRatio
        self.resolution = resolution
        self.safetyTolerance = safetyTolerance
        self.grounding = grounding
        self.quality = quality
        self.outputFormat = outputFormat
        self.width = width
        self.height = height
        self.seed = seed
        self.steps = steps
    }
}

/// Cuerpo de la petición para el modelo elegido.
public enum FluxImageRequest: Encodable, Sendable, Equatable {
    case flux3(Flux3ImageRequest)
    case flux31(Flux31ImageRequest)
    case klein(Flux3KleinImageRequest)
    case nanoBanana(NanoBananaRequest)

    public var endpoint: BFLEndpoint { model.endpoint }

    public var model: ImageModel {
        switch self {
        case .flux3: return .flux3
        case .flux31: return .flux31
        case .klein: return .klein
        case .nanoBanana: return .nanoBanana3
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .flux3(let r): try r.encode(to: encoder)
        case .flux31(let r): try r.encode(to: encoder)
        case .klein(let r): try r.encode(to: encoder)
        case .nanoBanana(let r): try r.encode(to: encoder)
        }
    }
}

extension ImageModel {
    /// Construye la petición. En FLUX 3 la máscara y las cajas estructuradas no existen y se ignoran
    /// (sus cajas van dentro del prompt); la consulta en internet solo se activa o desactiva.
    public func request(prompt: String, images: [String] = [], options: FluxImageOptions,
                        mask: String? = nil, boxes: [Flux31BoundingBox] = []) -> FluxImageRequest {
        switch self {
        case .flux3:
            let resolution = convertResolution(options.resolution, forEdit: !images.isEmpty)
            return .flux3(Flux3ImageRequest(
                prompt: prompt, images: images, aspectRatio: convertAspectRatio(options.aspectRatio),
                resolution: resolution, safetyTolerance: options.safetyTolerance,
                grounding: options.grounding != .off, width: options.width, height: options.height
            ))
        case .flux31:
            return .flux31(Flux31ImageRequest(
                prompt: prompt, images: images, mask: mask,
                aspectRatio: convertAspectRatio(options.aspectRatio),
                resolution: convertResolution(options.resolution, forEdit: !images.isEmpty),
                width: options.width, height: options.height,
                safetyTolerance: options.safetyTolerance, grounding: options.grounding,
                boundingBoxes: boxes, mode: options.quality, outputFormat: options.outputFormat
            ))
        case .klein:
            return .klein(Flux3KleinImageRequest(
                prompt: prompt, images: images, aspectRatio: convertAspectRatio(options.aspectRatio),
                resolution: convertResolution(options.resolution, forEdit: !images.isEmpty),
                safetyTolerance: options.safetyTolerance, seed: options.seed, steps: options.steps,
                outputFormat: options.outputFormat, width: options.width, height: options.height
            ))
        case .nanoBanana3:
            // Las cajas de Editar van dentro del prompt (como en FLUX 3), con la leyenda de coordenadas.
            let ratio = convertAspectRatio(options.aspectRatio)
            return .nanoBanana(NanoBananaRequest(
                prompt: NanoBanana.promptWithBoxLegend(prompt), images: images, mask: mask,
                aspectRatio: ratio == "auto" ? nil : ratio,
                imageSize: NanoBanana.imageSize(convertResolution(options.resolution, forEdit: !images.isEmpty)),
                outputFormat: options.outputFormat, transparentBackground: options.transparentBackground,
                thinkingLevel: NanoBanana.thinkingLevel(options.quality), searches: options.grounding != .off
            ))
        }
    }
}

/// Ajustes de FLUX 3 / 3.1 Image recuperados de los parámetros guardados en un .json
/// (para "Reutilizar parámetros"). Los campos que no se enviaron toman su valor por defecto.
public struct Flux3ImageSettings: Equatable, Sendable {
    public var aspectRatio = "auto"
    public var resolution = "1k"
    public var safetyTolerance = SafetyTolerance.defaultValue
    /// Consulta en internet activada (FLUX 3) o en cualquier modo distinto de «off» (FLUX 3.1).
    public var grounding = true
    public var groundingMode: GroundingMode = .auto
    public var quality: QualityMode = .quality
    /// Solo Klein.
    public var seed: Int?
    public var steps: Int?
    /// Solo Nano Banana 3.
    public var transparentBackground = false

    public init() {}

    /// `model` indica cómo leer los valores por defecto (en FLUX 3.1, lo no enviado es `auto`,
    /// `grounding: off` y `mode: quality`). Sin modelo se asume FLUX 3.
    public init(parameters: JSONValue, model: ImageModel = .flux3) {
        let isFlux31 = model == .flux31
        if model == .nanoBanana3 {
            self = Flux3ImageSettings(nanoBanana: parameters)
            return
        }
        aspectRatio = parameters["aspect_ratio"]?.stringValue ?? "auto"
        resolution = parameters["resolution"]?.stringValue ?? (isFlux31 ? "auto" : "1k")
        if let n = parameters["safety_tolerance"]?.numberValue {
            safetyTolerance = SafetyTolerance.clamp(Int(n), for: model.endpoint)
        }
        switch parameters["grounding"] {
        case .bool(let b)?:
            grounding = b
            groundingMode = b ? .auto : .off
        case .string(let s)?:
            groundingMode = GroundingMode(rawValue: s) ?? .off
            grounding = groundingMode != .off
        default:
            if isFlux31 {
                groundingMode = .off
                grounding = false
            }
        }
        if let m = parameters["mode"]?.stringValue, let q = QualityMode(rawValue: m) { quality = q }
        if model == .klein {
            // Klein no tiene consulta en internet.
            grounding = false
            groundingMode = .off
            seed = parameters["seed"]?.numberValue.map { Int($0) }
            steps = parameters["steps"]?.numberValue.map { Int($0) }
        }
    }

    /// Lee los parámetros guardados de una petición a Nano Banana 3 (van anidados en `response_format`).
    private init(nanoBanana parameters: JSONValue) {
        var format = parameters["response_format"]
        if case .array(let entries)? = format {
            format = entries.first { $0["type"]?.stringValue == "image" }
        }
        // Los prompts guardados llevan los ajustes sin anidar (`aspect_ratio`, `resolution`, `mode`…).
        aspectRatio = format?["aspect_ratio"]?.stringValue ?? parameters["aspect_ratio"]?.stringValue ?? "auto"
        resolution = format?["image_size"]?.stringValue?.lowercased() ?? parameters["resolution"]?.stringValue ?? "1k"
        transparentBackground = format?["background"]?.stringValue == "transparent"
        switch parameters["grounding"] {
        case .bool(let on)?: grounding = on
        case .string(let mode)?: grounding = mode != GroundingMode.off.rawValue
        default: grounding = parameters["tools"] != nil
        }
        groundingMode = grounding ? .auto : .off
        let fast = parameters["generation_config"]?["thinking_level"]?.stringValue == "minimal"
            || parameters["mode"]?.stringValue == QualityMode.fast.rawValue
        quality = fast ? .fast : .quality
    }
}

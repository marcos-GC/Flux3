import Foundation

/// Consulta en internet antes de generar (`grounding`).
/// FLUX 3 Image solo distingue activada o no; FLUX 3.1 Image admite `off`, `auto` y `force`.
public enum GroundingMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case off, auto, force

    public var id: String { rawValue }

    public var spanishName: String {
        switch self {
        case .off: return "Desactivada"
        case .auto: return "Automática"
        case .force: return "Siempre"
        }
    }

    public var detail: String {
        switch self {
        case .off: return "No busca nada en internet."
        case .auto: return "El modelo decide en cada petición si le hace falta buscar."
        case .force: return "Busca siempre antes de generar (si la búsqueda falla, sigue sin ella)."
        }
    }
}

/// Velocidad frente a calidad (`mode`, solo FLUX 3.1 Image).
public enum QualityMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case quality, fast

    public var id: String { rawValue }

    public var spanishName: String {
        switch self {
        case .quality: return "Calidad"
        case .fast: return "Rápido"
        }
    }

    public var detail: String {
        switch self {
        case .quality: return "Mejor para texto, detalle fino, varias referencias y 4K."
        case .fast: return "Para probar ideas rápido o generar muchas imágenes."
        }
    }
}

/// Modelo de imagen que usa la app: los tres de BFL y Nano Banana 3 de Google. Todo lo que depende del modelo (endpoint, opciones,
/// formato de las cajas, máscara, guías de prompting) sale de aquí.
public enum ImageModel: String, CaseIterable, Codable, Sendable, Identifiable {
    case flux3 = "flux-3-image"
    case flux31 = "flux-3.1-image"
    /// Versión ligera (5,6B), unas 5 veces más barata: borradores y ediciones de mucho volumen.
    case klein = "flux-3-image-klein"
    /// Nano Banana 3 de Google (API de Gemini): edición conversacional, capas RGBA, fondo transparente.
    case nanoBanana3 = "gemini-nano-banana-3"

    public static let `default`: ImageModel = .flux31

    public var id: String { rawValue }

    public var endpoint: BFLEndpoint {
        switch self {
        case .flux3: return .flux3Image
        case .flux31: return .flux31Image
        case .klein: return .flux3ImageKlein
        case .nanoBanana3: return .nanoBanana3
        }
    }

    /// Quién sirve el modelo: decide la API key que hace falta y cómo se muestra el gasto.
    public enum Provider: String, CaseIterable, Sendable, Identifiable {
        case flux, nanoBanana
        public var id: String { rawValue }
        public var displayName: String { self == .flux ? "FLUX" : "Nano Banana" }
        /// Modelos del proveedor, el recomendado primero.
        public var models: [ImageModel] { ImageModel.allCases.filter { $0.provider == self } }
    }

    public var provider: Provider { self == .nanoBanana3 ? .nanoBanana : .flux }
    public var isGoogle: Bool { provider == .nanoBanana }

    /// «FLUX 3 Image» / «FLUX 3.1 Image» / «FLUX 3 Image Klein».
    public var displayName: String { endpoint.displayName }

    /// «FLUX 3» / «FLUX 3.1».
    public var shortName: String {
        switch self {
        case .flux3: return "FLUX 3"
        case .flux31: return "FLUX 3.1"
        case .klein: return "Klein"
        case .nanoBanana3: return "Nano Banana"
        }
    }

    public var detail: String {
        switch self {
        case .flux3: return "Cajas dentro del prompt, consulta en internet activada por defecto, hasta 4 MP con referencias."
        case .flux31: return "Máscara pintada, modo rápido, hasta 16 MP, tamaños exactos y cajas como campo propio."
        case .klein: return "Unas 5 veces más barato que FLUX 3, con semilla y PNG. Sin consulta en internet: ideal para borradores y ediciones en volumen."
        case .nanoBanana3: return "De Google: entiende instrucciones largas, edita con máscara, separa una imagen en capas, fondo transparente y hasta 14 referencias. Necesita su propia API key."
        }
    }

    /// Modelo al que corresponde la ruta de un endpoint guardado (p. ej. en el .json de un resultado).
    public init?(endpointPath path: String?) {
        guard let path else { return nil }
        guard let model = ImageModel.allCases.first(where: { $0.endpoint.path == path }) else { return nil }
        self = model
    }

    // MARK: - Proporción

    static let fixedAspectRatios = [
        "21:9", "2:1", "16:9", "3:2", "7:5", "4:3", "5:4", "1:1",
        "4:5", "3:4", "5:7", "2:3", "9:16", "1:2", "9:21",
    ]

    /// Proporciones de Nano Banana 3 (las que admite `response_format.aspect_ratio`).
    public static let nanoBananaAspectRatios = [
        "8:1", "4:1", "21:9", "16:9", "3:2", "4:3", "5:4", "1:1",
        "4:5", "3:4", "2:3", "9:16", "1:4", "1:8",
    ]

    /// Proporción de Nano Banana 3 más parecida a la de una imagen de este tamaño.
    public static func nearestNanoBananaAspectRatio(width: Double, height: Double) -> String {
        guard width > 0, height > 0 else { return "1:1" }
        let target = log(width / height)
        func value(_ ratio: String) -> Double {
            let parts = ratio.split(separator: ":").compactMap { Double($0) }
            return parts.count == 2 && parts[1] > 0 ? log(parts[0] / parts[1]) : 0
        }
        return nanoBananaAspectRatios.min { abs(value($0) - target) < abs(value($1) - target) } ?? "1:1"
    }

    /// Valor que mantiene la proporción (y el tamaño, si se usa también en `resolution`) de la imagen 1.
    /// Klein no tiene un valor así: se usa «auto» (la proporción de la imagen 1 si el prompt no pide otra).
    public var matchFirstImage: String {
        switch self {
        case .flux3: return "match_input"
        case .flux31: return "match_first_image"
        case .klein, .nanoBanana3: return "auto"
        }
    }

    public var aspectRatios: [String] {
        switch self {
        case .flux3, .klein: return ["auto"] + Self.fixedAspectRatios
        case .flux31: return ["auto", "match_first_image"] + Self.fixedAspectRatios
        case .nanoBanana3: return ["auto"] + Self.nanoBananaAspectRatios
        }
    }

    /// Proporción que se envía en las ediciones (mantiene el encuadre de la imagen 1).
    public var editAspectRatio: String {
        switch self {
        case .flux3, .klein, .nanoBanana3: return "auto"
        case .flux31: return "match_first_image"
        }
    }

    public static func aspectRatioLabel(_ value: String) -> String {
        switch value {
        case "auto": return "Auto"
        case "match_first_image": return "Como la imagen 1"
        default: return value
        }
    }

    // MARK: - Resolución

    /// Resoluciones para imágenes nuevas.
    public var resolutions: [String] {
        switch self {
        case .flux3, .klein: return ["768sq", "1k", "1.5k", "2k", "4k"]
        case .nanoBanana3: return ["1k", "2k", "4k"]
        case .flux31: return ["auto", "1MP", "1k", "2MP", "4MP", "2k", "8MP", "12MP", "16MP", "4k",
                              "hd", "fhd", "qhd", "uhd"]
        }
    }

    /// Resoluciones para ediciones: las mismas más «como la original».
    public var editResolutions: [String] {
        switch self {
        case .flux3: return resolutions + ["match_input"]
        case .flux31: return ["match_first_image"] + resolutions
        case .klein, .nanoBanana3: return resolutions // No admiten `match_input`.
        }
    }

    /// Resolución por defecto al generar.
    public var defaultResolution: String {
        switch self {
        case .flux3, .klein, .nanoBanana3: return "1k"
        case .flux31: return "auto"
        }
    }

    /// Resolución recomendada para editar una imagen de este tamaño. FLUX 3.1 conserva el tamaño
    /// de la original (la documentación lo recomienda: así lo no editado queda igual).
    public func suggestedEditResolution(width: Double, height: Double) -> String {
        switch self {
        case .flux31:
            return matchFirstImage
        case .flux3, .klein:
            let mp = width * height / 1_000_000
            switch mp {
            case ..<1.3: return "1k"
            case ..<3: return "1.5k"
            case ..<7: return "2k"
            default: return "4k"
            }
        case .nanoBanana3:
            // 1K ≈ 1 MP, 2K ≈ 4 MP, 4K ≈ 16 MP.
            let mp = width * height / 1_000_000
            switch mp {
            case ..<1.6: return "1k"
            case ..<7: return "2k"
            default: return "4k"
            }
        }
    }

    public static func resolutionLabel(_ value: String) -> String {
        switch value {
        case "768sq": return "768 · 0,6 MP"
        case "1k": return "1K · 1 MP"
        case "1.5k": return "1,5K · 2,4 MP"
        case "2k": return "2K · 4 MP"
        case "4k": return "4K · 16 MP"
        case "match_input": return "Como la original · ≤4 MP"
        case "match_first_image": return "Como la original"
        case "auto": return "Auto"
        case "1MP", "2MP", "4MP", "8MP", "12MP", "16MP": return value.replacingOccurrences(of: "MP", with: " MP")
        case "hd": return "HD · 1280×720"
        case "fhd": return "Full HD · 1920×1080"
        case "qhd": return "QHD · 2560×1440"
        case "uhd": return "4K UHD · 3840×2160"
        default: return value
        }
    }

    /// Megapíxeles aproximados de cada resolución con tamaño fijo (nil en `auto` y «como la original»).
    static func megapixels(_ value: String) -> Double? {
        switch value {
        case "768sq": return 0.59
        case "1k": return 1.05
        case "1MP": return 1
        case "1.5k": return 2.36
        case "2MP": return 2
        case "2k": return 4.19
        case "4MP": return 4
        case "8MP": return 8
        case "12MP": return 12
        case "16MP": return 16
        case "4k": return 16.78
        case "hd": return 0.92
        case "fhd": return 2.07
        case "qhd": return 3.69
        case "uhd": return 8.29
        default: return nil
        }
    }

    /// Equivalente en este modelo de una resolución elegida con otro (al cambiar de modelo).
    public func convertResolution(_ value: String, forEdit: Bool = false) -> String {
        let options = forEdit ? editResolutions : resolutions
        if options.contains(value) { return value }
        if value == "match_input" || value == "match_first_image" {
            // Nano Banana 3 no tiene «como la original»: se elige 1K, 2K o 4K.
            if self == .nanoBanana3 { return defaultResolution }
            return forEdit ? matchFirstImage : defaultResolution
        }
        guard let mp = Self.megapixels(value) else { return defaultResolution }
        // Se elige el tamaño fijo más parecido (sin los formatos de vídeo, que fijan la proporción).
        let candidates = resolutions.filter { Self.megapixels($0) != nil && !["hd", "fhd", "qhd", "uhd"].contains($0) }
        return candidates.min { abs(log(Self.megapixels($0)! / mp)) < abs(log(Self.megapixels($1)! / mp)) }
            ?? defaultResolution
    }

    /// Equivalente en este modelo de una proporción elegida con otro.
    public func convertAspectRatio(_ value: String) -> String {
        aspectRatios.contains(value) ? value : "auto"
    }

    // MARK: - Capacidades

    /// Acepta una máscara pintada (`mask`).
    public var supportsMask: Bool { self == .flux31 || self == .nanoBanana3 }
    /// Con máscara, lo de fuera puede volver ligeramente distinto (Nano Banana 3 regenera la imagen
    /// entera): del resultado solo se pega la zona pintada sobre la foto original.
    public var pastesMaskedResult: Bool { self == .nanoBanana3 }
    /// Tiene modo rápido / calidad (`mode` en FLUX 3.1; nivel de razonamiento en Nano Banana 3).
    public var supportsQualityMode: Bool { self == .flux31 || self == .nanoBanana3 }
    /// Admite los tres modos de consulta en internet; FLUX 3 solo activada o no.
    public var supportsGroundingModes: Bool { self == .flux31 }
    /// Puede devolver PNG (`output_format`).
    public var supportsOutputFormat: Bool { self != .flux3 }
    /// Las cajas van como filas JSON dentro del prompt (FLUX 3, Klein y Nano Banana 3) en vez de en `bounding_boxes` (FLUX 3.1).
    public var boxesInPrompt: Bool { self != .flux31 }
    /// Tiene consulta en internet (`grounding`). Klein no.
    public var supportsGrounding: Bool { self != .klein }
    /// Admite semilla (`seed`) y número de pasos (`steps`): solo Klein.
    public var supportsSeed: Bool { self == .klein }
    /// Tiene tolerancia de seguridad (`safety_tolerance`): los de BFL. Google aplica la suya.
    public var supportsSafetyTolerance: Bool { !isGoogle }
    /// Admite un tamaño exacto en píxeles (`width` + `height`).
    public var supportsExactSize: Bool { !isGoogle }
    /// Puede generar con fondo transparente (PNG con canal alfa).
    public var supportsTransparentBackground: Bool { isGoogle }
    /// Separa una imagen en capas alineadas (fondo reconstruido + un PNG por objeto).
    public var supportsLayerSeparation: Bool { isGoogle }
    /// Escala una imagen a 2K, 4K u 8K sin cambiar su contenido.
    public var supportsUpscale: Bool { isGoogle }
    /// Lado largo máximo de la imagen que se envía para editar con máscara.
    public var maxMaskedImageDimension: Int {
        isGoogle ? NanoBanana.maxMaskDimension : ImageEncoder.defaultMaxDimension
    }
    /// Máximo de imágenes por petición (la que se edita cuenta).
    public var maxReferences: Int { isGoogle ? 14 : Self.maxReferenceImages }

    /// Tamaño exacto en píxeles (`width` + `height`) admitido por el modelo.
    /// - FLUX 3: 256–6256 px por lado, hasta 16,8 MP (4 MP con referencias) y 8:1.
    /// - Klein: igual pero desde 64 px.
    /// - FLUX 3.1: de 0,25 a 16,82 MP, lado mínimo 177 px y 8:1.
    public func isValidExactSize(width: Int, height: Int, withReferences: Bool = false) -> Bool {
        switch self {
        case .nanoBanana3:
            return false
        case .flux31:
            return Flux31ImageRequest.isValidSize(width: width, height: height)
        case .flux3, .klein:
            let minSide = self == .klein ? 64 : 256
            guard (minSide...6256).contains(width), (minSide...6256).contains(height) else { return false }
            let maxArea = withReferences ? 4_194_304 : 16_777_216
            let ratio = Double(max(width, height)) / Double(min(width, height))
            return width * height <= maxArea && ratio <= 8
        }
    }

    /// Límites del tamaño exacto, para mostrarlos al usuario.
    public var exactSizeRule: String {
        switch self {
        case .flux31: return "De 0,25 a 16,8 MP, lado mínimo 177 px, proporción hasta 8:1."
        case .flux3: return "De 256 a 6256 px por lado, hasta 16,8 MP (4 MP con referencias), proporción hasta 8:1."
        case .klein: return "De 64 a 6256 px por lado, hasta 16,8 MP (4 MP con referencias), proporción hasta 8:1."
        case .nanoBanana3: return "Nano Banana 3 no admite tamaños exactos: elige proporción y resolución (1K, 2K o 4K)."
        }
    }

    public static let maxReferenceImages = 10
    /// Con máscara la API admite 9 imágenes: la máscara cuenta como la décima.
    public static let maxReferenceImagesWithMask = 9
    /// Máximo de cajas por petición en FLUX 3.1.
    public static let maxBoundingBoxes = 32

    /// Consulta en internet por defecto en la app: FLUX 3 la tiene activada de serie; en FLUX 3.1
    /// se usa «automática», que es lo más parecido (la API, sin nada, la desactiva).
    /// En Nano Banana 3 queda apagada: añade latencia y solo hace falta para cosas reales o recientes.
    public var defaultGrounding: GroundingMode { supportsGrounding && !isGoogle ? .auto : .off }

    /// Nota que se muestra en los ajustes de la barra.
    public var seedNote: String {
        if supportsSeed {
            return "Con una semilla fija, el mismo prompt y los mismos ajustes dan la misma imagen. Déjala vacía para variar."
        }
        return "\(displayName) no admite semilla (seed): cada petición da un resultado distinto."
    }

    /// Precio en dólares de una imagen de Nano Banana 3 a esa resolución (solo la imagen de salida:
    /// las de entrada y el razonamiento se suman aparte, unos céntimos más como mucho).
    public func nanoBananaPrice(resolution: String) -> Double? {
        guard self == .nanoBanana3 else { return nil }
        switch resolution {
        case "1k": return 0.034
        case "2k": return 0.05
        case "4k": return 0.113
        default: return nil
        }
    }

    /// Precio por imagen conocido de antemano (Klein y Nano Banana 3), en dólares; nil en el resto.
    public func knownPrice(resolution: String) -> Double? {
        kleinPrice(resolution: resolution) ?? nanoBananaPrice(resolution: resolution)
    }

    /// Precio orientativo en dólares por imagen generada a esa resolución (bfl.ai, diciembre de 2026).
    /// Solo para Klein, cuyo precio por tier es fijo y público.
    public func kleinPrice(resolution: String) -> Double? {
        guard self == .klein else { return nil }
        switch resolution {
        case "768sq": return 0.008
        case "1k": return 0.009
        case "1.5k": return 0.011
        case "2k": return 0.014
        case "4k": return 0.036
        default: return nil
        }
    }
}

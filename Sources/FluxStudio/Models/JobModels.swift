import FluxCore
import Foundation

/// Fases de una petición a BFL (para mostrar su estado).
enum ResultSlot {
    enum Phase: Equatable, Sendable {
        case submitting
        case running(BFLStatus)
        case downloading
        case done
        case failed(String)
        case cancelled
    }
}

/// Petición en curso o fallida (se muestra en la tira de resultados).
struct ActiveJob: Identifiable, Equatable {
    let id: UUID
    let label: String
    var status: String
    /// Si ha fallado, por qué. El hueco se queda en la tira para reintentar o descartar.
    var error: String?

    var isFailed: Bool { error != nil }
}

/// Error de una petición que `runJob` ya ha mostrado (hueco de error en la tira y aviso):
/// quien la lanzó no tiene que volver a avisar.
struct ReportedJobError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Qué hacer con la imagen seleccionada al pulsar generar (se elige en la caja del prompt).
enum FocusedImageUse: String, CaseIterable, Identifiable {
    /// No se usa: imagen nueva solo con el prompt y las referencias.
    case ignore
    /// Se envía como primera imagen y el prompt describe el cambio.
    case edit
    /// Se añade como referencia más.
    case reference

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ignore: return "Imagen nueva"
        case .edit: return "Editar esta"
        case .reference: return "Como referencia"
        }
    }

    var help: String {
        switch self {
        case .ignore: return "La imagen seleccionada no se usa: solo cuentan el prompt y las referencias"
        case .edit: return "El prompt describe el cambio que quieres en la imagen seleccionada"
        case .reference: return "La imagen seleccionada se suma a las referencias para inspirar una imagen nueva"
        }
    }
}

/// Aviso breve con una acción para deshacer lo que se acaba de hacer.
struct UndoNotice: Identifiable {
    let id = UUID()
    let text: String
    let undo: () -> Void
}

/// Qué enseña la tira de resultados.
enum StripFilter: String, CaseIterable, Identifiable {
    case all, favorites, session

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .all: return "square.stack"
        case .favorites: return "star"
        case .session: return "clock"
        }
    }

    var help: String {
        switch self {
        case .all: return "Todo lo generado"
        case .favorites: return "Solo las favoritas"
        case .session: return "Solo lo de esta sesión"
        }
    }

    var emptyText: String {
        switch self {
        case .all: return "Aquí aparecerá todo lo que generes."
        case .favorites: return "Aún no hay favoritas. Márcalas con la estrella."
        case .session: return "Aún no has generado nada en esta sesión."
        }
    }
}

/// Parámetros elegidos en la barra de prompt para FLUX 3 / 3.1 Image.
struct ImageParams {
    var aspectRatio = "auto"
    var resolution: String
    var count = 1
    var safety = SafetyTolerance.defaultValue
    var grounding: GroundingMode
    /// Calidad o rápido (solo FLUX 3.1).
    var quality: QualityMode = .quality
    /// Semilla (solo Klein). nil = aleatoria en cada petición.
    var seed: Int?
    /// Pasos (solo Klein, 1–16).
    var steps = Flux3KleinImageRequest.defaultSteps
    /// Tamaño exacto en píxeles (manda sobre proporción y resolución). nil = no se usa.
    var width: Int?
    var height: Int?
    /// Fondo transparente (solo Nano Banana 3).
    var transparentBackground = false
    /// Consulta en internet que había con FLUX antes de pasar a Nano Banana 3.
    private var groundingBeforeGoogle: GroundingMode?

    init(model: ImageModel = .default) {
        resolution = model.defaultResolution
        grounding = model.defaultGrounding
    }

    /// Reajusta los valores al cambiar de modelo (lo que no existe en el nuevo pasa al equivalente).
    mutating func adapt(to model: ImageModel) {
        aspectRatio = model.convertAspectRatio(aspectRatio)
        resolution = model.convertResolution(resolution)
        if !model.supportsGroundingModes, grounding == .force { grounding = .auto }
        if model.isGoogle {
            // En Nano Banana 3 la búsqueda empieza apagada (añade espera); al volver a FLUX se recupera.
            if groundingBeforeGoogle == nil {
                groundingBeforeGoogle = grounding
                grounding = .off
            }
        } else if let saved = groundingBeforeGoogle {
            grounding = saved
            groundingBeforeGoogle = nil
        }
        safety = SafetyTolerance.clamp(safety, for: model.endpoint)
        if !model.supportsTransparentBackground { transparentBackground = false }
        if !model.supportsExactSize {
            width = nil
            height = nil
        }
    }

    func options(outputFormat: ToolOutputFormat) -> FluxImageOptions {
        var options = FluxImageOptions(aspectRatio: aspectRatio, resolution: resolution, safetyTolerance: safety,
                                       grounding: grounding, quality: quality, outputFormat: outputFormat,
                                       width: width, height: height, seed: seed, steps: steps)
        options.transparentBackground = transparentBackground
        return options
    }
}

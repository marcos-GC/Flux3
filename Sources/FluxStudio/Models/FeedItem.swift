import AppKit
import FluxCore
import Foundation

/// Un hueco del grid de resultados (una petición a BFL).
struct ResultSlot: Identifiable {
    enum Phase: Equatable, Sendable {
        case submitting
        case running(BFLStatus)
        case downloading
        case done
        case failed(String)
        case cancelled
    }

    let id = UUID()
    var phase: Phase = .submitting
    var taskID: String?
    var cost: Double?
    var fileURL: URL?
    var image: NSImage?
    var expandedPrompt: String?

    var isActive: Bool {
        switch phase {
        case .submitting, .running, .downloading: return true
        default: return false
        }
    }

    var statusText: String {
        switch phase {
        case .submitting: return "Enviando"
        case .running(let s): return s.spanishLabel
        case .downloading: return "Descargando"
        case .done: return "Listo"
        case .failed: return "Error"
        case .cancelled: return "Cancelado"
        }
    }
}

/// Una petición de Generar (1–4 imágenes en paralelo) y el estado de cada una.
struct FeedItem: Identifiable {
    let id = UUID()
    let prompt: String
    let modelName: String
    let aspectRatio: Double
    let createdAt = Date()
    var slots: [ResultSlot]

    var isRunning: Bool { slots.contains(where: \.isActive) }
    var totalCost: Double { slots.compactMap(\.cost).reduce(0, +) }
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

    init(model: ImageModel = .default) {
        resolution = model.defaultResolution
        grounding = model.defaultGrounding
    }

    /// Reajusta los valores al cambiar de modelo (lo que no existe en el nuevo pasa al equivalente).
    mutating func adapt(to model: ImageModel) {
        aspectRatio = model.convertAspectRatio(aspectRatio)
        resolution = model.convertResolution(resolution)
        if !model.supportsGroundingModes, grounding == .force { grounding = .auto }
        safety = SafetyTolerance.clamp(safety, for: model.endpoint)
    }

    func options(outputFormat: ToolOutputFormat) -> FluxImageOptions {
        FluxImageOptions(aspectRatio: aspectRatio, resolution: resolution, safetyTolerance: safety,
                         grounding: grounding, quality: quality, outputFormat: outputFormat,
                         width: width, height: height, seed: seed, steps: steps)
    }
}

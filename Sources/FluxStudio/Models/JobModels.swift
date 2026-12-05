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

/// Parámetros elegidos en la barra de prompt para FLUX 3 Image.
struct ImageParams {
    var aspectRatio = "auto"
    var resolution = "1k"
    var count = 1
    var safety = SafetyTolerance.defaultValue
    var grounding = true
}

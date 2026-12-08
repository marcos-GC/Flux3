import Foundation

/// Endpoints de BFL que usa la app. `nanoBanana3` no es de BFL: es el modelo de imagen de Google
/// (API de Gemini), que se trata como un endpoint más para que resultados, historial y «Reutilizar»
/// funcionen igual. Sus peticiones las envía `GoogleClient`, no `BFLClient`.
public enum BFLEndpoint: String, CaseIterable, Codable, Sendable {
    case flux3Image
    case flux31Image
    case flux3ImageKlein
    case nanoBanana3
    case flux3Video
    case videoEdit
    case videoUpscale
    case outpaint
    case erase
    case deblur
    case vto

    public var path: String {
        switch self {
        case .flux3Image: return "v1/flux-3-image"
        case .flux31Image: return "v1/flux-3.1-image"
        case .flux3ImageKlein: return "v1/flux-3-image-klein"
        case .nanoBanana3: return "google/gemini-nano-banana-3"
        case .flux3Video: return "v1/flux-3-video"
        case .videoEdit: return "v1/flux-tools/video-edit-v1"
        case .videoUpscale: return "v1/flux-tools/video-upscale-v1"
        case .outpaint: return "v1/flux-tools/outpainting-v1"
        case .erase: return "v1/flux-tools/erase-v1"
        case .deblur: return "v1/flux-tools/deblur-v1"
        case .vto: return "v1/flux-tools/vto-v2"
        }
    }

    public var displayName: String {
        switch self {
        case .flux3Image: return "FLUX 3 Image"
        case .flux31Image: return "FLUX 3.1 Image"
        case .flux3ImageKlein: return "FLUX 3 Image Klein"
        case .nanoBanana3: return "Nano Banana 3"
        case .flux3Video: return "FLUX 3 Video"
        case .videoEdit: return "FLUX Video Edit"
        case .videoUpscale: return "FLUX Video Upscale"
        case .outpaint: return "Outpainting"
        case .erase: return "Erase"
        case .deblur: return "Deblur"
        case .vto: return "Virtual Try-On"
        }
    }

    /// Prefijo para los nombres de archivo guardados.
    public var filePrefix: String {
        switch self {
        case .flux3Image: return "flux3-image"
        case .flux31Image: return "flux31-image"
        case .flux3ImageKlein: return "flux3-klein"
        case .nanoBanana3: return "nano-banana-3"
        case .flux3Video: return "flux3-video"
        case .videoEdit: return "video-edit"
        case .videoUpscale: return "video-upscale"
        case .outpaint: return "outpaint"
        case .erase: return "erase"
        case .deblur: return "deblur"
        case .vto: return "vto"
        }
    }

    /// Los vídeos tardan minutos: BFL recomienda consultar cada ~6 s.
    public var pollInterval: TimeInterval {
        isVideo ? 6 : 1
    }

    public var pollTimeout: TimeInterval {
        isVideo ? 90 * 60 : 15 * 60
    }

    /// Lo sirve Google (API de Gemini) en vez de BFL.
    public var isGoogle: Bool { self == .nanoBanana3 }

    public var isVideo: Bool {
        switch self {
        case .flux3Video, .videoEdit, .videoUpscale: return true
        default: return false
        }
    }
}

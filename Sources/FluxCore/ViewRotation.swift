import Foundation

/// «Girar vista» del Collage: la misma pieza vista desde otro ángulo, con
/// `fal-ai/qwen-image-edit-2511-multiple-angles`. Los ángulos no son relativos a la foto: son
/// vistas respecto al frente del objeto («tres cuartos derecha, a la altura de los ojos»).
public enum ViewRotation {
    /// Desde dónde se mira el objeto, girando alrededor de él.
    public enum Side: Int, CaseIterable, Codable, Sendable, Identifiable {
        case front = 0, frontRight = 45, right = 90, backRight = 135
        case back = 180, backLeft = 225, left = 270, frontLeft = 315

        public var id: Int { rawValue }
        /// Grados que espera fal (0 = de frente, 90 = lado derecho, 180 = por detrás, 270 = lado izquierdo).
        public var degrees: Double { Double(rawValue) }
        public var title: String {
            switch self {
            case .front: return "De frente"
            case .frontRight: return "Tres cuartos derecha"
            case .right: return "Lado derecho"
            case .backRight: return "Trasera derecha"
            case .back: return "Por detrás"
            case .backLeft: return "Trasera izquierda"
            case .left: return "Lado izquierdo"
            case .frontLeft: return "Tres cuartos izquierda"
            }
        }
    }

    /// Altura de la cámara.
    public enum Height: Int, CaseIterable, Codable, Sendable, Identifiable {
        case low = -30, eyeLevel = 0, elevated = 30, high = 60

        public var id: Int { rawValue }
        public var degrees: Double { Double(rawValue) }
        public var title: String {
            switch self {
            case .low: return "Desde abajo"
            case .eyeLevel: return "A la altura de los ojos"
            case .elevated: return "Algo desde arriba"
            case .high: return "Muy desde arriba"
            }
        }
    }

    /// Alturas de cámara que acepta el modelo, en grados.
    public static let minVertical = -30.0
    public static let maxVertical = 90.0

    /// Precio de fal: 0,035 $ por megapíxel de la imagen devuelta (comprobado el 6-12-2026).
    public static let dollarsPerMegapixel = 0.035

    /// Coste aproximado en dólares de girar una imagen de ese tamaño (fal cobra por megapíxel y
    /// devuelve la imagen al tamaño de la de entrada).
    public static func cost(width: Int, height: Int) -> Double {
        Double(max(1, width)) * Double(max(1, height)) / 1_000_000 * dollarsPerMegapixel
    }
}

/// `POST fal-ai/qwen-image-edit-2511-multiple-angles`.
public struct MultipleAnglesRequest: Encodable, Equatable, Sendable {
    public var imageURLs: [String]
    public var horizontalAngle: Double
    public var verticalAngle: Double
    /// 0 = plano abierto, 5 = medio, 10 = primer plano.
    public var zoom: Double
    public var numImages: Int
    public var outputFormat: String

    enum CodingKeys: String, CodingKey {
        case zoom
        case imageURLs = "image_urls"
        case horizontalAngle = "horizontal_angle"
        case verticalAngle = "vertical_angle"
        case numImages = "num_images"
        case outputFormat = "output_format"
    }

    public init(imageURL: String, side: ViewRotation.Side, height: ViewRotation.Height) {
        self.init(imageURL: imageURL, side: side, verticalDegrees: height.degrees)
    }

    /// Con la altura exacta de la cámara en grados (fal acepta de −30 a 90).
    public init(imageURL: String, side: ViewRotation.Side, verticalDegrees: Double) {
        self.imageURLs = [imageURL]
        self.horizontalAngle = side.degrees
        self.verticalAngle = min(ViewRotation.maxVertical, max(ViewRotation.minVertical, verticalDegrees.rounded()))
        self.zoom = 5
        self.numImages = 1
        self.outputFormat = "png"
    }
}

public struct MultipleAnglesResponse: Decodable, Equatable, Sendable {
    public let images: [FalImage]
}

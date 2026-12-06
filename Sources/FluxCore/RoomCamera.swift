import CoreGraphics
import Foundation

/// La cámara con la que se hizo la foto de la habitación y el plano de su suelo, sacados de una
/// sola foto con MoGe-3 (fal.ai). Sirve para saber con qué ángulo hay que ver un mueble según
/// dónde se coloque, a qué tamaño dibujarlo y por dónde pasa el horizonte.
///
/// Coordenadas de cámara: x a la derecha, y hacia abajo, z hacia delante, en metros.
/// El suelo es el plano `normal · P + offset = 0`, con `normal` apuntando hacia arriba.
public struct RoomCamera: Codable, Equatable, Sendable {
    public var imageWidth: Double
    public var imageHeight: Double
    /// Distancias focales en píxeles de la foto.
    public var fx: Double
    public var fy: Double
    public var normal: [Double]
    /// Altura de la cámara sobre el suelo, en metros.
    public var offset: Double

    /// La misma cámara con otra altura (calibrada a mano): cambia la escala, no los ángulos.
    public func withHeight(_ meters: Double) -> RoomCamera {
        var copy = self
        copy.offset = min(10, max(0.2, meters))
        return copy
    }

    public init(imageWidth: Double, imageHeight: Double, fx: Double, fy: Double, normal: [Double], offset: Double) {
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.fx = fx
        self.fy = fy
        self.normal = normal
        self.offset = offset
    }

    private var cx: Double { imageWidth / 2 }
    private var cy: Double { imageHeight / 2 }
    private var n: Vec3 { Vec3(normal[0], normal[1], normal[2]) }

    public var cameraHeight: Double { offset }
    /// Campo de visión horizontal en grados.
    public var fieldOfView: Double { 2 * atan(imageWidth / (2 * fx)) * 180 / .pi }
    /// Grados que la cámara mira hacia abajo (negativo = hacia arriba).
    public var pitchDown: Double { asin(max(-1, min(1, -n.z))) * 180 / .pi }

    private func ray(_ p: CGPoint) -> Vec3 { Vec3((Double(p.x) - cx) / fx, (Double(p.y) - cy) / fy, 1) }

    /// Punto del suelo (en metros) que se ve en ese píxel; nil por encima del horizonte.
    func ground(at p: CGPoint) -> Vec3? {
        let r = ray(p)
        let denominator = n.dot(r)
        guard denominator < -1e-6 else { return nil }
        return r * (-offset / denominator)
    }

    /// Distancia de la cámara al punto del suelo que se ve en ese píxel, en metros.
    public func distance(at p: CGPoint) -> Double? { ground(at: p)?.length }

    /// Con cuántos grados «desde arriba» se ve algo apoyado en el suelo en ese píxel.
    public func viewElevation(at p: CGPoint) -> Double? {
        guard let g = ground(at: p), g.length > 0 else { return nil }
        return asin(min(1, abs(n.dot(g * (1 / g.length))))) * 180 / .pi
    }

    /// Píxeles que ocupa un metro (de frente a la cámara) apoyado en el suelo en ese píxel.
    public func pixelsPerMeter(at p: CGPoint) -> Double? {
        guard let g = ground(at: p), g.z > 0.01 else { return nil }
        return fx / g.z
    }

    /// Altura (y, en píxeles) del horizonte en la columna `x`.
    public func horizonY(atX x: Double) -> Double? {
        guard abs(n.y) > 1e-6 else { return nil }
        return cy - fy * (n.x * (x - cx) / fx + n.z) / n.y
    }

    func project(_ p: Vec3) -> CGPoint? {
        guard p.z > 0.05 else { return nil }
        return CGPoint(x: fx * p.x / p.z + cx, y: fy * p.y / p.z + cy)
    }

    /// Rejilla del suelo como líneas en píxeles de la foto: cuadros de `spacing` metros hasta
    /// `depth` metros de fondo y `halfWidth` a cada lado, empezando bajo la cámara.
    public func floorGrid(spacing: Double = 0.5, depth: Double = 12, halfWidth: Double = 8) -> [[CGPoint]] {
        guard spacing > 0 else { return [] }
        var side = n.cross(Vec3(0, 0, 1))
        guard side.length > 1e-6 else { return [] }
        side = side * (1 / side.length)
        var forward = n.cross(side)
        if forward.z < 0 { forward = forward * -1 }
        let foot = n * -offset
        var lines: [[CGPoint]] = []
        func segment(_ a: Vec3, _ b: Vec3) {
            var current: [CGPoint] = []
            let steps = 48
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let point = a + (b - a) * t
                if let p = project(point), abs(p.x) < imageWidth * 4, abs(p.y) < imageHeight * 4 {
                    current.append(p)
                } else if current.count > 1 {
                    lines.append(current); current = []
                } else {
                    current = []
                }
            }
            if current.count > 1 { lines.append(current) }
        }
        var offsetAcross = -halfWidth
        while offsetAcross <= halfWidth + 1e-9 {
            segment(foot + side * offsetAcross + forward * 0.3, foot + side * offsetAcross + forward * depth)
            offsetAcross += spacing
        }
        var along = spacing
        while along <= depth + 1e-9 {
            segment(foot + side * -halfWidth + forward * along, foot + side * halfWidth + forward * along)
            along += spacing
        }
        return lines
    }

    // MARK: Dónde se ve el suelo

    /// Qué partes de la foto son suelo de verdad (no pared ni muebles): una rejilla de
    /// `columns` × filas proporcionales, 255 = suelo. Se calcula con la misma nube de puntos.
    public func floorMask(points: [SIMD3<Float>], columns: Int = 400) -> RoomFloorMask {
        let width = max(8, columns)
        let height = max(4, Int((Double(width) * imageHeight / max(imageWidth, 1)).rounded()))
        var hits = [UInt16](repeating: 0, count: width * height)
        var seen = [UInt16](repeating: 0, count: width * height)
        let sx = Double(width) / imageWidth, sy = Double(height) / imageHeight
        for p in points {
            let point = Vec3(Double(p.x), Double(p.y), Double(p.z))
            guard point.z > 0.05, let pixel = project(point) else { continue }
            let col = Int(Double(pixel.x) * sx), row = Int(Double(pixel.y) * sy)
            guard col >= 0, col < width, row >= 0, row < height else { continue }
            let index = row * width + col
            if seen[index] < .max { seen[index] += 1 }
            // Tolerancia que crece con la distancia (la profundidad lejana es menos precisa).
            if abs(n.dot(point) + offset) < max(0.03, point.z * 0.012), hits[index] < .max { hits[index] += 1 }
        }
        var values = [UInt8](repeating: 0, count: width * height)
        for i in 0..<values.count where seen[i] > 0 && hits[i] * 2 >= seen[i] { values[i] = 255 }
        // Cierra huecos sueltos (dilatar y luego erosionar una celda).
        values = RoomFloorMask.morph(values, width: width, height: height, grow: true)
        values = RoomFloorMask.morph(values, width: width, height: height, grow: false)
        return RoomFloorMask(width: width, height: height, values: values)
    }

    // MARK: Ajuste del suelo

    /// Busca el suelo en una nube de puntos (en coordenadas de cámara, metros) y devuelve la
    /// cámara. `focalX`/`focalY` son las focales normalizadas que da MoGe (fx/ancho, fy/alto).
    /// nil si no hay un suelo claro en la parte baja de la foto.
    public static func fit(points: [SIMD3<Float>], focalX: Double, focalY: Double,
                           imageWidth: Double, imageHeight: Double, seed: UInt64 = 7) -> RoomCamera? {
        guard imageWidth > 0, imageHeight > 0, focalX > 0, focalY > 0 else { return nil }
        let fx = focalX * imageWidth, fy = focalY * imageHeight
        // Solo lo que se ve en la parte baja de la foto: ahí está el suelo.
        var candidates: [Vec3] = []
        candidates.reserveCapacity(points.count / 3)
        for p in points {
            let z = Double(p.z)
            guard z > 0.05 else { continue }
            let v = fy * Double(p.y) / z + imageHeight / 2
            if v > imageHeight * 0.55 { candidates.append(Vec3(Double(p.x), Double(p.y), z)) }
        }
        guard candidates.count >= 200 else { return nil }
        if candidates.count > 20_000 {
            let step = candidates.count / 20_000 + 1
            candidates = stride(from: 0, to: candidates.count, by: step).map { candidates[$0] }
        }
        let depths = candidates.map(\.z).sorted()
        let tolerance = max(0.005, depths[depths.count / 2] * 0.006)
        var random = SplitMix64(seed: seed)
        var best: (count: Int, n: Vec3, d: Double)?
        for _ in 0..<500 {
            let a = candidates[Int(random.next() % UInt64(candidates.count))]
            let b = candidates[Int(random.next() % UInt64(candidates.count))]
            let c = candidates[Int(random.next() % UInt64(candidates.count))]
            var normal = (b - a).cross(c - a)
            let length = normal.length
            guard length > 1e-9 else { continue }
            normal = normal * (1 / length)
            // Un suelo, no una pared: su normal es sobre todo vertical.
            guard abs(normal.y) > 0.5 else { continue }
            let d = -normal.dot(a)
            var count = 0
            for p in candidates where abs(normal.dot(p) + d) < tolerance { count += 1 }
            if count > (best?.count ?? 0) { best = (count, normal, d) }
        }
        guard let found = best, Double(found.count) >= Double(candidates.count) * 0.08 else { return nil }
        // Mínimos cuadrados sobre los puntos del plano: y = a·x + b·z + c.
        let inliers = candidates.filter { abs(found.n.dot($0) + found.d) < tolerance }
        guard let (a, b, c) = leastSquaresPlane(inliers) else { return nil }
        let scale = 1 / (a * a + 1 + b * b).squareRoot()
        // a·x − y + b·z + c = 0; la normal hacia arriba tiene y negativa.
        let normal = [a * scale, -scale, b * scale]
        let offset = c * scale
        guard offset > 0.05, offset < 50 else { return nil }
        return RoomCamera(imageWidth: imageWidth, imageHeight: imageHeight, fx: fx, fy: fy, normal: normal, offset: offset)
    }

    private static func leastSquaresPlane(_ points: [Vec3]) -> (Double, Double, Double)? {
        guard points.count >= 3 else { return nil }
        var sxx = 0.0, sxz = 0.0, sx = 0.0, szz = 0.0, sz = 0.0, sxy = 0.0, szy = 0.0, sy = 0.0
        for p in points {
            sxx += p.x * p.x; sxz += p.x * p.z; sx += p.x
            szz += p.z * p.z; sz += p.z
            sxy += p.x * p.y; szy += p.z * p.y; sy += p.y
        }
        let count = Double(points.count)
        // Sistema 3×3 (regla de Cramer).
        let m = [[sxx, sxz, sx], [sxz, szz, sz], [sx, sz, count]]
        let r = [sxy, szy, sy]
        func det(_ m: [[Double]]) -> Double {
            m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1])
                - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
                + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
        }
        let base = det(m)
        guard abs(base) > 1e-12 else { return nil }
        func replaced(_ column: Int) -> [[Double]] {
            var copy = m
            for row in 0..<3 { copy[row][column] = r[row] }
            return copy
        }
        return (det(replaced(0)) / base, det(replaced(1)) / base, det(replaced(2)) / base)
    }
}

struct Vec3: Equatable, Sendable {
    var x, y, z: Double
    init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
    var length: Double { (x * x + y * y + z * z).squareRoot() }
    func dot(_ o: Vec3) -> Double { x * o.x + y * o.y + z * o.z }
    func cross(_ o: Vec3) -> Vec3 { Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x) }
    static func + (l: Vec3, r: Vec3) -> Vec3 { Vec3(l.x + r.x, l.y + r.y, l.z + r.z) }
    static func - (l: Vec3, r: Vec3) -> Vec3 { Vec3(l.x - r.x, l.y - r.y, l.z - r.z) }
    static func * (l: Vec3, r: Double) -> Vec3 { Vec3(l.x * r, l.y * r, l.z * r) }
}

/// Generador sencillo y repetible (el mismo resultado con la misma foto).
struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Zonas de la foto que son suelo (255) y las que no (0), a baja resolución.
public struct RoomFloorMask: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let values: [UInt8]

    public init(width: Int, height: Int, values: [UInt8]) {
        self.width = width
        self.height = height
        self.values = values
    }

    /// Fracción de la foto que es suelo.
    public var coverage: Double {
        values.isEmpty ? 0 : Double(values.filter { $0 > 0 }.count) / Double(values.count)
    }

    /// ¿Es suelo el punto (x, y) en píxeles de una foto de `imageWidth` × `imageHeight`?
    public func isFloor(x: Double, y: Double, imageWidth: Double, imageHeight: Double) -> Bool {
        guard x >= 0, y >= 0 else { return false }
        let col = Int(x / max(imageWidth, 1) * Double(width)), row = Int(y / max(imageHeight, 1) * Double(height))
        guard col >= 0, col < width, row >= 0, row < height else { return false }
        return values[row * width + col] > 0
    }

    /// ¿Hay suelo en ese punto o a `radius` celdas de él? (el apoyo de una pieza cae justo en el
    /// borde entre suelo y mueble, así que se mira un poco alrededor).
    public func isNearFloor(x: Double, y: Double, imageWidth: Double, imageHeight: Double, radius: Int = 3) -> Bool {
        guard x >= 0, y >= 0, imageWidth > 0, imageHeight > 0 else { return false }
        let col = Int(x / imageWidth * Double(width)), row = Int(y / imageHeight * Double(height))
        guard col < width, row < height else { return false }
        for r in max(0, row - radius)...min(height - 1, row + radius) {
            for c in max(0, col - radius)...min(width - 1, col + radius) where values[r * width + c] > 0 {
                return true
            }
        }
        return false
    }

    static func morph(_ values: [UInt8], width: Int, height: Int, grow: Bool) -> [UInt8] {
        var out = values
        for row in 0..<height {
            for col in 0..<width {
                var any = false, all = true
                for dy in -1...1 {
                    for dx in -1...1 {
                        let r = row + dy, c = col + dx
                        let on = r >= 0 && r < height && c >= 0 && c < width ? values[r * width + c] > 0 : !grow
                        any = any || on
                        all = all && on
                    }
                }
                out[row * width + col] = (grow ? any : all) ? 255 : 0
            }
        }
        return out
    }
}

/// Lector de nubes de puntos PLY binarias (las que devuelve MoGe-3 en fal.ai).
public enum PLYPointCloud {
    public enum ReadError: Error, Equatable { case notPLY, unsupportedFormat, missingPositions, truncated }

    /// Posiciones de los vértices, como mucho `maxPoints` (repartidos por todo el archivo), en
    /// coordenadas de cámara con z hacia delante e y hacia abajo. Las nubes que vienen con la
    /// convención de glTF (y arriba, z hacia atrás) se dan la vuelta.
    public static func positions(from data: Data, maxPoints: Int = 200_000) throws -> [SIMD3<Float>] {
        guard let headerEnd = data.range(of: Data("end_header\n".utf8)) else { throw ReadError.notPLY }
        guard let header = String(data: data[data.startIndex..<headerEnd.lowerBound], encoding: .ascii),
              header.hasPrefix("ply") else { throw ReadError.notPLY }
        guard header.contains("format binary_little_endian") else { throw ReadError.unsupportedFormat }
        let sizes = ["char": 1, "uchar": 1, "int8": 1, "uint8": 1, "short": 2, "ushort": 2, "int16": 2, "uint16": 2,
                     "int": 4, "uint": 4, "int32": 4, "uint32": 4, "float": 4, "float32": 4, "double": 8, "float64": 8]
        var vertexCount = 0, stride = 0, inVertex = false
        var offsets: [String: Int] = [:]
        for line in header.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ").map(String.init)
            guard let first = parts.first else { continue }
            if first == "element", parts.count >= 3 {
                inVertex = parts[1] == "vertex"
                if inVertex { vertexCount = Int(parts[2]) ?? 0 }
            } else if first == "property", inVertex, parts.count >= 3 {
                guard parts[1] != "list", let size = sizes[parts[1]] else { throw ReadError.unsupportedFormat }
                if ["x", "y", "z"].contains(parts[2]) {
                    guard size == 4 else { throw ReadError.unsupportedFormat }
                    offsets[parts[2]] = stride
                }
                stride += size
            }
        }
        guard let ox = offsets["x"], let oy = offsets["y"], let oz = offsets["z"], vertexCount > 0, stride > 0 else {
            throw ReadError.missingPositions
        }
        let start = headerEnd.upperBound
        guard data.endIndex - start >= vertexCount * stride else { throw ReadError.truncated }
        let step = max(1, vertexCount / max(1, maxPoints))
        var result: [SIMD3<Float>] = []
        result.reserveCapacity(vertexCount / step + 1)
        var behind = 0
        data.withUnsafeBytes { raw in
            let base = start - data.startIndex
            var index = 0
            while index < vertexCount {
                let at = base + index * stride
                let x = raw.loadUnaligned(fromByteOffset: at + ox, as: Float32.self)
                let y = raw.loadUnaligned(fromByteOffset: at + oy, as: Float32.self)
                let z = raw.loadUnaligned(fromByteOffset: at + oz, as: Float32.self)
                if x.isFinite, y.isFinite, z.isFinite {
                    result.append(SIMD3(x, y, z))
                    if z < 0 { behind += 1 }
                }
                index += step
            }
        }
        if behind * 2 > result.count {
            result = result.map { SIMD3($0.x, -$0.y, -$0.z) }
        }
        return result
    }
}

/// `POST microsoft/moge-3`: geometría métrica y cámara a partir de una sola foto.
public struct MoGeRequest: Encodable, Equatable, Sendable {
    public var imageURL: String
    public var exportGLB = false
    public var exportPLY = true

    enum CodingKeys: String, CodingKey {
        case imageURL = "image_url"
        case exportGLB = "export_glb"
        case exportPLY = "export_ply"
    }

    public init(imageURL: String) { self.imageURL = imageURL }
}

public struct MoGeResponse: Decodable, Equatable, Sendable {
    public struct File: Decodable, Equatable, Sendable { public let url: String }
    public let pointCloud: File?
    public let fovX: Double
    public let fovY: Double
    /// Matriz 3×3 normalizada [[fx,0,cx],[0,fy,cy],[0,0,1]].
    public let intrinsics: [[Double]]

    enum CodingKeys: String, CodingKey {
        case intrinsics
        case pointCloud = "point_cloud"
        case fovX = "fov_x"
        case fovY = "fov_y"
    }

    public var focalX: Double? { intrinsics.first?.first }
    public var focalY: Double? { intrinsics.count > 1 && intrinsics[1].count > 1 ? intrinsics[1][1] : nil }
}

public enum RoomReading {
    /// Precio de fal para MoGe-3: 0,015 $ por megapíxel (comprobado el 6-12-2026).
    public static let dollarsPerMegapixel = 0.015
    /// Lado máximo que acepta MoGe-3 (más grande lo rechaza con «image_too_large»).
    public static let maxSide: CGFloat = 2048
    /// Lado con el que se envía la foto: la cámara sale igual y la nube de puntos pesa unos 25 MB
    /// en vez de 65–90 MB con 2048 px (medido el 6-12-2026).
    public static let uploadSide: CGFloat = 1280
    public static func cost(width: Int, height: Int) -> Double {
        Double(max(1, width)) * Double(max(1, height)) / 1_000_000 * dollarsPerMegapixel
    }
}

extension ViewRotation.Height {
    /// La altura de «Girar vista» más cercana a esos grados de vista desde arriba.
    public static func nearest(toElevation degrees: Double) -> ViewRotation.Height {
        allCases.min { abs($0.degrees - degrees) < abs($1.degrees - degrees) } ?? .eyeLevel
    }
}

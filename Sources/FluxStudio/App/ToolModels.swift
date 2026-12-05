import AppKit
import FluxCore
import SwiftUI

/// Imagen de entrada de una herramienta. Se muestra al momento y se prepara para enviar
/// (reducir y codificar) solo al generar, no al seleccionarla.
@MainActor
final class ToolImage {
    let url: URL
    let image: NSImage
    /// Tamaño en píxeles de lo que se enviará (puede ser menor que el original).
    let size: CGSize
    private var prepared: ImageEncoder.Encoded?

    private init(url: URL, image: NSImage, size: CGSize) {
        self.url = url
        self.image = image
        self.size = size
    }

    static func load(_ url: URL) async throws -> ToolImage {
        let size = await Task.detached(priority: .userInitiated) { ImageEncoder.uploadSize(fileURL: url) }.value
        // Se decodifica fuera del hilo principal (una foto 4K tarda lo bastante como para dar un tirón).
        guard let size, let image = await ThumbnailLoader.load(url, maxPixelSize: 4096) else {
            throw ImageEncoder.EncodeError.unreadable
        }
        return ToolImage(url: url, image: image, size: CGSize(width: size.width, height: size.height))
    }

    /// Imagen lista para enviar (se calcula la primera vez y se reutiliza).
    func encoded() async throws -> ImageEncoder.Encoded {
        if let prepared { return prepared }
        let url = url
        let encoded = try await Task.detached(priority: .userInitiated) {
            try ImageEncoder.encode(fileURL: url)
        }.value
        prepared = encoded
        return encoded
    }
}

/// Ejecuta una petición de herramienta y guarda sus resultados.
@MainActor
final class ToolRunner: ObservableObject {
    /// Peticiones en marcha. Se pueden lanzar varias seguidas sin esperar.
    @Published private(set) var runningCount = 0
    var isRunning: Bool { runningCount > 0 }
    @Published private(set) var status = ""
    private var tasks: [UUID: Task<Void, Never>] = [:]

    func run<Body: Encodable & Sendable>(
        state: AppState, endpoint: BFLEndpoint, modelName: String, prompt: String, body: Body,
        referenceCount: Int = 0, source: URL? = nil
    ) {
        run(state: state, endpoint: endpoint, modelName: modelName, prompt: prompt,
            referenceCount: referenceCount, source: source) { body }
    }

    /// Igual, pero el cuerpo se prepara al lanzar (p. ej. codificar la imagen de entrada).
    func run<Body: Encodable & Sendable>(
        state: AppState, endpoint: BFLEndpoint, modelName: String, prompt: String,
        referenceCount: Int = 0, source: URL? = nil,
        sentPrompt: String? = nil, prefix: String? = nil,
        transform: AppState.JobTransform? = nil,
        onDone: (@MainActor (URL) -> Void)? = nil,
        prepare: @escaping @MainActor () async throws -> Body
    ) {
        let client: BFLClient
        do {
            client = try state.settings.makeClient()
        } catch {
            state.alert = AppAlert(title: "Falta la API key", message: error.localizedDescription, opensSettings: true)
            return
        }
        runningCount += 1
        status = "Preparando imagen"
        let id = UUID()
        tasks[id] = Task { [weak self] in
            defer {
                self?.tasks[id] = nil
                self?.runningCount -= 1
                if self?.runningCount == 0 { self?.status = "" }
            }
            do {
                let body = try await prepare()
                try Task.checkCancellation()
                let parameters = (try? JSONValue(encoding: body))?.strippingLargeStrings() ?? .null
                self?.status = "Enviando"
                let output = try await state.runJob(
                    client: client, endpoint: endpoint, body: body, modelName: modelName,
                    prefix: prefix ?? endpoint.filePrefix, index: 0, prompt: prompt, sentPrompt: sentPrompt ?? prompt,
                    parameters: parameters, referenceCount: referenceCount, source: source, transform: transform
                ) { [weak self] phase, _, _ in
                    self?.status = PreciseEditModel.describe(phase)
                }
                onDone?(output.stored.fileURL)
            } catch is CancellationError {
            } catch is ReportedJobError {
                // Ya está en la tira como hueco de error con «Reintentar».
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                state.alert = AppAlert(title: "No se ha podido completar", message: error.localizedDescription)
            }
        }
    }

    func cancel() {
        tasks.values.forEach { $0.cancel() }
    }

}

/// Base común: imagen de entrada, tolerancia, formato, semilla y ejecución.
@MainActor
class BaseToolModel: ObservableObject {
    @Published var input: ToolImage?
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var safety: Int
    @Published var format: ToolOutputFormat = .jpeg
    @Published var seedText = ""
    let runner = ToolRunner()
    let endpoint: BFLEndpoint

    init(endpoint: BFLEndpoint, settings: SettingsStore) {
        self.endpoint = endpoint
        self.safety = SafetyTolerance.clamp(settings.defaultSafety, for: endpoint)
        self.format = ToolOutputFormat(rawValue: settings.defaultFormat.rawValue) ?? .jpeg
    }

    var seed: Int? { Int(seedText.trimmingCharacters(in: .whitespaces)) }

    /// Imagen que se está cargando (si se pide otra mientras tanto, gana la última).
    private var loadingURL: URL?

    func load(_ url: URL) {
        willChangeInput()
        isLoading = true
        loadingURL = url
        Task {
            do {
                let loaded = try await ToolImage.load(url)
                guard loadingURL == url else { return }
                input = loaded
                loadError = nil
                didLoadInput()
            } catch {
                guard loadingURL == url else { return }
                loadError = "«\(url.lastPathComponent)»: \(error.localizedDescription)"
            }
            loadingURL = nil
            isLoading = false
        }
    }

    /// Justo antes de cambiar de imagen (para guardar el trabajo a medias de la actual).
    func willChangeInput() {}

    /// Para que cada herramienta ajuste su estado al cambiar de imagen.
    func didLoadInput() {}

    func reset() {
        input = nil
        loadError = nil
    }

    /// Carga la imagen seleccionada en el Estudio si no es ya la de entrada.
    func sync(with url: URL?) {
        guard let url, input?.url != url, loadingURL != url else { return }
        load(url)
    }
}

// MARK: - Ampliar

@MainActor
final class OutpaintModel: BaseToolModel {
    struct Preset: Hashable {
        let label: String
        let ratio: Double?
    }

    static let presets: [Preset] = [
        Preset(label: "Original", ratio: nil), Preset(label: "1:1", ratio: 1), Preset(label: "4:5", ratio: 0.8),
        Preset(label: "3:4", ratio: 0.75), Preset(label: "2:3", ratio: 2.0 / 3.0), Preset(label: "9:16", ratio: 9.0 / 16.0),
        Preset(label: "16:9", ratio: 16.0 / 9.0), Preset(label: "3:2", ratio: 1.5), Preset(label: "4:3", ratio: 4.0 / 3.0),
        Preset(label: "21:9", ratio: 21.0 / 9.0),
    ]
    static let expansions: [Double] = [1, 1.25, 1.5, 2]

    @Published var preset = OutpaintModel.presets[0] { didSet { applyPreset() } }
    @Published var expand = 1.5 { didSet { applyPreset() } }
    @Published var canvasSize = CGSize(width: 1024, height: 1024)
    /// Esquina superior izquierda de la imagen dentro del lienzo; nil = centrada.
    @Published var offset: CGPoint?
    @Published var prompt = ""
    @Published var mode: OutpaintRequest.Mode = .high
    @Published var autoCrop = false
    @Published var disablePup = false

    init(settings: SettingsStore) {
        super.init(endpoint: .outpaint, settings: settings)
    }

    override func didLoadInput() {
        applyPreset()
    }

    func applyPreset() {
        guard let input else { return }
        canvasSize = OutpaintGeometry.canvas(for: input.size, ratio: preset.ratio, expand: expand)
        offset = nil
    }

    func setCanvas(width: Int? = nil, height: Int? = nil) {
        guard let input else { return }
        canvasSize = CGSize(
            width: max(Double(width ?? Int(canvasSize.width)), input.size.width, 64),
            height: max(Double(height ?? Int(canvasSize.height)), input.size.height, 64)
        )
        if let offset { self.offset = OutpaintGeometry.clamp(offset, source: input.size, canvas: canvasSize) }
    }

    var effectiveOffset: CGPoint {
        guard let input else { return .zero }
        return offset ?? OutpaintGeometry.centeredOffset(source: input.size, canvas: canvasSize)
    }

    var canGenerate: Bool {
        guard let input else { return false }
        return canvasSize.width > input.size.width || canvasSize.height > input.size.height
    }

    func generate(state: AppState) {
        guard let input else { return }
        let canvas = canvasSize, offset = offset
        let prompt = prompt, autoCrop = autoCrop, mode = mode, disablePup = disablePup
        let safety = safety, format = format
        let description = prompt.isEmpty ? "Ampliar \(Int(canvas.width))×\(Int(canvas.height))" : prompt
        runner.run(state: state, endpoint: .outpaint, modelName: "Ampliar", prompt: description, source: input.url) {
            let encoded = try await input.encoded()
            // El tamaño real puede diferir en 1 px del calculado: el lienzo nunca es menor que la imagen.
            let source = CGSize(width: encoded.pixelWidth, height: encoded.pixelHeight)
            let width = max(Int(canvas.width), encoded.pixelWidth)
            let height = max(Int(canvas.height), encoded.pixelHeight)
            let fitted = offset.map {
                OutpaintGeometry.clamp($0, source: source, canvas: CGSize(width: width, height: height))
            }
            return OutpaintRequest(
                inputImage: encoded.base64, width: width, height: height,
                prompt: prompt, offset: fitted, autoCrop: autoCrop, mode: mode, disablePup: disablePup,
                safetyTolerance: safety, outputFormat: format
            )
        }
    }
}

// MARK: - Máscara pintada (Borrar y Pintar y rellenar)

/// Base de las herramientas en las que se pinta una máscara con pincel.
@MainActor
class MaskToolModel: BaseToolModel {
    @Published var strokes: [MaskStroke] = []
    @Published var redoStack: [MaskStroke] = []
    @Published var inverted = false
    @Published var isEraser = false
    /// Radio del pincel como fracción del ancho de la imagen.
    @Published var brushRadius = 0.03

    /// Cómo se marca: con pincel o con un polígono de líneas rectas (formas exactas: una mesa, una pared…).
    enum Shape: Hashable { case brush, polygon }
    @Published var shape: Shape = .brush {
        didSet { if shape != .polygon { pendingPolygon = [] } }
    }
    /// Vértices del polígono que se está dibujando (normalizados 0–1). Se cierra al pulsar el primero.
    @Published var pendingPolygon: [CGPoint] = []

    /// Lo pintado en cada imagen durante la sesión: al volver a una imagen, su máscara sigue ahí.
    private struct SavedMask {
        var strokes: [MaskStroke]
        var inverted: Bool
    }
    private var savedMasks: [URL: SavedMask] = [:]

    override func willChangeInput() {
        guard let url = input?.url else { return }
        savedMasks[url] = strokes.isEmpty && !inverted ? nil : SavedMask(strokes: strokes, inverted: inverted)
    }

    override func didLoadInput() {
        clearMask()
        if let url = input?.url, let saved = savedMasks[url] {
            strokes = saved.strokes
            inverted = saved.inverted
        }
    }

    func add(_ stroke: MaskStroke) {
        strokes.append(stroke)
        redoStack.removeAll()
    }

    func addPolygonPoint(_ point: CGPoint) {
        pendingPolygon.append(point)
    }

    var canClosePolygon: Bool { pendingPolygon.count >= 3 }

    /// Cierra el polígono en curso y lo añade a la máscara (marca o desmarca, según el modo).
    func closePolygon() {
        guard canClosePolygon else { return }
        // Sin nada marcado no hay nada que desmarcar: se marca directamente.
        if isEraser && maskIsEmpty { isEraser = false }
        add(MaskStroke(points: pendingPolygon, radius: 0, erases: isEraser, isPolygon: true))
        pendingPolygon = []
    }

    func cancelPolygon() {
        pendingPolygon = []
    }

    /// ⌘Z: si hay un polígono a medias, quita su último vértice; si no, el último trazo.
    func undo() {
        if !pendingPolygon.isEmpty {
            pendingPolygon.removeLast()
            return
        }
        guard let last = strokes.popLast() else { return }
        redoStack.append(last)
    }

    func redo() {
        guard let last = redoStack.popLast() else { return }
        strokes.append(last)
    }

    func clearMask() {
        strokes = []
        redoStack = []
        pendingPolygon = []
        inverted = false
        isEraser = false
    }

    var maskIsEmpty: Bool { MaskRenderer.isEmpty(strokes: strokes, inverted: inverted) }

    struct MaskError: LocalizedError {
        var errorDescription: String? { "No se ha podido crear la máscara." }
    }
}

// MARK: - Borrar

@MainActor
final class EraseModel: MaskToolModel {
    @Published var dilatePixels = 10.0

    init(settings: SettingsStore) {
        super.init(endpoint: .erase, settings: settings)
    }

    func generate(state: AppState) {
        guard let input, !maskIsEmpty else { return }
        let strokes = strokes, inverted = inverted, dilate = Int(dilatePixels)
        let seed = seed, safety = safety, format = format
        runner.run(state: state, endpoint: .erase, modelName: "Borrar", prompt: "Borrar zona pintada", source: input.url) {
            let encoded = try await input.encoded()
            // La máscara se genera al tamaño exacto de la imagen que se envía.
            guard let mask = MaskRenderer.pngData(
                strokes: strokes, inverted: inverted,
                width: encoded.pixelWidth, height: encoded.pixelHeight
            ) else { throw MaskToolModel.MaskError() }
            return EraseRequest(
                image: encoded.base64, mask: mask.base64EncodedString(),
                dilatePixels: dilate, seed: seed, safetyTolerance: safety, outputFormat: format
            )
        }
    }
}

// MARK: - Pintar y rellenar

/// Inpainting con máscara: se pinta una zona y se describe qué poner.
/// - FLUX 3.1 Image: la zona pintada se envía como máscara (`mask`) y la API conserva lo de fuera
///   píxel a píxel.
/// - FLUX 3 Image (sin máscara): se edita la foto con una caja alrededor de lo pintado y después
///   solo se pega lo que hay dentro de la zona pintada (con el borde suavizado).
@MainActor
final class FillModel: MaskToolModel {
    @Published var prompt = ""
    @Published var resolution = ImageModel.default.matchFirstImage
    /// Calidad o rápido (solo FLUX 3.1).
    @Published var quality: QualityMode = .quality
    /// Pegar el resultado solo en la zona pintada (FLUX 3). Si se desactiva, se guarda la imagen tal cual la devuelve FLUX.
    @Published var pasteOnlyMask = true
    /// Píxeles que se agranda la zona pintada (al pegar en FLUX 3; en la máscara en FLUX 3.1).
    @Published var grow = Double(MaskFill.defaultGrow)
    /// Anchura del borde suavizado (al pegar en FLUX 3; franja gris de la máscara en FLUX 3.1).
    @Published var feather = Double(MaskFill.defaultFeather)
    /// Imagen opcional con lo que se quiere poner (p. ej. un sofá concreto).
    @Published var reference: ToolImage?
    @Published var referenceLoading = false
    /// Modelo de imagen elegido (lo fija AppState).
    @Published private(set) var model: ImageModel = .default

    init(settings: SettingsStore) {
        super.init(endpoint: .flux3Image, settings: settings)
        model = settings.imageModel
    }

    override func didLoadInput() {
        super.didLoadInput()
        if let input { resolution = model.suggestedEditResolution(width: input.size.width, height: input.size.height) }
    }

    /// Reajusta las opciones al cambiar de modelo.
    func adapt(to newModel: ImageModel) {
        guard newModel != model else { return }
        model = newModel
        if newModel == .flux31 {
            resolution = newModel.matchFirstImage
        } else if let input {
            resolution = newModel.suggestedEditResolution(width: input.size.width, height: input.size.height)
        } else {
            resolution = newModel.convertResolution(resolution, forEdit: true)
        }
        safety = SafetyTolerance.clamp(safety, for: newModel.endpoint)
    }

    override func reset() {
        super.reset()
        reference = nil
    }

    func loadReference(_ url: URL) {
        referenceLoading = true
        Task {
            do {
                reference = try await ToolImage.load(url)
            } catch {
                loadError = "«\(url.lastPathComponent)»: \(error.localizedDescription)"
            }
            referenceLoading = false
        }
    }

    var canGenerate: Bool {
        input != nil && !maskIsEmpty && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Prompt exacto que se envía (o nil si aún no hay zona pintada).
    var sentPrompt: String? {
        guard let input, !maskIsEmpty else { return nil }
        if model.supportsMask {
            return MaskFill.flux31Prompt(instruction: prompt, hasReference: reference != nil)
        }
        guard let box = MaskFill.paintedBox(strokes: strokes, inverted: inverted,
                                            imageWidth: input.size.width, imageHeight: input.size.height)
        else { return nil }
        return MaskFill.prompt(instruction: prompt, box: box, imageWidth: input.size.width,
                               imageHeight: input.size.height, hasReference: reference != nil)
    }

    func generate(state: AppState) {
        guard canGenerate, let input, let sent = sentPrompt else { return }
        let reference = reference
        let instruction = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let strokes = strokes, inverted = inverted
        let format = format, model = model
        let grow = Int(grow), feather = Int(feather)
        let originalURL = input.url
        let options = FluxImageOptions(
            aspectRatio: model.editAspectRatio, resolution: resolution, safetyTolerance: safety,
            grounding: model.defaultGrounding, quality: quality,
            outputFormat: format == .png ? .png : .jpeg
        )
        var transform: AppState.JobTransform?
        if !model.supportsMask && pasteOnlyMask {
            transform = { (generated: Data) async throws -> (data: Data, mimeType: String) in
                try await Task.detached(priority: .userInitiated) { () throws -> (data: Data, mimeType: String) in
                    let original = try Data(contentsOf: originalURL)
                    return try MaskFill.compositeFile(
                        originalData: original, generatedData: generated, strokes: strokes, inverted: inverted,
                        grow: grow, feather: feather, format: format
                    )
                }.value
            }
        }
        runner.run(state: state, endpoint: model.endpoint, modelName: "Pintar y rellenar", prompt: instruction,
                   referenceCount: reference == nil ? 0 : 1, source: originalURL,
                   sentPrompt: sent, prefix: "fill", transform: transform) { () async throws -> FluxImageRequest in
            let photo = try await input.encoded()
            var images = [photo.base64]
            if let reference { images.append(try await reference.encoded().base64) }
            guard model.supportsMask else {
                return model.request(prompt: sent, images: images, options: options)
            }
            // La máscara, al tamaño exacto de la imagen que se envía (misma proporción que la imagen 1).
            let mask = try await Task.detached(priority: .userInitiated) { () throws -> String in
                guard let png = MaskFill.flux31MaskPNG(strokes: strokes, inverted: inverted,
                                                       width: photo.pixelWidth, height: photo.pixelHeight,
                                                       grow: grow, feather: feather)
                else { throw MaskToolModel.MaskError() }
                return png.base64EncodedString()
            }.value
            return model.request(prompt: sent, images: images, options: options, mask: mask)
        }
    }
}

// MARK: - Deblur

@MainActor
final class DeblurModel: BaseToolModel {
    init(settings: SettingsStore) {
        super.init(endpoint: .deblur, settings: settings)
    }

    func generate(state: AppState) {
        guard let input else { return }
        let seed = seed, safety = safety, format = format
        runner.run(state: state, endpoint: .deblur, modelName: "Enfocar", prompt: "Quitar desenfoque", source: input.url) {
            let encoded = try await input.encoded()
            return DeblurRequest(image: encoded.base64, seed: seed, safetyTolerance: safety, outputFormat: format)
        }
    }
}

// MARK: - Probador

@MainActor
final class TryOnModel: BaseToolModel {
    @Published var garment: ToolImage?
    @Published var garmentLoading = false
    @Published var garmentDescription = ""
    @Published var customPrompt: String?

    init(settings: SettingsStore) {
        super.init(endpoint: .vto, settings: settings)
    }

    func loadGarment(_ url: URL) {
        garmentLoading = true
        Task {
            do {
                garment = try await ToolImage.load(url)
            } catch {
                loadError = "«\(url.lastPathComponent)»: \(error.localizedDescription)"
            }
            garmentLoading = false
        }
    }

    var prompt: String {
        customPrompt ?? TryOnRequest.prompt(forGarment: garmentDescription)
    }

    override func reset() {
        super.reset()
        garment = nil
    }

    func generate(state: AppState) {
        guard let input, let garment else { return }
        let prompt = prompt, seed = seed, safety = safety, format = format
        runner.run(state: state, endpoint: .vto, modelName: "Probador", prompt: prompt,
                   referenceCount: 1, source: input.url) {
            let person = try await input.encoded()
            let clothing = try await garment.encoded()
            return TryOnRequest(prompt: prompt, person: person.base64, garment: clothing.base64,
                                seed: seed, safetyTolerance: safety, outputFormat: format)
        }
    }
}

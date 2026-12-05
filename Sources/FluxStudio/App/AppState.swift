import AppKit
import Combine
import FluxCore
import SwiftUI

struct AppAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var opensSettings = false
}

/// Herramientas del Estudio: todas trabajan sobre la imagen seleccionada.
enum WorkspaceTool: String, CaseIterable, Identifiable {
    case generate, edit, fill, collage, erase, outpaint, deblur, tryOn, video

    var id: String { rawValue }

    var title: String {
        switch self {
        case .generate: return "Generar"
        case .edit: return "Editar"
        case .fill: return "Rellenar"
        case .collage: return "Collage"
        case .erase: return "Borrar"
        case .outpaint: return "Ampliar"
        case .deblur: return "Deblur"
        case .tryOn: return "Probador"
        case .video: return "Vídeo"
        }
    }

    var icon: String {
        switch self {
        case .generate: return "sparkles"
        case .edit: return "selection.pin.in.out"
        case .fill: return "paintbrush"
        case .collage: return "square.3.layers.3d"
        case .erase: return "eraser"
        case .outpaint: return "arrow.up.left.and.arrow.down.right"
        case .deblur: return "camera.aperture"
        case .tryOn: return "tshirt"
        case .video: return "film"
        }
    }

    var help: String {
        switch self {
        case .generate: return "Generar imágenes nuevas con FLUX 3 Image"
        case .edit: return "Editar: describe un cambio o dibuja regiones con instrucciones"
        case .fill: return "Pintar y rellenar: pinta una zona (o márcala con líneas rectas) y describe qué poner; solo cambia lo pintado"
        case .collage: return "Collage: coloca objetos sobre una foto y conviértelo en una foto realista"
        case .erase: return "Borrar objetos pintando encima"
        case .outpaint: return "Ampliar: extender la imagen más allá de sus bordes"
        case .deblur: return "Quitar el desenfoque"
        case .tryOn: return "Probador: vestir a la persona con una prenda"
        case .video: return "Crear un vídeo a partir de la imagen"
        }
    }

    /// Las herramientas de edición necesitan una imagen seleccionada (no un vídeo).
    var needsImage: Bool { self != .generate && self != .video && self != .collage }
}

/// Qué hacer con la imagen seleccionada al pulsar generar.
enum FocusedImageUse {
    /// Se envía como primera imagen y el prompt describe el cambio.
    case edit
    /// Se añade como referencia más.
    case reference
    /// No se usa: imagen nueva solo con el prompt y las referencias.
    case ignore
}

/// Aviso discreto de un resultado que ha llegado mientras trabajabas en otra imagen.
struct ReadyNotice: Equatable {
    let id = UUID()
    let url: URL
    let label: String
}

/// Petición en curso (se muestra en la tira de resultados).
struct ActiveJob: Identifiable, Equatable {
    let id = UUID()
    let label: String
    var status: String
}

/// Estado principal de la app: modo activo, feed y generaciones en curso.
@MainActor
final class AppState: ObservableObject {
    @Published var mode: AppMode = .generate
    @Published var feed: [FeedItem] = []
    @Published var prompt = ""
    @Published var imageParams = ImageParams()
    @Published var references: [ReferenceImage] = []
    @Published var sessionCredits: Double = 0
    @Published var alert: AppAlert?
    /// Imagen seleccionada en el Estudio (todas las herramientas trabajan sobre ella).
    @Published var focusedURL: URL? {
        didSet {
            if compareURL != nil && (focusedURL == nil || focusedURL == compareURL) { compareURL = nil }
            guard focusedURL != oldValue, let url = focusedURL else { return }
            unseenResults.remove(url)
            if readyNotice?.url == url { readyNotice = nil }
            // Un vídeo no se puede abrir en las herramientas de imagen: se pasa a Vídeo.
            if VideoModel.isVideo(url), tool.needsImage { selectTool(.video) }
        }
    }
    @Published var tool: WorkspaceTool = .generate
    /// Resultados que han llegado sin seleccionarse (se marcan «Nuevo» en la tira).
    @Published private(set) var unseenResults: Set<URL> = []
    @Published var readyNotice: ReadyNotice?
    /// Pregunta qué hacer con la imagen seleccionada antes de generar.
    @Published var askFocusedUse = false
    /// Confirmación de «Nuevo» cuando hay algo escrito.
    @Published var confirmNew = false
    /// Imágenes pegadas con ⌘V a la espera de elegir «Editar» o «Referencia».
    @Published var pendingPaste: [URL] = []
    /// Prompt y parámetros copiados con «Copiar prompt y parámetros» (⌥⌘C).
    @Published var copiedRecipe: PromptRecipe?
    /// Hoja abierta de «Guardar en Prompts guardados».
    @Published var recipeDraft: RecipeDraft?
    /// Aviso breve abajo (p. ej. «Prompt copiado»).
    @Published var notice: String?
    /// Segunda imagen para comparar con la seleccionada (⌘-clic en la tira o «Comparar con…»).
    @Published var compareURL: URL?
    @Published var activeJobs: [ActiveJob] = []
    /// De qué imagen sale cada resultado (para Antes / Después).
    @Published private(set) var parents: [URL: URL] = [:]

    let settings: SettingsStore
    let history: HistoryStore
    let preciseEdit: PreciseEditModel
    let outpaint: OutpaintModel
    let erase: EraseModel
    let fill: FillModel
    let deblur: DeblurModel
    let tryOn: TryOnModel
    let video: VideoModel
    let collage: CollageModel
    let library: PromptLibrary
    /// Asistente de prompts (chat con Claude en el panel lateral).
    let assistant: AssistantStore
    private var tasks: [UUID: [Task<Void, Never>]] = [:]
    private var cancellables: Set<AnyCancellable> = []
    /// Petición a la que pertenece cada resultado (las variantes de una misma petición).
    private var resultGroups: [URL: UUID] = [:]

    init(settings: SettingsStore) {
        self.settings = settings
        self.history = HistoryStore(settings: settings)
        self.preciseEdit = PreciseEditModel()
        self.outpaint = OutpaintModel(settings: settings)
        self.erase = EraseModel(settings: settings)
        self.fill = FillModel(settings: settings)
        self.deblur = DeblurModel(settings: settings)
        self.tryOn = TryOnModel(settings: settings)
        self.video = VideoModel(settings: settings)
        self.collage = CollageModel(settings: settings)
        self.library = PromptLibrary(settings: settings)
        self.assistant = AssistantStore(settings: settings)
        preciseEdit.adapt(to: settings.imageModel)
        imageParams = ImageParams(model: settings.imageModel)
        imageParams.count = settings.defaultImageCount
        imageParams.safety = SafetyTolerance.clamp(settings.defaultSafety, for: settings.imageModel.endpoint)
        // Al cambiar de modelo se reajustan las opciones de todas las herramientas que lo usan.
        settings.$imageModel
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] model in self?.adaptImageModel(model) }
            .store(in: &cancellables)
    }

    /// Modelo de imagen elegido (FLUX 3 o FLUX 3.1).
    var imageModel: ImageModel { settings.imageModel }

    /// Lleva las opciones de Generar, Editar, Rellenar y Collage a sus equivalentes en el modelo nuevo.
    private func adaptImageModel(_ model: ImageModel) {
        imageParams.adapt(to: model)
        preciseEdit.adapt(to: model)
        fill.adapt(to: model)
        collage.adapt(to: model)
        notice = "Modelo: \(model.displayName). Opciones, mejorador de prompts y asistente ajustados."
    }

    var canGenerate: Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !references.contains(where: \.isProcessing)
    }

    // MARK: - Referencias

    func addReferences(_ urls: [URL]) {
        let images = urls.filter(ReferenceImage.isSupported)
        guard !images.isEmpty else {
            alert = AppAlert(title: "Archivo no compatible", message: "Solo se pueden añadir imágenes (JPEG, PNG, WebP, HEIC…).")
            return
        }
        let free = ImageModel.maxReferenceImages - references.count
        guard free > 0 else {
            alert = AppAlert(title: "Máximo de referencias", message: "\(imageModel.displayName) admite hasta \(ImageModel.maxReferenceImages) imágenes de referencia. Quita alguna para añadir otra.")
            return
        }
        if images.count > free {
            alert = AppAlert(title: "Máximo de referencias", message: "Solo caben \(ImageModel.maxReferenceImages) referencias: se han añadido las \(free) primeras.")
        }
        for url in images.prefix(free) {
            let reference = ReferenceImage(sourceURL: url)
            references.append(reference)
            prepare(reference)
        }
    }

    private func prepare(_ reference: ReferenceImage) {
        let id = reference.id
        let url = reference.sourceURL
        Task { [weak self] in
            async let thumb = ThumbnailLoader.load(url, maxPixelSize: 200)
            let result = await Task.detached(priority: .userInitiated) { () -> Result<ImageEncoder.Encoded, Error> in
                Result { try ImageEncoder.encode(fileURL: url) }
            }.value
            let thumbnail = await thumb
            self?.updateReference(id) {
                $0.thumbnail = thumbnail
                switch result {
                case .success(let encoded): $0.encoded = encoded
                case .failure(let error): $0.error = error.localizedDescription
                }
            }
        }
    }

    func removeReference(_ id: UUID) {
        references.removeAll { $0.id == id }
    }

    func moveReference(_ id: UUID, by offset: Int) {
        guard let i = references.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard references.indices.contains(j) else { return }
        references.swapAt(i, j)
    }

    func clearReferences() {
        references.removeAll()
    }

    private func updateReference(_ id: UUID, _ change: (inout ReferenceImage) -> Void) {
        guard let i = references.firstIndex(where: { $0.id == id }) else { return }
        change(&references[i])
    }

    // MARK: - Generar con FLUX 3 Image

    /// Imagen seleccionada que se podría usar al generar (no un vídeo ni una que ya es referencia).
    private var focusedImageForGenerate: URL? {
        guard let url = focusedURL, !VideoModel.isVideo(url),
              !references.contains(where: { $0.sourceURL == url }) else { return nil }
        return url
    }

    /// Botón de generar: si hay una imagen seleccionada, primero se pregunta qué hacer con ella.
    func requestGenerate() {
        guard canGenerate else { return }
        if focusedImageForGenerate != nil {
            askFocusedUse = true
        } else {
            generateImage(using: .ignore)
        }
    }

    func generateImage(using use: FocusedImageUse) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let failed = references.first(where: { $0.error != nil }) {
            alert = AppAlert(title: "Referencia no válida", message: "«\(failed.sourceURL.lastPathComponent)»: \(failed.error ?? ""). Quítala para continuar.")
            return
        }
        guard !references.contains(where: \.isProcessing) else { return }
        let client: BFLClient
        do {
            client = try settings.makeClient()
        } catch {
            alert = AppAlert(title: "Falta la API key", message: error.localizedDescription, opensSettings: true)
            return
        }

        let focused = use == .ignore ? nil : focusedImageForGenerate
        if use != .ignore, focused != nil,
           references.count >= ImageModel.maxReferenceImages {
            alert = AppAlert(title: "Máximo de referencias", message: "\(imageModel.displayName) admite hasta \(ImageModel.maxReferenceImages) imágenes. Quita una referencia para usar también la imagen seleccionada.")
            return
        }
        let p = imageParams
        let referencesEncoded = references.compactMap(\.encoded)
        prompt = ""

        guard let focused else {
            submitImage(client: client, text: text, params: p, images: referencesEncoded, source: nil)
            return
        }
        // La imagen seleccionada se prepara ahora, al generar (no al seleccionarla).
        Task { [weak self] in
            do {
                let encoded = try await Task.detached(priority: .userInitiated) {
                    try ImageEncoder.encode(fileURL: focused)
                }.value
                let images = use == .edit ? [encoded] + referencesEncoded : referencesEncoded + [encoded]
                self?.submitImage(client: client, text: text, params: p, images: images,
                                  source: use == .edit ? focused : nil)
            } catch {
                self?.prompt = text
                self?.alert = AppAlert(title: "No se puede usar la imagen", message: "«\(focused.lastPathComponent)»: \(error.localizedDescription)")
            }
        }
    }

    private func submitImage(client: BFLClient, text: String, params p: ImageParams,
                             images encoded: [ImageEncoder.Encoded], source: URL?) {
        let model = imageModel
        let body = model.request(prompt: text, images: encoded.map(\.base64),
                                 options: p.options(outputFormat: settings.imageOutputFormat))
        // Con "auto" y referencias, la primera imagen fija la proporción.
        let aspect = AspectRatio.value(of: p.aspectRatio) ?? encoded.first?.aspectRatio ?? 1
        let item = FeedItem(
            prompt: text,
            modelName: model.displayName,
            aspectRatio: aspect,
            slots: (0..<max(1, min(4, p.count))).map { _ in ResultSlot() }
        )
        feed.append(item)

        let parameters = (try? JSONValue(encoding: body))?.strippingLargeStrings() ?? .null
        let referenceCount = encoded.count
        tasks[item.id] = item.slots.enumerated().map { index, slot in
            Task { [weak self] in
                await self?.runSlot(
                    itemID: item.id, slotID: slot.id, index: index, client: client,
                    endpoint: body.endpoint, body: body, prompt: text,
                    parameters: parameters, referenceCount: referenceCount, source: source
                )
            }
        }
    }

    /// Ejecuta una petición del feed y refleja su estado en el hueco correspondiente.
    private func runSlot<Body: Encodable & Sendable>(
        itemID: UUID, slotID: UUID, index: Int, client: BFLClient,
        endpoint: BFLEndpoint, body: Body, prompt: String, parameters: JSONValue, referenceCount: Int,
        source: URL?
    ) async {
        do {
            let output = try await runJob(
                client: client, endpoint: endpoint, body: body, modelName: endpoint.displayName,
                prefix: endpoint.filePrefix, index: index, prompt: prompt, sentPrompt: prompt,
                parameters: parameters, referenceCount: referenceCount, source: source, group: itemID
            ) { [weak self] phase, taskID, cost in
                self?.updateSlot(itemID, slotID) {
                    $0.phase = phase
                    if let taskID { $0.taskID = taskID }
                    if let cost { $0.cost = cost }
                }
            }
            updateSlot(itemID, slotID) {
                $0.fileURL = output.stored.fileURL
                $0.image = NSImage(data: output.data)
                $0.expandedPrompt = output.result.prompt
                $0.phase = .done
            }
        } catch is CancellationError {
            updateSlot(itemID, slotID) { $0.phase = .cancelled }
        } catch let error as URLError where error.code == .cancelled {
            updateSlot(itemID, slotID) { $0.phase = .cancelled }
        } catch {
            updateSlot(itemID, slotID) { $0.phase = .failed(error.localizedDescription) }
            // Sin filas de feed, el error se muestra en un aviso (uno solo si fallan varias a la vez).
            if alert == nil {
                alert = AppAlert(title: "No se ha podido generar", message: error.localizedDescription)
            }
        }
    }

    struct JobOutput {
        let stored: StoredResult
        let data: Data
        let result: PollResult
        let submitted: SubmitResponse
    }

    typealias JobProgress = @MainActor @Sendable (ResultSlot.Phase, _ taskID: String?, _ cost: Double?) -> Void
    /// Cambia la imagen descargada antes de guardarla (datos y tipo MIME nuevos).
    typealias JobTransform = @Sendable (Data) async throws -> (data: Data, mimeType: String)

    /// Mecanismo común: enviar → esperar → descargar → guardar en disco y en el Historial.
    func runJob<Body: Encodable & Sendable>(
        client: BFLClient, endpoint: BFLEndpoint, body: Body, modelName: String, prefix: String,
        index: Int, prompt: String, sentPrompt: String, parameters: JSONValue, referenceCount: Int,
        source: URL? = nil, group: UUID? = nil,
        transform: JobTransform? = nil,
        progress: @escaping JobProgress
    ) async throws -> JobOutput {
        // Imagen en la que estabas al lanzar la petición: el resultado solo se selecciona si sigues en ella.
        let origin = focusedURL
        let job = ActiveJob(label: modelName, status: "Enviando")
        activeJobs.insert(job, at: 0)
        defer { activeJobs.removeAll { $0.id == job.id } }
        let jobID = job.id

        let (submitted, final) = try await client.run(
            endpoint,
            body: body,
            onSubmitted: { [weak self] sub in
                await self?.addCredits(sub.cost)
                await self?.setJobStatus(jobID, .running(.pending))
                await progress(.running(.pending), sub.id, sub.cost)
            },
            onUpdate: { [weak self] poll in
                await self?.setJobStatus(jobID, .running(poll.status))
                await progress(.running(poll.status), nil, nil)
            }
        )
        // Coste definitivo (si BFL lo devuelve al terminar): corrige el estimado del envío.
        let cost = final.cost ?? submitted.cost
        if let settled = final.cost, settled != (submitted.cost ?? 0) {
            addCredits(settled - (submitted.cost ?? 0))
        }
        guard let result = final.result, let url = result.sampleURLs.first else { throw BFLError.noResult }
        setJobStatus(jobID, .downloading)
        progress(.downloading, nil, final.cost)
        var download = try await client.download(url)
        if let transform {
            // P. ej. «Pintar y rellenar»: se pega el resultado sobre la foto original antes de guardarlo.
            let (data, mimeType) = try await transform(download.data)
            download.data = data
            download.mimeType = mimeType
        }
        var record = GenerationRecord(
            taskID: submitted.id,
            endpoint: endpoint.path,
            model: modelName,
            prompt: prompt,
            sentPrompt: sentPrompt,
            expandedPrompt: result.prompt,
            parameters: parameters,
            cost: cost,
            inputMP: submitted.inputMP,
            outputMP: submitted.outputMP,
            region: settings.region.rawValue,
            referenceCount: referenceCount,
            draftCaches: result.draftCaches.isEmpty ? nil : result.draftCaches
        )
        record.sourceFile = source?.path
        let stored = try ResultStore.save(
            data: download.data, mimeType: download.mimeType, sourceURL: url,
            base: settings.outputFolder, prefix: prefix, index: index, record: record
        )
        history.add(stored)
        if let source { parents[stored.fileURL] = source }
        if let group { resultGroups[stored.fileURL] = group }
        reveal(stored.fileURL, label: modelName, origin: origin, group: group)
        return JobOutput(stored: stored, data: download.data, result: result, submitted: submitted)
    }

    /// Selección estable: el resultado pasa a la pantalla solo si sigues en la imagen de la que sale
    /// (o en Generar sin imagen). Si no, se marca «Nuevo» en la tira y aparece un aviso discreto.
    private func reveal(_ url: URL, label: String, origin: URL?, group: UUID?) {
        if focusedURL == origin {
            focusedURL = url
            return
        }
        unseenResults.insert(url)
        // Las demás variantes de la petición que ya estás viendo no necesitan aviso.
        let sameRequest = group != nil && focusedURL.flatMap { resultGroups[$0] } == group
        if !sameRequest {
            readyNotice = ReadyNotice(url: url, label: label)
        }
    }

    func isUnseen(_ url: URL) -> Bool {
        unseenResults.contains(url)
    }

    private func setJobStatus(_ id: UUID, _ phase: ResultSlot.Phase) {
        guard let i = activeJobs.firstIndex(where: { $0.id == id }) else { return }
        activeJobs[i].status = PreciseEditModel.describe(phase)
    }

    private func addCredits(_ cost: Double?) {
        sessionCredits += cost ?? 0
    }

    func cancel(itemID: UUID) {
        tasks[itemID]?.forEach { $0.cancel() }
        tasks[itemID] = nil
    }

    // MARK: - Recortar

    /// Guarda un recorte de `source` como resultado nuevo (en la tira y el Historial, con
    /// «Antes / Después» respecto a la imagen recortada) y lo selecciona.
    /// `image` permite recortar algo que no está en disco tal cual (p. ej. el collage aplanado).
    @discardableResult
    func saveCrop(of source: URL, image: CGImage? = nil, rect: CGRect, label: String = "Recorte") -> URL? {
        do {
            guard let full = image ?? ImageCropper.loadOriented(fileURL: source) else {
                throw ImageCropper.CropError.unreadable
            }
            let cropped = try ImageCropper.crop(full, normalized: rect)
            let encoded = try ImageCropper.encode(cropped, likeFile: image == nil ? source : nil)
            let sourceRecord = history.items.first { $0.fileURL == source }?.record
            var record = GenerationRecord(
                taskID: UUID().uuidString.lowercased(),
                endpoint: "local/crop",
                model: label,
                prompt: sourceRecord?.prompt ?? "\(label) de \(source.lastPathComponent)",
                sentPrompt: "",
                parameters: .object([
                    "x": .number(Double(rect.minX)), "y": .number(Double(rect.minY)),
                    "width": .number(Double(rect.width)), "height": .number(Double(rect.height)),
                    "pixel_width": .number(Double(cropped.width)), "pixel_height": .number(Double(cropped.height)),
                ]),
                region: settings.region.rawValue
            )
            record.sourceFile = source.path
            let stored = try ResultStore.save(
                data: encoded.data, mimeType: encoded.mimeType, sourceURL: nil,
                base: settings.outputFolder, prefix: "recorte", index: 0, record: record
            )
            history.add(stored)
            parents[stored.fileURL] = source
            focusedURL = stored.fileURL
            notice = "Recorte guardado (\(cropped.width)×\(cropped.height))"
            return stored.fileURL
        } catch {
            alert = AppAlert(title: "No se ha podido recortar", message: error.localizedDescription)
            return nil
        }
    }

    // MARK: - Reutilizar y enviar a otras herramientas

    /// Recupera prompt y parámetros de un resultado guardado.
    func reuse(_ record: GenerationRecord) {
        prompt = record.prompt
        if let model = ImageModel(endpointPath: record.endpoint) {
            // «Reutilizar» recupera también el modelo con el que se hizo.
            if settings.imageModel != model { settings.imageModel = model }
            let s = Flux3ImageSettings(parameters: record.parameters, model: model)
            imageParams.aspectRatio = model.convertAspectRatio(s.aspectRatio)
            imageParams.resolution = model.convertResolution(s.resolution)
            imageParams.safety = s.safetyTolerance
            if model.supportsGrounding { imageParams.grounding = s.groundingMode }
            imageParams.quality = s.quality
            if model.supportsSeed {
                // Con la misma semilla, Klein repite el resultado.
                imageParams.seed = s.seed
                imageParams.steps = s.steps ?? Flux3KleinImageRequest.defaultSteps
            }
        }
        tool = .generate
        mode = .generate
        if (record.referenceCount ?? 0) > 0 {
            alert = AppAlert(
                title: "Parámetros recuperados",
                message: "Esta imagen usó \(record.referenceCount ?? 0) referencia(s). Las referencias no se guardan: vuelve a añadirlas si las necesitas."
            )
        }
    }

    func useAsReference(_ url: URL) {
        addReferences([url])
        selectTool(.generate)
    }

    /// Cambia de herramienta conservando lo escrito. En Vídeo se elige el modo que encaja
    /// con lo seleccionado (imagen → Imagen a vídeo; vídeo → Continuar).
    func selectTool(_ newTool: WorkspaceTool) {
        guard !(newTool.needsImage && VideoModel.isVideo(focusedURL)) else { return }
        if newTool == .video, let url = focusedURL {
            if VideoModel.isVideo(url) {
                if ![VideoModel.Mode.v2v, .edit, .upscale].contains(video.mode) { video.mode = .v2v }
            } else {
                video.mode = .i2v
                if video.keyframes.isEmpty { video.addKeyframes([url]) }
            }
        }
        // El collage empieza con la imagen seleccionada como base.
        if newTool == .collage, collage.base == nil, let url = focusedURL, !VideoModel.isVideo(url) {
            collage.setBase(url)
        }
        tool = newTool
        mode = .generate
    }

    /// «Añadir al collage»: base si aún no hay, o una capa más.
    func addToCollage(_ url: URL) {
        if collage.base == nil { collage.setBase(url) } else { collage.add([url]) }
        tool = .collage
        mode = .generate
    }

    /// «Nuevo» (⌘N): pide confirmación si se perdería algo escrito.
    func requestNew() {
        let hasWork = !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !references.isEmpty
        if hasWork {
            confirmNew = true
        } else {
            startFresh()
        }
    }

    /// Empezar de cero (sin imagen, prompt ni referencias, con los parámetros por defecto).
    /// La tira, el Historial y lo que esté en marcha no se tocan.
    func startFresh() {
        focusedURL = nil
        prompt = ""
        references.removeAll()
        imageParams = ImageParams(model: imageModel)
        imageParams.count = settings.defaultImageCount
        imageParams.safety = SafetyTolerance.clamp(settings.defaultSafety, for: imageModel.endpoint)
        tool = .generate
        mode = .generate
    }

    /// Selecciona una imagen en el Estudio (y opcionalmente una herramienta).
    func focus(_ url: URL, tool: WorkspaceTool? = nil) {
        history.includeInSession(url)
        focusedURL = url
        if let tool { selectTool(tool) } else { mode = .generate }
    }

    func send(_ url: URL, to target: AppMode) {
        let tool: WorkspaceTool
        switch target {
        case .preciseEdit: tool = .edit
        case .outpaint: tool = .outpaint
        case .erase: tool = .erase
        case .fill: tool = .fill
        case .deblur: tool = .deblur
        case .tryOn: tool = .tryOn
        case .video: tool = .video
        default: tool = .generate
        }
        focus(url, tool: tool)
    }

    /// Imagen de la que sale un resultado: de esta sesión o, si no, la guardada en su .json.
    func parent(of url: URL?) -> URL? {
        guard let url else { return nil }
        if let parent = parents[url] { return parent }
        guard let path = history.items.first(where: { $0.fileURL == url })?.record.sourceFile else { return nil }
        let parent = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: parent.path) ? parent : nil
    }

    /// La imagen original de una cadena de ediciones (la primera, antes de editar nada).
    func original(of url: URL?) -> URL? {
        guard var current = url else { return nil }
        var seen: Set<URL> = [current]
        var root: URL?
        while let parent = parent(of: current), !seen.contains(parent) {
            seen.insert(parent)
            root = parent
            current = parent
        }
        return root
    }

    /// Compara una imagen con la seleccionada en grande (si no hay ninguna, la selecciona).
    func compare(with url: URL) {
        guard !VideoModel.isVideo(url) else { return }
        mode = .generate
        guard let focused = focusedURL, focused != url, !VideoModel.isVideo(focused) else {
            focus(url)
            return
        }
        compareURL = url
    }

    func swapCompare() {
        guard let other = compareURL, let focused = focusedURL else { return }
        compareURL = nil
        focusedURL = other
        compareURL = focused
    }

    /// «Volver al original»: abre la imagen original en la misma herramienta.
    func goToOriginal() {
        guard let original = original(of: focusedURL) else { return }
        focus(original, tool: tool)
    }

    var isGenerating: Bool {
        feed.contains { $0.isRunning }
    }

    func cancelAllGenerations() {
        for item in feed where item.isRunning { cancel(itemID: item.id) }
    }

    private func updateSlot(_ itemID: UUID, _ slotID: UUID, _ change: (inout ResultSlot) -> Void) {
        guard let i = feed.firstIndex(where: { $0.id == itemID }),
              let j = feed[i].slots.firstIndex(where: { $0.id == slotID }) else { return }
        change(&feed[i].slots[j])
    }
}

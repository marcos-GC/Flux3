import AppKit
import Combine
import FluxCore
import SwiftUI

/// Aviso no modal (arriba a la derecha): errores y avisos que antes bloqueaban la ventana.
struct AppAlert: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
    var opensSettings = false
    /// Trabajo fallido que se puede reintentar desde el aviso.
    var retryJob: UUID?
    /// Se cierra solo a los pocos segundos (los errores normales esperan a que los cierres).
    var transient = false

    static func == (a: AppAlert, b: AppAlert) -> Bool { a.id == b.id }
}

/// Herramientas del Estudio: todas trabajan sobre la imagen seleccionada.
enum WorkspaceTool: String, CaseIterable, Identifiable {
    // El orden es el de los atajos ⌘1…⌘8: primero las de la barra lateral, en su orden,
    // y después los modos de Editar.
    case generate, edit, collage, video, erase, outpaint, deblur, tryOn

    var id: String { rawValue }

    /// Grupos del menú Herramientas (todas, con su atajo ⌘1…⌘8).
    static let groups: [ToolGroup] = [
        ToolGroup(title: "Herramientas", tools: sidebarTools),
        ToolGroup(title: "Modos de Editar", tools: [.erase, .outpaint, .deblur, .tryOn]),
    ]

    /// Barra lateral, de arriba abajo (tras «Nuevo»). Borrar, Ampliar, Enfocar y Probador viven
    /// dentro de Editar.
    static let sidebarTools: [WorkspaceTool] = [.generate, .edit, .collage, .video]

    /// Modos de Editar, en la barra estrecha de encima de la caja. Cada uno usa su propia API
    /// de BFL (Borrar, Ampliar y Enfocar son más baratas que editar con el modelo de imagen).
    static let editModes: [WorkspaceTool] = [.edit, .erase, .outpaint, .deblur, .tryOn]

    /// Herramienta que se marca en la barra lateral (los modos de Editar marcan «Editar»).
    var sidebarTool: WorkspaceTool { Self.editModes.contains(self) ? .edit : self }

    /// Ayuda de cada modo de Editar.
    var editModeHelp: String {
        switch self {
        case .edit: return "Editar: describe un cambio, marca regiones con cajas o pinta la zona que debe cambiar"
        case .erase: return "Borrar: pinta encima de un objeto para quitarlo (API de borrado, más barata que editar)"
        case .outpaint: return "Ampliar: extender la imagen más allá de sus bordes o cambiar su proporción"
        case .deblur: return "Enfocar: quitar el desenfoque de la imagen (de un clic, sin prompt)"
        case .tryOn: return "Probador: vestir a la persona de la imagen con una prenda"
        default: return help
        }
    }

    /// Número del atajo ⌘1…⌘9.
    var shortcutNumber: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

    var title: String {
        switch self {
        case .generate: return "Generar"
        case .edit: return "Editar"
        case .collage: return "Collage"
        case .erase: return "Borrar"
        case .outpaint: return "Ampliar"
        case .deblur: return "Enfocar"
        case .tryOn: return "Probador"
        case .video: return "Vídeo"
        }
    }

    var icon: String {
        switch self {
        case .generate: return "sparkles"
        case .edit: return "pencil.and.outline"
        case .collage: return "square.3.layers.3d"
        case .erase: return "eraser"
        case .outpaint: return "arrow.up.left.and.arrow.down.right"
        case .deblur: return "camera.viewfinder"
        case .tryOn: return "tshirt"
        case .video: return "film"
        }
    }

    var help: String {
        switch self {
        case .generate: return "Generar imágenes nuevas con FLUX 3 Image"
        case .edit: return "Editar: describe un cambio, marca regiones con cajas o pinta la zona que debe cambiar"
        case .collage: return "Collage: coloca objetos sobre una foto y conviértelo en una foto realista"
        case .erase: return "Borrar objetos pintando encima"
        case .outpaint: return "Ampliar: extender la imagen más allá de sus bordes"
        case .deblur: return "Enfocar: quitar el desenfoque de la imagen"
        case .tryOn: return "Probador: vestir a la persona con una prenda"
        case .video: return "Crear un vídeo a partir de la imagen"
        }
    }

    /// Texto de ayuda con el modelo de imagen elegido.
    func help(for model: ImageModel) -> String {
        self == .generate ? "Generar imágenes nuevas con \(model.displayName)" : help
    }

    /// Generar, Editar y Collage usan el modelo de imagen elegido; el resto son herramientas propias de FLUX.
    var worksWithNanoBanana: Bool { self == .generate || self == .edit || self == .collage }

    /// Las herramientas de edición necesitan una imagen seleccionada (no un vídeo).
    var needsImage: Bool { self != .generate && self != .video && self != .collage }
}

struct ToolGroup: Identifiable {
    let title: String
    let tools: [WorkspaceTool]
    var id: String { title }
}

/// Aviso discreto de un resultado que ha llegado mientras trabajabas en otra imagen.
struct ReadyNotice: Equatable {
    let id = UUID()
    let url: URL
    let label: String
}

/// Texto que se está escribiendo en la caja del prompt de Generar.
@MainActor
final class PromptDraft: ObservableObject {
    @Published var text = ""
}

/// Estado principal de la app: herramienta activa, imagen seleccionada y trabajos en curso.
@MainActor
final class AppState: ObservableObject {
    @Published var mode: AppMode = .generate
    /// El texto del prompt vive aparte: al teclear solo se redibuja la caja del prompt,
    /// no todas las vistas que observan el estado de la app.
    let draft = PromptDraft()
    var prompt: String {
        get { draft.text }
        set { draft.text = newValue }
    }
    @Published var imageParams = ImageParams()
    @Published var references: [ReferenceImage] = []
    @Published var sessionCredits: Double = 0
    /// Buscar e instalar versiones nuevas de la app.
    let updates = UpdateModel()
    /// Gasto aproximado en fal.ai en esta sesión, en dólares (fal no devuelve el coste real).
    @Published private(set) var sessionFalDollars: Double = 0
    /// Gasto en Google (Nano Banana 3) en esta sesión, en dólares, calculado con el consumo que devuelve la API.
    @Published private(set) var sessionGoogleDollars: Double = 0
    /// Lo que BFL ha dicho que cobra por cada trabajo en curso (para avisar si se cancela después).
    private var chargedJobs: [UUID: Double] = [:]
    /// Avisos visibles (no modales). `alert = …` añade uno.
    @Published var banners: [AppAlert] = []
    var alert: AppAlert? {
        get { banners.last }
        set {
            guard let newValue else { return }
            // El mismo aviso repetido (p. ej. varias variantes que fallan igual) se muestra una vez.
            banners.removeAll { $0.title == newValue.title && $0.message == newValue.message }
            banners.append(newValue)
            if banners.count > 3 { banners.removeFirst(banners.count - 3) }
        }
    }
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
    /// Aviso breve con «Deshacer» (p. ej. al sustituir el prompt con «Reutilizar»).
    @Published var undoNotice: UndoNotice?
    /// Qué muestra la tira de la derecha.
    @Published var stripFilter: StripFilter = .all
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
    let deblur: DeblurModel
    let tryOn: TryOnModel
    let video: VideoModel
    let collage: CollageModel
    let library: PromptLibrary
    /// Asistente de prompts (chat con Claude en el panel lateral).
    let assistant: AssistantStore
    /// Peticiones de Generar en marcha (para «Cancelar» en su caja).
    private var generateTasks: [UUID: Task<Void, Never>] = [:]
    @Published private(set) var generatingCount = 0
    /// Tarea de cada trabajo en curso (para cancelarlo desde su hueco de la tira).
    private var jobTasks: [UUID: Task<JobOutput, Error>] = [:]
    /// Cómo repetir cada trabajo fallido.
    private var jobRetries: [UUID: () -> Void] = [:]
    private var cancellables: Set<AnyCancellable> = []
    /// Petición a la que pertenece cada resultado (las variantes de una misma petición).
    private var resultGroups: [URL: UUID] = [:]

    init(settings: SettingsStore) {
        self.settings = settings
        self.history = HistoryStore(settings: settings)
        self.preciseEdit = PreciseEditModel()
        self.outpaint = OutpaintModel(settings: settings)
        self.erase = EraseModel(settings: settings)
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

    /// Lleva las opciones de Generar, Editar y Collage a sus equivalentes en el modelo nuevo.
    private func adaptImageModel(_ model: ImageModel) {
        imageParams.adapt(to: model)
        preciseEdit.adapt(to: model)
        collage.adapt(to: model)
        // Con Nano Banana no existen Vídeo, Borrar, Ampliar, Enfocar ni Probador: desde un modo de
        // edición se pasa a Editar (misma imagen) y desde Vídeo, a Generar (salvo que haya un vídeo
        // abierto, que solo se puede ver en Vídeo).
        if model.isGoogle, !tool.worksWithNanoBanana, !VideoModel.isVideo(focusedURL) {
            tool = WorkspaceTool.editModes.contains(tool) ? .edit : .generate
        }
        if model.isGoogle, !settings.hasGoogleKey {
            alert = AppAlert(title: "Falta la API key de Google",
                             message: "Nano Banana 3 usa la API de Gemini, con su propia clave. Créala en Google AI Studio (aistudio.google.com/apikey) y pégala en Ajustes.",
                             opensSettings: true)
        } else {
            notice = "Modelo: \(model.displayName). Opciones, mejorador de prompts y asistente ajustados."
        }
    }

    /// Botones de motor de la barra lateral: FLUX o Nano Banana.
    func selectProvider(_ provider: ImageModel.Provider) {
        settings.provider = provider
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
        let free = imageModel.maxReferences - references.count
        guard free > 0 else {
            alert = AppAlert(title: "Máximo de referencias", message: "\(imageModel.displayName) admite hasta \(imageModel.maxReferences) imágenes de referencia. Quita alguna para añadir otra.")
            return
        }
        if images.count > free {
            alert = AppAlert(title: "Máximo de referencias", message: "Solo caben \(imageModel.maxReferences) referencias: se han añadido las \(free) primeras.")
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
    var focusedImageForGenerate: URL? {
        guard let url = focusedURL, !VideoModel.isVideo(url),
              !references.contains(where: { $0.sourceURL == url }) else { return nil }
        return url
    }

    /// Botón de generar: siempre una imagen nueva. La imagen seleccionada no se envía; para
    /// cambiarla está «Editar» y para usarla de guía, el botón «Referencia».
    func requestGenerate() {
        guard canGenerate else { return }
        generateImage(using: .ignore)
    }

    func generateImage(using use: FocusedImageUse) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let failed = references.first(where: { $0.error != nil }) {
            alert = AppAlert(title: "Referencia no válida", message: "«\(failed.sourceURL.lastPathComponent)»: \(failed.error ?? ""). Quítala para continuar.")
            return
        }
        guard !references.contains(where: \.isProcessing) else { return }
        // La clave se lee del Llavero fuera del hilo principal (la primera vez macOS pregunta).
        let account = settings.keyAccount(for: imageModel.endpoint)
        guard settings.keyLoaded(account) else {
            settings.loadKey(account) { [weak self] in self?.generateImage(using: use) }
            return
        }
        let client: SettingsStore.JobClient
        do {
            client = try settings.makeJobClient(for: imageModel.endpoint)
        } catch {
            alert = AppAlert(title: "Falta la API key", message: error.localizedDescription, opensSettings: true)
            return
        }

        let focused = use == .ignore ? nil : focusedImageForGenerate
        if use != .ignore, focused != nil,
           references.count >= imageModel.maxReferences {
            alert = AppAlert(title: "Máximo de referencias", message: "\(imageModel.displayName) admite hasta \(imageModel.maxReferences) imágenes. Quita una referencia para usar también la imagen seleccionada.")
            return
        }
        let p = imageParams
        let referencesEncoded = references.compactMap(\.encoded)
        // El prompt se conserva para iterar: queda seleccionado, así que escribir lo sustituye.
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectAll(nil)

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
                self?.alert = AppAlert(title: "No se puede usar la imagen", message: "«\(focused.lastPathComponent)»: \(error.localizedDescription)")
            }
        }
    }

    private func submitImage(client: SettingsStore.JobClient, text: String, params p: ImageParams,
                             images encoded: [ImageEncoder.Encoded], source: URL?) {
        let model = imageModel
        let body = model.request(prompt: text, images: encoded.map(\.base64),
                                 options: p.options(outputFormat: settings.imageOutputFormat))
        let parameters = (try? JSONValue(encoding: body))?.strippingLargeStrings() ?? .null
        let referenceCount = encoded.count
        let group = UUID()
        for index in 0..<max(1, min(4, p.count)) {
            let taskID = UUID()
            generatingCount += 1
            generateTasks[taskID] = Task { [weak self] in
                // Los fallos ya quedan en la tira (hueco de error con «Reintentar») y en un aviso.
                _ = try? await self?.runJob(
                    client: client, endpoint: body.endpoint, body: body,
                    modelName: model.displayName, prefix: body.endpoint.filePrefix,
                    index: index, prompt: text, sentPrompt: text, parameters: parameters,
                    referenceCount: referenceCount, source: source, group: group
                ) { _, _, _ in }
                self?.generateTasks[taskID] = nil
                self?.generatingCount = max(0, (self?.generatingCount ?? 1) - 1)
            }
        }
    }

    struct JobOutput: @unchecked Sendable {
        let stored: StoredResult
        let data: Data
    }

    typealias JobProgress = @MainActor @Sendable (ResultSlot.Phase, _ taskID: String?, _ cost: Double?) -> Void
    /// Cambia la imagen descargada antes de guardarla (datos y tipo MIME nuevos).
    typealias JobTransform = @Sendable (Data) async throws -> (data: Data, mimeType: String)

    /// Mecanismo común: enviar → esperar → descargar → guardar en disco y en el Historial.
    /// Cada trabajo tiene su hueco en la tira: se puede cancelar ahí y, si falla, el hueco se
    /// queda como error con «Reintentar» (y se lanza `ReportedJobError`, ya avisado).
    func runJob<Body: Encodable & Sendable>(
        client: SettingsStore.JobClient, endpoint: BFLEndpoint, body: Body, modelName: String, prefix: String,
        index: Int, prompt: String, sentPrompt: String, parameters: JSONValue, referenceCount: Int,
        source: URL? = nil, group: UUID? = nil,
        transform: JobTransform? = nil,
        progress: @escaping JobProgress
    ) async throws -> JobOutput {
        // Imagen en la que estabas al lanzar la petición: el resultado solo se selecciona si sigues en ella.
        let origin = focusedURL
        let job = ActiveJob(id: UUID(), label: modelName, status: "Enviando")
        activeJobs.insert(job, at: 0)
        let jobID = job.id
        let started = Date()

        let work = Task { [weak self] () throws -> JobOutput in
            guard let self else { throw CancellationError() }
            return try await self.performJob(
                jobID: jobID, origin: origin, client: client, endpoint: endpoint, body: body,
                modelName: modelName, prefix: prefix, index: index, prompt: prompt, sentPrompt: sentPrompt,
                parameters: parameters, referenceCount: referenceCount, source: source, group: group,
                transform: transform, progress: progress
            )
        }
        jobTasks[jobID] = work
        defer {
            jobTasks[jobID] = nil
            chargedJobs[jobID] = nil
        }
        do {
            let output = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            activeJobs.removeAll { $0.id == jobID }
            JobNotifier.finished(label: ToolNames.display(modelName), seconds: Date().timeIntervalSince(started))
            return output
        } catch {
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            if cancelled {
                activeJobs.removeAll { $0.id == jobID }
                // Cancelar aquí no anula la petición en BFL: si ya la había aceptado, la cobra.
                if endpoint.isGoogle {
                    notice = "\(ToolNames.display(modelName)) cancelado. Si Google ya había empezado a generar, puede cobrarlo."
                } else if let cost = chargedJobs[jobID], cost > 0 {
                    notice = "\(ToolNames.display(modelName)) cancelado. BFL ya había aceptado la petición: se han cobrado \(formatDollars(cost / 100))."
                } else {
                    notice = "\(ToolNames.display(modelName)) cancelado antes de enviarse: no se ha cobrado."
                }
                throw CancellationError()
            }
            let message = error.localizedDescription
            if let i = activeJobs.firstIndex(where: { $0.id == jobID }) {
                activeJobs[i].error = message
                activeJobs[i].status = "Error"
            }
            jobRetries[jobID] = { [weak self] in
                Task {
                    // Con la clave y la región de ahora: puede que el fallo fuera la clave y ya esté cambiada.
                    let client = (try? self?.settings.makeJobClient(for: endpoint)) ?? client
                    _ = try? await self?.runJob(
                        client: client, endpoint: endpoint, body: body, modelName: modelName, prefix: prefix,
                        index: index, prompt: prompt, sentPrompt: sentPrompt, parameters: parameters,
                        referenceCount: referenceCount, source: source, group: group,
                        transform: transform, progress: progress
                    )
                }
            }
            alert = AppAlert(title: "No se ha podido completar: \(ToolNames.display(modelName))", message: message,
                             opensSettings: Self.needsSettings(error), retryJob: jobID, transient: true)
            throw ReportedJobError(message: message)
        }
    }

    /// Errores que se arreglan en Ajustes (falta la clave o BFL la rechaza).
    private static func needsSettings(_ error: Error) -> Bool {
        if let error = error as? GoogleError {
            switch error {
            case .missingAPIKey: return true
            case .http(let status, _): return status == 401 || status == 403
            default: return false
            }
        }
        guard let error = error as? BFLError else { return false }
        switch error {
        case .missingAPIKey: return true
        case .http(let status, _, _): return status == 401 || status == 403
        default: return false
        }
    }

    private func performJob<Body: Encodable & Sendable>(
        jobID: UUID, origin: URL?,
        client jobClient: SettingsStore.JobClient, endpoint: BFLEndpoint, body: Body, modelName: String, prefix: String,
        index: Int, prompt: String, sentPrompt: String, parameters: JSONValue, referenceCount: Int,
        source: URL?, group: UUID?, transform: JobTransform?, progress: @escaping JobProgress
    ) async throws -> JobOutput {
        let client: BFLClient
        switch jobClient {
        case .bfl(let bfl):
            client = bfl
        case .google(let google):
            return try await performGoogleJob(
                jobID: jobID, origin: origin, client: google, endpoint: endpoint, body: body,
                modelName: modelName, prefix: prefix, index: index, prompt: prompt, sentPrompt: sentPrompt,
                parameters: parameters, referenceCount: referenceCount, source: source, group: group,
                transform: transform, progress: progress
            )
        }
        let (submitted, final) = try await client.run(
            endpoint,
            body: body,
            onSubmitted: { [weak self] sub in
                await self?.addCredits(sub.cost)
                await self?.noteCharged(jobID, sub.cost)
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
            // P. ej. la zona pintada de Editar con FLUX 3: se pega el resultado sobre la foto original antes de guardarlo.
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
        // Escribir en disco (un vídeo pesa decenas de MB) fuera del hilo principal.
        let base = settings.outputFolder
        let payloadData = download.data, payloadType = download.mimeType, finalRecord = record
        let stored = try await Task.detached(priority: .userInitiated) {
            try ResultStore.save(
                data: payloadData, mimeType: payloadType, sourceURL: url,
                base: base, prefix: prefix, index: index, record: finalRecord
            )
        }.value
        history.add(stored)
        if let source { parents[stored.fileURL] = source }
        if let group { resultGroups[stored.fileURL] = group }
        reveal(stored.fileURL, label: modelName, origin: origin, group: group)
        return JobOutput(stored: stored, data: download.data)
    }

    /// Lo mismo con Nano Banana 3: una sola llamada que devuelve la imagen dentro de la respuesta.
    /// El coste se calcula con el consumo de tokens que devuelve Google y se guarda en créditos
    /// equivalentes (1 crédito = 0,01 $) para que el Historial lo muestre igual que los de BFL.
    private func performGoogleJob<Body: Encodable & Sendable>(
        jobID: UUID, origin: URL?,
        client: GoogleClient, endpoint: BFLEndpoint, body: Body, modelName: String, prefix: String,
        index: Int, prompt: String, sentPrompt: String, parameters: JSONValue, referenceCount: Int,
        source: URL?, group: UUID?, transform: JobTransform?, progress: @escaping JobProgress
    ) async throws -> JobOutput {
        setJobStatus(jobID, .running(.generating))
        progress(.running(.generating), nil, nil)
        let response = try await client.generate(encoding: body)
        let dollars = response.usage.dollars
        addGoogleSpend(dollars)
        guard let image = response.images.first, var data = image.data else { throw GoogleError.noResult(detail: nil) }
        var mimeType = image.mimeType
        setJobStatus(jobID, .downloading)
        progress(.downloading, response.id, dollars * 100)
        if let transform {
            (data, mimeType) = try await transform(data)
        }
        var record = GenerationRecord(
            taskID: Self.shortID(response.id),
            endpoint: endpoint.path,
            model: modelName,
            prompt: prompt,
            sentPrompt: sentPrompt,
            parameters: parameters,
            cost: dollars * 100,
            region: "google",
            referenceCount: referenceCount
        )
        record.sourceFile = source?.path
        let base = settings.outputFolder
        let payloadData = data, payloadType = mimeType, finalRecord = record
        let stored = try await Task.detached(priority: .userInitiated) {
            try ResultStore.save(
                data: payloadData, mimeType: payloadType, sourceURL: nil,
                base: base, prefix: prefix, index: index, record: finalRecord
            )
        }.value
        history.add(stored)
        if let source { parents[stored.fileURL] = source }
        if let group { resultGroups[stored.fileURL] = group }
        reveal(stored.fileURL, label: modelName, origin: origin, group: group)
        return JobOutput(stored: stored, data: data)
    }

    /// Identificador corto y válido como nombre de archivo a partir del de Google (largo, en base64).
    private static func shortID(_ id: String) -> String {
        let clean = id.filter { $0.isLetter || $0.isNumber }
        return clean.isEmpty ? UUID().uuidString : String(clean.suffix(12))
    }

    // MARK: - Trabajos de la tira

    /// Trabajos que siguen en marcha (sin los fallidos).
    var runningJobCount: Int { activeJobs.filter { !$0.isFailed }.count }

    /// ✕ del hueco de la tira: cancela el trabajo si está en marcha o lo descarta si había fallado.
    func cancelJob(_ id: UUID) {
        if let task = jobTasks[id] {
            task.cancel()
        } else {
            dismissJob(id)
        }
    }

    func dismissJob(_ id: UUID) {
        activeJobs.removeAll { $0.id == id }
        jobRetries[id] = nil
        banners.removeAll { $0.retryJob == id }
    }

    func canRetryJob(_ id: UUID) -> Bool { jobRetries[id] != nil }

    /// Repite un trabajo fallido con los mismos datos.
    func retryJob(_ id: UUID) {
        guard let retry = jobRetries[id] else { return }
        dismissJob(id)
        retry()
    }

    func dismissBanner(_ id: UUID) {
        banners.removeAll { $0.id == id }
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

    private func noteCharged(_ jobID: UUID, _ cost: Double?) {
        chargedJobs[jobID] = cost ?? 0
    }

    /// Suma al gasto de la sesión una petición a Google (importe en dólares, según el consumo devuelto).
    func addGoogleSpend(_ dollars: Double) {
        sessionGoogleDollars += max(0, dollars)
    }

    /// Todo lo gastado en la sesión, en dólares: BFL (1 crédito = 0,01 $), Google y fal.ai.
    var sessionSpentDollars: Double { sessionCredits / 100 + sessionGoogleDollars + sessionFalDollars }

    /// «0,42 $», o «≈ 0,42 $» si incluye lo de fal.ai, que es estimado.
    var sessionSpentText: String {
        (sessionFalDollars > 0 ? "≈ " : "") + formatDollars(sessionSpentDollars)
    }

    /// Desglose por proveedor del gasto de la sesión, para la ayuda y Ajustes.
    var sessionSpentBreakdown: String {
        var parts: [String] = []
        if sessionCredits > 0 {
            parts.append("BFL: \(formatDollars(sessionCredits / 100)) (\(formatCredits(sessionCredits)) créditos)")
        }
        if sessionGoogleDollars > 0 { parts.append("Google: \(formatDollars(sessionGoogleDollars))") }
        if sessionFalDollars > 0 { parts.append("fal.ai: ≈ \(formatDollars(sessionFalDollars))") }
        guard !parts.isEmpty else { return "Todavía no se ha gastado nada en esta sesión." }
        return "Gastado en esta sesión. " + parts.joined(separator: " · ") + "."
    }

    /// Suma al gasto de la sesión una petición a fal.ai (importe aproximado, en dólares).
    func addFalSpend(_ dollars: Double) {
        sessionFalDollars += max(0, dollars)
    }

    // MARK: - Recortar

    /// Guarda un recorte de `source` como resultado nuevo (en la tira y el Historial, con
    /// «Antes / Después» respecto a la imagen recortada) y lo selecciona.
    /// `image` permite recortar algo que no está en disco tal cual (p. ej. el collage aplanado).
    /// Decodificar, recortar y guardar se hace fuera del hilo principal; `onSaved` avisa al terminar.
    func saveCrop(of source: URL, image: CGImage? = nil, rect: CGRect, label: String = "Recorte",
                  select: Bool = true, onSaved: (@MainActor (URL) -> Void)? = nil) {
        let sourceRecord = history.record(for: source)
        let base = settings.outputFolder
        let region = settings.region.rawValue
        let origin = focusedURL
        Task { [weak self] in
            do {
                let (stored, width, height) = try await Task.detached(priority: .userInitiated) { () throws -> (StoredResult, Int, Int) in
                    guard let full = image ?? ImageCropper.loadOriented(fileURL: source) else {
                        throw ImageCropper.CropError.unreadable
                    }
                    let cropped = try ImageCropper.crop(full, normalized: rect)
                    let encoded = try ImageCropper.encode(cropped, likeFile: image == nil ? source : nil)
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
                        region: region
                    )
                    record.sourceFile = source.path
                    let stored = try ResultStore.save(
                        data: encoded.data, mimeType: encoded.mimeType, sourceURL: nil,
                        base: base, prefix: "recorte", index: 0, record: record
                    )
                    return (stored, cropped.width, cropped.height)
                }.value
                guard let self else { return }
                self.history.add(stored)
                self.parents[stored.fileURL] = source
                // Solo se selecciona si sigues en la imagen que estabas recortando.
                if select && self.focusedURL == origin { self.focusedURL = stored.fileURL }
                self.notice = "Recorte guardado (\(width)×\(height))"
                onSaved?(stored.fileURL)
            } catch {
                self?.alert = AppAlert(title: "No se ha podido recortar", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Reutilizar y enviar a otras herramientas

    /// Recupera prompt y parámetros de un resultado guardado. Si había algo escrito,
    /// se puede volver a ello con «Deshacer».
    func reuse(_ record: GenerationRecord) {
        let previousPrompt = prompt, previousParams = imageParams
        let hadText = !previousPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && previousPrompt != record.prompt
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
            imageParams.transparentBackground = model.supportsTransparentBackground && s.transparentBackground
            if model.supportsSeed {
                // Con la misma semilla, Klein repite el resultado.
                imageParams.seed = s.seed
                imageParams.steps = s.steps ?? Flux3KleinImageRequest.defaultSteps
            }
        }
        tool = .generate
        mode = .generate
        let references = record.referenceCount ?? 0
        let text = references > 0
            ? "Prompt y parámetros recuperados. Usó \(references) referencia(s): vuelve a añadirlas si las necesitas."
            : "Prompt y parámetros recuperados."
        if hadText {
            undoNotice = UndoNotice(text: text) { [weak self] in
                self?.prompt = previousPrompt
                self?.imageParams = previousParams
            }
        } else {
            notice = text
        }
    }

    // MARK: - Tira: filtro, teclado y Papelera

    /// Lo que muestra la tira según su filtro, lo más reciente primero.
    var stripItems: [StoredResult] {
        switch stripFilter {
        case .all: return history.items
        case .favorites: return history.items.filter(\.record.isFavorite)
        case .session: return history.sessionItems
        }
    }

    /// ↑ / ↓: pasa a la imagen anterior o siguiente de la tira.
    func selectAdjacent(_ offset: Int) {
        let items = stripItems
        guard !items.isEmpty else { return }
        guard let current = items.firstIndex(where: { $0.fileURL == focusedURL }) else {
            focusedURL = items[0].fileURL
            return
        }
        let next = current + offset
        guard items.indices.contains(next) else { return }
        focusedURL = items[next].fileURL
    }

    /// Mueve un resultado a la Papelera de macOS (se puede recuperar desde allí).
    /// Si era la imagen seleccionada, se pasa a la siguiente de la tira.
    func moveToTrash(_ url: URL) {
        guard let item = history.item(for: url) else {
            alert = AppAlert(title: "No se puede mover a la Papelera",
                             message: "Solo se mueven a la Papelera los resultados de la app. Esta imagen se abrió desde el Mac: bórrala en el Finder.")
            return
        }
        if focusedURL == url {
            let items = stripItems
            if let index = items.firstIndex(where: { $0.fileURL == url }) {
                let neighbor = items.indices.contains(index + 1) ? items[index + 1] : (index > 0 ? items[index - 1] : nil)
                focusedURL = neighbor?.fileURL
            } else {
                focusedURL = nil
            }
        }
        if compareURL == url { compareURL = nil }
        unseenResults.remove(url)
        history.moveToTrash(item)
        notice = "Movida a la Papelera (se puede recuperar desde la Papelera de macOS)"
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
        case .fill:
            // «Pintar y rellenar» vive ahora dentro de Editar, con el pincel.
            tool = .edit
            preciseEdit.markTool = .brush
        case .deblur: tool = .deblur
        case .tryOn: tool = .tryOn
        case .video: tool = .video
        default: tool = .generate
        }
        // Con Nano Banana, las herramientas que solo tiene FLUX están apagadas también desde «Enviar a».
        if imageModel.isGoogle, !tool.worksWithNanoBanana {
            notice = "\(tool.title) solo funciona con FLUX: cambia de motor arriba, en la barra lateral."
            return
        }
        // «A vídeo» con otra imagen: el fotograma inicial es esta, no la que se envió antes.
        if tool == .video, !VideoModel.isVideo(url), !video.keyframes.contains(where: { $0.url == url }) {
            if video.keyframes.count == 1 { video.keyframes.removeAll() }
            video.addKeyframes([url])
        }
        focus(url, tool: tool)
    }

    /// Imagen de la que sale un resultado: de esta sesión o, si no, la guardada en su .json.
    func parent(of url: URL?) -> URL? {
        guard let url else { return nil }
        if let parent = parents[url] { return parent }
        guard let path = history.record(for: url)?.sourceFile else { return nil }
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

    var isGenerating: Bool { generatingCount > 0 }

    func cancelAllGenerations() {
        generateTasks.values.forEach { $0.cancel() }
    }
}

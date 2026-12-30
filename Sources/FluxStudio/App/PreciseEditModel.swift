import AppKit
import FluxCore
import SwiftUI

/// Una versión de la imagen en edición (la original o un resultado).
struct EditVersion: Identifiable {
    let id = UUID()
    let fileURL: URL
    let image: NSImage
    let pixelSize: CGSize
    /// Versión de la que sale (para el comparador Antes/Después).
    let parentIndex: Int?
}

/// Imagen de referencia de una región o global.
struct EditReference: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var thumbnail: NSImage?
    var encoded: ImageEncoder.Encoded?
    var error: String?

    var isProcessing: Bool { encoded == nil && error == nil }
}

/// Región dibujada. Las cajas se guardan normalizadas (0–1) para que sigan valiendo
/// aunque la siguiente versión tenga otro tamaño en píxeles.
struct RegionDraft: Identifiable, Equatable {
    let id = UUID()
    var kind: RegionKind = .edit
    /// Caja principal: origen (Editar, Mover, Proteger) o destino (Nuevo).
    var rect: CGRect
    /// Caja destino en el modo Mover.
    var target: CGRect?
    /// Cajas duplicadas: la misma instrucción y la misma referencia en otros sitios
    /// (p. ej. el mismo aplique en varias paredes). No se usan en Mover.
    var copies: [CGRect] = []
    var instruction = ""
    var reference: EditReference?

    var displayText: String {
        let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .anchor: return text.isEmpty ? "No cambiar" : text
        case .move: return text.isEmpty ? "Mover" : text
        case .remove: return text.isEmpty ? "Quitar" : text
        default: return text.isEmpty ? "Sin instrucción" : text
        }
    }
}

/// Estado de "Editar con precisión" (se conserva al cambiar de modo).
@MainActor
final class PreciseEditModel: ObservableObject {
    @Published var versions: [EditVersion] = []
    @Published var currentIndex = 0
    @Published var regions: [RegionDraft] = []
    @Published var selectedRegionID: UUID?
    @Published var globalInstruction = ""
    @Published var extraReferences: [EditReference] = []
    @Published var showRegions = true
    @Published var compareMode = false
    @Published var manualPrompt: String?
    @Published var resolution = "1k"
    @Published var count = 1
    @Published var safety = SafetyTolerance.defaultValue
    @Published var grounding: GroundingMode = ImageModel.default.defaultGrounding
    /// Calidad o rápido (solo FLUX 3.1).
    @Published var quality: QualityMode = .quality
    /// Modelo de imagen elegido (lo fija AppState y cambia cómo se envían las cajas).
    @Published private(set) var model: ImageModel = .default

    // MARK: Zona pintada (inpainting)

    /// Con qué se marca dónde va el cambio: cajas (guían la colocación y dejan que luz y sombras
    /// se adapten) o una zona pintada con pincel o polígono (solo cambia lo pintado).
    enum MarkTool: Hashable { case box, brush, polygon }
    @Published var markTool: MarkTool = .box {
        didSet {
            if markTool != .polygon { pendingPolygon = [] }
            if markTool != .box { selectedRegionID = nil }
        }
    }
    /// Se está marcando con pincel o polígono: la edición solo toca la zona pintada.
    var isPainting: Bool { markTool != .box }
    @Published private(set) var strokes: [MaskStroke] = []
    @Published private(set) var maskInverted = false
    /// true = «Desmarcar» (quita pintura).
    @Published var isEraser = false
    /// Radio del pincel como fracción del ancho de la imagen.
    @Published var brushRadius = 0.03
    /// Vértices del polígono que se está dibujando (0–1). Se cierra al pulsar el primero.
    @Published private(set) var pendingPolygon: [CGPoint] = []
    /// Píxeles que se agranda la zona pintada (máscara en FLUX 3.1; pegado en FLUX 3 y Klein).
    @Published var grow = Double(MaskFill.defaultGrow)
    /// Anchura del borde suavizado de la zona pintada.
    @Published var feather = Double(MaskFill.defaultFeather)
    /// Caja (0–1) que encierra lo pintado, o nil si no hay nada.
    @Published private(set) var paintedBox: CGRect?

    var maskIsEmpty: Bool { MaskRenderer.isEmpty(strokes: strokes, inverted: maskInverted) }

    /// Zona pintada muy estrecha: lo nuevo (con su sombra y su reflejo) no cabe dentro.
    var maskIsThin: Bool {
        guard let box = paintedBox, let size = current?.pixelSize else { return false }
        let short = min(Double(box.width) * Double(size.width), Double(box.height) * Double(size.height))
        return short < 0.04 * Double(max(size.width, size.height))
    }
    @Published var zoom: CGFloat = 1
    @Published var pan: CGSize = .zero
    /// Ediciones en marcha de la imagen abierta ahora (las de otras imágenes siguen por detrás).
    @Published private(set) var runningCount = 0
    var isGenerating: Bool { runningCount > 0 }
    @Published private(set) var statusText = ""
    @Published var loadError: String?

    /// Estado de interacción que no necesita redibujar la vista.
    var spaceHeld = false
    var pointerInCanvas = false
    /// Mientras se arrastra o redimensiona una caja, la tarjeta de la región se oculta
    /// para que no vaya dando saltos detrás del puntero.
    @Published var isDraggingBox = false

    /// Identifica la imagen abierta: cambia al abrir otra o al empezar de nuevo. Las ediciones
    /// lanzadas antes siguen en marcha y guardan su resultado en la tira y el Historial,
    /// pero ya no tocan las versiones ni el estado de la imagen nueva.
    private var session = UUID()
    /// Imagen pedida que aún se está cargando.
    private var pendingURL: URL?
    private var explicitResolutionSession: UUID?
    /// «Consultar internet» que había antes de pasar a Nano Banana.
    private var groundingBeforeGoogle: GroundingMode?

    // Deshacer / rehacer de regiones (⌘Z / ⇧⌘Z).
    private struct Snapshot {
        var regions: [RegionDraft]
        var strokes: [MaskStroke]
        var inverted: Bool
    }
    private var snapshot: Snapshot { Snapshot(regions: regions, strokes: strokes, inverted: maskInverted) }
    private var undoStack: [Snapshot] = [] { didSet { canUndo = !undoStack.isEmpty } }
    private var redoStack: [Snapshot] = [] { didSet { canRedo = !redoStack.isEmpty } }
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Referencias ya preparadas, por id (para restaurarlas listas al deshacer o al volver a una imagen).
    private var readyReferences: [UUID: EditReference] = [:]
    private var generationTasks: [UUID: (session: UUID, task: Task<Void, Never>)] = [:]

    var current: EditVersion? {
        versions.indices.contains(currentIndex) ? versions[currentIndex] : nil
    }

    var parentOfCurrent: EditVersion? {
        guard let p = current?.parentIndex, versions.indices.contains(p) else { return nil }
        return versions[p]
    }

    // MARK: - Imagen

    /// Abre una imagen. Si sale de una edición (`parent`), la imagen de la que sale se carga
    /// como versión anterior, para poder comparar «Antes / Después» y volver a ella.
    /// La imagen se decodifica fuera del hilo principal; mientras tanto no hay versión actual.
    func load(_ url: URL, parent: URL? = nil) {
        stashWork()
        reset()
        loadError = nil
        pendingURL = url
        // Si ya habías trabajado en esta imagen durante la sesión, sus regiones y lo pintado vuelven.
        restoreWork(from: url)
        let token = session
        Task {
            let version = await Self.makeVersion(url, parentIndex: nil)
            var before: EditVersion?
            if let parent, parent != url { before = await Self.makeVersion(parent, parentIndex: nil) }
            guard session == token, pendingURL == url else { return }
            pendingURL = nil
            guard let version else {
                loadError = "No se puede abrir «\(url.lastPathComponent)»."
                return
            }
            if let before {
                versions = [before, EditVersion(fileURL: url, image: version.image, pixelSize: version.pixelSize, parentIndex: 0)]
                currentIndex = 1
            } else {
                versions = [version]
                currentIndex = 0
            }
            refreshPaintedBox()
            if explicitResolutionSession != token {
                resolution = model.suggestedEditResolution(width: version.pixelSize.width, height: version.pixelSize.height)
            }
        }
    }

    /// Fija la resolución a mano (p. ej. desde el Asistente) para que al terminar de cargar
    /// la imagen no se sustituya por la sugerida.
    func setResolution(_ value: String) {
        resolution = value
        explicitResolutionSession = session
    }

    private static func makeVersion(_ url: URL, parentIndex: Int?) async -> EditVersion? {
        guard let image = await ThumbnailLoader.load(url, maxPixelSize: 4096) else { return nil }
        var size = ImageEncoder.pixelSize(fileURL: url).map { CGSize(width: $0.width, height: $0.height) } ?? image.size
        // Fotos con orientación EXIF girada: el tamaño va como se ve en pantalla.
        if (size.width > size.height) != (image.size.width > image.size.height) {
            size = CGSize(width: size.height, height: size.width)
        }
        return EditVersion(fileURL: url, image: image, pixelSize: size, parentIndex: parentIndex)
    }

    func reset() {
        // No se cancela nada: lo que esté en marcha termina por detrás.
        session = UUID()
        pendingURL = nil
        versions = []
        currentIndex = 0
        regions = []
        selectedRegionID = nil
        globalInstruction = ""
        extraReferences = []
        manualPrompt = nil
        strokes = []
        maskInverted = false
        pendingPolygon = []
        isEraser = false
        paintedBox = nil
        compareMode = false
        zoom = 1
        pan = .zero
        runningCount = 0
        statusText = ""
        undoStack = []
        redoStack = []
    }

    /// «Empezar de nuevo»: olvida regiones y versiones (también lo guardado de estas imágenes)
    /// y devuelve la imagen original para volver a abrirla.
    func startOver() -> URL? {
        let original = versions.first?.fileURL
        for version in versions { savedWork[version.fileURL] = nil }
        versions = []
        reset()
        return original
    }

    // MARK: - Trabajo por imagen

    /// Lo que se está preparando sobre cada imagen (instrucción, regiones, zona pintada y
    /// referencias). Cada versión tiene lo suyo: un resultado nuevo empieza limpio, listo para la
    /// siguiente edición, y al volver a la imagen de la que sale está la edición que lo produjo.
    private struct SavedWork {
        var regions: [RegionDraft]
        var globalInstruction: String
        var extraReferences: [EditReference]
        var manualPrompt: String?
        var strokes: [MaskStroke]
        var inverted: Bool
    }
    private var savedWork: [URL: SavedWork] = [:]

    /// Hay algo preparado sobre la imagen actual.
    var hasWork: Bool {
        !regions.isEmpty || !extraReferences.isEmpty || manualPrompt != nil || !maskIsEmpty
            || !globalInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func stashWork() {
        guard let url = current?.fileURL else { return }
        savedWork[url] = hasWork
            ? SavedWork(regions: regions, globalInstruction: globalInstruction, extraReferences: extraReferences,
                        manualPrompt: manualPrompt, strokes: strokes, inverted: maskInverted)
            : nil
    }

    /// Pone en pantalla lo guardado para una imagen (o lo deja todo limpio si no había nada).
    private func restoreWork(from url: URL) {
        let saved = savedWork[url]
        regions = (saved?.regions ?? []).map { self.refreshed($0) }
        globalInstruction = saved?.globalInstruction ?? ""
        extraReferences = (saved?.extraReferences ?? []).map { self.refreshed($0) }
        manualPrompt = saved?.manualPrompt
        strokes = saved?.strokes ?? []
        maskInverted = saved?.inverted ?? false
        pendingPolygon = []
        isEraser = false
        selectedRegionID = nil
        undoStack = []
        redoStack = []
        refreshPaintedBox()
    }

    /// Cambia de versión: guarda lo preparado en la que se deja y recupera lo de la nueva.
    private func setCurrent(_ index: Int) {
        guard versions.indices.contains(index), index != currentIndex else { return }
        stashWork()
        currentIndex = index
        restoreWork(from: versions[index].fileURL)
    }

    /// La imagen actual está limpia y sale de otra que tiene una edición guardada.
    var canRecoverPrevious: Bool {
        guard !hasWork, let parent = parentOfCurrent else { return false }
        return savedWork[parent.fileURL] != nil
    }

    /// Trae a la imagen actual la edición que la produjo (para repetirla o retocarla encima).
    func recoverPrevious() {
        guard !hasWork, let parent = parentOfCurrent, savedWork[parent.fileURL] != nil else { return }
        restoreWork(from: parent.fileURL)
    }

    /// Resolución de salida más parecida a la de la imagen original.
    static func suggestedResolution(for size: CGSize, model: ImageModel = .flux3) -> String {
        model.suggestedEditResolution(width: size.width, height: size.height)
    }

    /// Reajusta las opciones al cambiar de modelo.
    func adapt(to newModel: ImageModel) {
        guard newModel != model else { return }
        model = newModel
        if newModel == .flux31 {
            // En FLUX 3.1 la documentación recomienda editar «como la original».
            resolution = newModel.matchFirstImage
        } else {
            let wasMatch = ["match_first_image", "match_input"].contains(resolution)
            let converted = newModel.convertResolution(resolution, forEdit: true)
            if let size = current?.pixelSize,
               !newModel.editResolutions.contains(converted) || (wasMatch && newModel.isGoogle) {
                // El modelo nuevo no tiene «como la original»: la resolución que más se le parece.
                resolution = newModel.suggestedEditResolution(width: size.width, height: size.height)
            } else {
                resolution = converted
            }
        }
        // Lo escrito a mano en «Ver prompt» era para el modelo anterior (formato distinto).
        manualPrompt = nil
        if !newModel.supportsGroundingModes, grounding == .force { grounding = .auto }
        // En Nano Banana 3 la búsqueda empieza apagada (añade espera y casi nunca hace falta al editar);
        // al volver a FLUX se recupera la que había.
        if newModel.isGoogle {
            if groundingBeforeGoogle == nil {
                groundingBeforeGoogle = grounding
                grounding = .off
            }
        } else if let saved = groundingBeforeGoogle {
            grounding = saved
            groundingBeforeGoogle = nil
        }
        safety = SafetyTolerance.clamp(safety, for: newModel.endpoint)
        // La franja gris de la máscara de FLUX 3.1 va más estrecha que el pegado de FLUX 3.
        if newModel.supportsMask { feather = min(feather, 30) }
    }

    /// Muestra la imagen seleccionada en el Estudio: si es una versión ya conocida
    /// se conserva el trabajo (regiones); si es otra imagen, se abre (y recupera lo que
    /// hubieras dejado a medias en ella).
    func sync(with url: URL?, parent: URL? = nil) {
        guard let url, pendingURL != url else { return }
        if let index = versions.firstIndex(where: { $0.fileURL == url }) {
            pendingURL = nil
            if index != currentIndex { goToVersion(index) }
        } else if let parent, let parentIndex = versions.firstIndex(where: { $0.fileURL == parent }) {
            // Un resultado de esta imagen (p. ej. una edición que acaba de llegar): se añade
            // como versión nueva y se conservan las anteriores, las regiones y «Antes / Después».
            pendingURL = url
            let token = session
            Task {
                let version = await Self.makeVersion(url, parentIndex: parentIndex)
                guard session == token, pendingURL == url else { return }
                pendingURL = nil
                if let existing = versions.firstIndex(where: { $0.fileURL == url }) {
                    setCurrent(existing)
                } else if let version {
                    versions.append(version)
                    setCurrent(versions.count - 1)
                }
            }
        } else {
            load(url, parent: parent)
        }
    }

    func goToVersion(_ index: Int) {
        guard versions.indices.contains(index) else { return }
        setCurrent(index)
        if current?.parentIndex == nil { compareMode = false }
    }

    // MARK: - Regiones

    /// Guarda el estado de las regiones y de la zona pintada antes de un cambio, para poder deshacerlo.
    func registerUndo() {
        undoStack.append(snapshot)
        if undoStack.count > 60 { undoStack.removeFirst() }
        redoStack = []
    }

    func undo() {
        // Con un polígono a medias, ⌘Z quita su último vértice.
        if !pendingPolygon.isEmpty {
            pendingPolygon.removeLast()
            return
        }
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(snapshot)
        restore(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(snapshot)
        restore(next)
    }

    /// Vuelve a un estado guardado sin perder lo último escrito en las instrucciones.
    private func restore(_ saved: Snapshot) {
        let typed = Dictionary(regions.map { ($0.id, $0.instruction) }, uniquingKeysWith: { first, _ in first })
        regions = saved.regions.map { item in
            var region = self.refreshed(item)
            if let text = typed[region.id] { region.instruction = text }
            return region
        }
        if let id = selectedRegionID, !regions.contains(where: { $0.id == id }) { selectedRegionID = nil }
        strokes = saved.strokes
        maskInverted = saved.inverted
        refreshPaintedBox()
    }

    // MARK: - Zona pintada

    func addStroke(_ stroke: MaskStroke) {
        guard stroke.hasArea else { return }
        registerUndo()
        strokes.append(stroke)
        refreshPaintedBox()
    }

    func addPolygonPoint(_ point: CGPoint) {
        pendingPolygon.append(point)
    }

    var canClosePolygon: Bool { pendingPolygon.count >= 3 }

    /// Cierra el polígono en curso y lo añade a la zona pintada (marca o desmarca, según el modo).
    func closePolygon() {
        guard canClosePolygon else { return }
        // Sin nada marcado no hay nada que desmarcar: se marca directamente.
        if isEraser && maskIsEmpty { isEraser = false }
        let stroke = MaskStroke(points: pendingPolygon, radius: 0, erases: isEraser, isPolygon: true)
        pendingPolygon = []
        addStroke(stroke)
    }

    func cancelPolygon() {
        pendingPolygon = []
    }

    func toggleInvertMask() {
        registerUndo()
        maskInverted.toggle()
        refreshPaintedBox()
    }

    /// Quita todo lo pintado (se puede deshacer con ⌘Z).
    func clearMask() {
        pendingPolygon = []
        isEraser = false
        guard !strokes.isEmpty || maskInverted else { return }
        registerUndo()
        strokes = []
        maskInverted = false
        refreshPaintedBox()
    }

    private func refreshPaintedBox() {
        let size = current?.pixelSize ?? CGSize(width: 1000, height: 1000)
        let width = Double(size.width), height = Double(size.height)
        guard !maskIsEmpty, width > 0, height > 0,
              let box = MaskFill.paintedBox(strokes: strokes, inverted: maskInverted,
                                            imageWidth: width, imageHeight: height, margin: 0)
        else {
            paintedBox = nil
            return
        }
        paintedBox = CGRect(x: box.x / width, y: box.y / height, width: box.width / width, height: box.height / height)
    }

    /// Una referencia guardada mientras aún se preparaba se sustituye por la ya lista.
    private func refreshed(_ reference: EditReference) -> EditReference {
        reference.isProcessing ? (readyReferences[reference.id] ?? reference) : reference
    }

    private func refreshed(_ region: RegionDraft) -> RegionDraft {
        var region = region
        if let reference = region.reference { region.reference = refreshed(reference) }
        return region
    }

    func addRegion(_ rect: CGRect) {
        registerUndo()
        let region = RegionDraft(rect: rect.clampedToUnit)
        regions.append(region)
        selectedRegionID = region.id
    }

    func addDefaultRegion() {
        let offset = CGFloat(regions.count % 5) * 0.04
        addRegion(CGRect(x: 0.35 + offset, y: 0.35 + offset, width: 0.3, height: 0.3))
    }

    /// Duplica la caja de una región: añade otra caja igual al lado de la última, con la
    /// misma instrucción y la misma referencia (la referencia se envía una sola vez).
    func duplicateBox(of id: UUID) {
        guard regions.first(where: { $0.id == id })?.kind != .move else { return }
        registerUndo()
        update(id) { region in
            guard region.kind != .move else { return }
            let last = region.copies.last ?? region.rect
            let gap: CGFloat = 0.02
            var next = last
            if last.maxX + gap + last.width <= 1 {
                next.origin.x = last.maxX + gap
            } else if last.maxY + gap + last.height <= 1 {
                next.origin.x = region.rect.minX
                next.origin.y = last.maxY + gap
            } else {
                next.origin.x = last.minX - 0.04
                next.origin.y = last.minY + 0.04
            }
            region.copies.append(next.clampedToUnit)
        }
        selectedRegionID = id
    }

    func removeCopy(_ index: Int, of id: UUID) {
        registerUndo()
        update(id) { region in
            guard region.copies.indices.contains(index) else { return }
            region.copies.remove(at: index)
        }
    }

    func clearRegions() {
        guard !regions.isEmpty else { return }
        registerUndo()
        regions.removeAll()
        selectedRegionID = nil
    }

    func removeRegion(_ id: UUID) {
        guard regions.contains(where: { $0.id == id }) else { return }
        registerUndo()
        regions.removeAll { $0.id == id }
        if selectedRegionID == id { selectedRegionID = nil }
    }

    func update(_ id: UUID, _ change: (inout RegionDraft) -> Void) {
        guard let i = regions.firstIndex(where: { $0.id == id }) else { return }
        change(&regions[i])
    }

    func setKind(_ kind: RegionKind, for id: UUID) {
        guard regions.first(where: { $0.id == id })?.kind != kind else { return }
        registerUndo()
        update(id) { region in
            region.kind = kind
            if kind == .move && region.target == nil {
                var t = region.rect
                t.origin.x = min(1 - t.width, t.origin.x + max(0.1, t.width * 0.6))
                region.target = t.clampedToUnit
            }
            if kind != .move { region.target = nil } else { region.copies = [] }
            // «Quitar» no usa imagen de referencia: no se envía para nada.
            if kind == .remove { region.reference = nil }
        }
    }

    func number(of id: UUID) -> Int {
        (regions.firstIndex { $0.id == id } ?? 0) + 1
    }

    /// Caja en píxeles de la versión actual.
    func pixelRect(_ r: CGRect) -> PixelRect {
        let size = current?.pixelSize ?? CGSize(width: 1000, height: 1000)
        return PixelRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
    }

    func isTooSmall(_ region: RegionDraft) -> Bool {
        PreciseEdit.isTooSmall(pixelRect(region.rect)) || (region.target.map { PreciseEdit.isTooSmall(pixelRect($0)) } ?? false)
            || region.copies.contains { PreciseEdit.isTooSmall(pixelRect($0)) }
    }

    // MARK: - Referencias

    func setRegionReference(_ url: URL, for id: UUID) {
        let reference = EditReference(url: url)
        registerUndo()
        update(id) { $0.reference = reference }
        prepare(reference) { [weak self] ready in
            self?.update(id) { if $0.reference?.id == ready.id { $0.reference = ready } }
        }
    }

    /// Referencias extra que caben: la API admite 10 imágenes con la base (9 si además va la máscara de FLUX 3.1).
    private var maxExtraReferences: Int { isPainting && model == .flux31 ? 8 : 9 }

    func addExtraReferences(_ urls: [URL]) {
        for url in urls.filter(ReferenceImage.isSupported) where extraReferences.count + regionReferenceCount < maxExtraReferences {
            let reference = EditReference(url: url)
            extraReferences.append(reference)
            prepare(reference) { [weak self] ready in
                guard let self, let i = self.extraReferences.firstIndex(where: { $0.id == ready.id }) else { return }
                self.extraReferences[i] = ready
            }
        }
    }

    private var regionReferenceCount: Int { regions.filter { $0.reference != nil }.count }

    private func prepare(_ reference: EditReference, completion: @escaping @MainActor (EditReference) -> Void) {
        let url = reference.url
        Task {
            var ready = reference
            ready.thumbnail = await ThumbnailLoader.load(url, maxPixelSize: 200)
            let result = await Task.detached(priority: .userInitiated) { () -> Result<ImageEncoder.Encoded, Error> in
                Result { try ImageEncoder.encode(fileURL: url) }
            }.value
            switch result {
            case .success(let encoded): ready.encoded = encoded
            case .failure(let error): ready.error = error.localizedDescription
            }
            readyReferences[ready.id] = ready
            completion(ready)
        }
    }

    // MARK: - Prompt

    /// Orden de `images`: [imagen actual, referencias de regiones…, referencias globales…].
    private var referenceLayout: (regionIndex: [UUID: Int], extra: [Int]) {
        var next = 1
        var map: [UUID: Int] = [:]
        for region in regions where region.reference != nil {
            map[region.id] = next
            next += 1
        }
        let extra = extraReferences.indices.map { next + $0 }
        return (map, extra)
    }

    var specs: [EditRegionSpec] {
        let layout = referenceLayout
        return regions.enumerated().map { index, region in
            let primary = pixelRect(region.rect)
            let copies = region.copies.map(pixelRect)
            switch region.kind {
            case .new:
                return EditRegionSpec(number: index + 1, kind: .new, target: primary,
                                      instruction: region.instruction, referenceImageIndex: layout.regionIndex[region.id],
                                      copies: copies)
            case .move:
                return EditRegionSpec(number: index + 1, kind: .move, source: primary,
                                      target: region.target.map(pixelRect), instruction: region.instruction,
                                      referenceImageIndex: layout.regionIndex[region.id])
            case .edit, .anchor, .remove:
                return EditRegionSpec(number: index + 1, kind: region.kind, source: primary,
                                      instruction: region.instruction, referenceImageIndex: layout.regionIndex[region.id],
                                      copies: copies)
            }
        }
    }

    /// Prompt y cajas de FLUX 3.1 (las cajas van en `bounding_boxes`).
    var flux31Edit: PreciseEdit.Flux31Edit {
        let size = current?.pixelSize ?? CGSize(width: 1000, height: 1000)
        return PreciseEdit.buildFlux31(
            globalInstruction: globalInstruction, regions: specs,
            imageWidth: size.width, imageHeight: size.height,
            extraReferenceIndices: referenceLayout.extra
        )
    }

    /// Prompt de la zona pintada. Con FLUX 3.1 la zona va aparte, como máscara; con FLUX 3 y Klein
    /// (sin máscara) se señala la caja de lo pintado y después solo se pega lo de dentro.
    private var paintPrompt: String {
        let references = extraReferences.count
        if model.supportsMask {
            return MaskFill.flux31Prompt(instruction: globalInstruction, referenceCount: references)
        }
        let size = current?.pixelSize ?? CGSize(width: 1000, height: 1000)
        let width = Double(size.width), height = Double(size.height)
        guard let painted = paintedBox else {
            return PreciseEdit.buildPrompt(globalInstruction: globalInstruction, regions: [],
                                           imageWidth: width, imageHeight: height,
                                           extraReferenceIndices: references > 0 ? Array(1...references) : [])
        }
        // Un poco de margen alrededor de lo pintado da contexto al modelo.
        let pad = 0.02 * max(width, height)
        let x0 = max(0, Double(painted.minX) * width - pad), y0 = max(0, Double(painted.minY) * height - pad)
        let x1 = min(width, Double(painted.maxX) * width + pad), y1 = min(height, Double(painted.maxY) * height + pad)
        let region = EditRegionSpec(number: 1, kind: .edit,
                                    source: PixelRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0),
                                    instruction: globalInstruction, referenceImageIndex: references > 0 ? 1 : nil)
        return PreciseEdit.buildPrompt(globalInstruction: "", regions: [region],
                                       imageWidth: width, imageHeight: height,
                                       extraReferenceIndices: references > 1 ? Array(2...references) : [])
    }

    var automaticPrompt: String {
        if isPainting { return paintPrompt }
        if model == .flux31 { return flux31Edit.prompt }
        let size = current?.pixelSize ?? CGSize(width: 1000, height: 1000)
        return PreciseEdit.buildPrompt(
            globalInstruction: globalInstruction, regions: specs,
            imageWidth: size.width, imageHeight: size.height,
            extraReferenceIndices: referenceLayout.extra
        )
    }

    var effectivePrompt: String { manualPrompt ?? automaticPrompt }

    /// Texto legible para el Historial (búsqueda).
    var summary: String {
        var parts: [String] = []
        let global = globalInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if isPainting { return global.isEmpty ? "Zona pintada" : "Zona pintada: \(global)" }
        if !global.isEmpty { parts.append(global) }
        for (i, r) in regions.enumerated() {
            let times = r.copies.isEmpty ? "" : " ×\(r.copies.count + 1)"
            parts.append("\(i + 1) [\(r.kind.spanishName)\(times)]: \(r.displayText)")
        }
        return parts.joined(separator: " · ")
    }

    var hasSomethingToDo: Bool {
        let hasText = manualPrompt.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
            || !globalInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // Pintando hace falta la zona y qué poner en ella.
        if isPainting { return !maskIsEmpty && hasText }
        return hasText || specs.contains { $0.isUsable && $0.kind != .anchor }
    }

    /// Qué falta para poder enviar la edición (nil = se puede).
    var sendBlocker: String? {
        if referencesBusy { return "Espera a que terminen de prepararse las referencias" }
        guard !hasSomethingToDo else { return nil }
        let hasText = manualPrompt.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
            || !globalInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isPainting {
            if maskIsEmpty { return hasText ? "Pinta la zona que quieres cambiar" : "Pinta una zona y escribe qué quieres en ella" }
            return "Escribe qué quieres en la zona pintada"
        }
        return "Escribe un cambio o añade una región"
    }

    var referencesBusy: Bool {
        regions.contains { $0.reference?.isProcessing ?? false } || extraReferences.contains(where: \.isProcessing)
    }

    // MARK: - Generar

    func generate(using state: AppState) {
        guard let version = current else { return }
        let painting = isPainting
        guard hasSomethingToDo else {
            state.alert = painting
                ? AppAlert(title: "Falta la zona o el texto", message: "Pinta la zona que debe cambiar y escribe qué quieres en ella.")
                : AppAlert(title: "Nada que editar", message: "Escribe qué debe cambiar en alguna región o un cambio para toda la imagen.")
            return
        }
        if let failed = (regions.compactMap(\.reference) + extraReferences).first(where: { $0.error != nil }) {
            state.alert = AppAlert(title: "Referencia no válida", message: "«\(failed.url.lastPathComponent)»: \(failed.error ?? "")")
            return
        }
        guard !referencesBusy else { return }
        // La clave se lee del Llavero fuera del hilo principal (la primera vez macOS pregunta).
        let account = state.settings.keyAccount(for: model.endpoint)
        guard state.settings.keyLoaded(account) else {
            state.settings.loadKey(account) { [weak self] in self?.generate(using: state) }
            return
        }
        let client: SettingsStore.JobClient
        do {
            client = try state.settings.makeJobClient(for: model.endpoint)
        } catch {
            state.alert = AppAlert(title: "Falta la API key", message: error.localizedDescription, opensSettings: true)
            return
        }

        let model = model
        // Pintando no se envían cajas: la zona pintada es la que manda.
        let edit31 = !painting && model == .flux31 ? flux31Edit : nil
        if let edit31, edit31.droppedBoxes > 0 {
            state.alert = AppAlert(title: "Demasiadas cajas",
                                   message: "\(model.displayName) admite como mucho \(ImageModel.maxBoundingBoxes) cajas por petición (contando las duplicadas). Quita \(edit31.droppedBoxes) para continuar.")
            return
        }
        let boxes = edit31?.boxes ?? []
        let prompt = effectivePrompt
        let summaryText = summary.isEmpty ? "Edición" : summary
        let regionRefs = painting ? [] : regions.compactMap { $0.reference?.encoded?.base64 }
        let extraRefs = extraReferences.compactMap { $0.encoded?.base64 }
        let strokes = strokes, inverted = maskInverted
        let grow = Int(grow), feather = Int(feather)
        let sendsMask = painting && model.supportsMask
        var transform: AppState.JobTransform?
        if painting && (!model.supportsMask || model.pastesMaskedResult) {
            // Sin máscara (FLUX 3 y Klein), o con un modelo que regenera toda la imagen aunque lleve
            // máscara (Nano Banana 3): del resultado solo se pega lo pintado sobre la foto original.
            let format = state.settings.imageOutputFormat
            let originalURL = version.fileURL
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
        let jobTransform = transform
        let n = max(1, min(4, count))
        let parentIndex = currentIndex
        let sourceURL = version.fileURL
        let options = FluxImageOptions(aspectRatio: model.editAspectRatio, resolution: resolution,
                                       safetyTolerance: safety, grounding: grounding, quality: quality,
                                       outputFormat: state.settings.imageOutputFormat)
        let requestID = UUID()
        let mySession = session

        runningCount += 1
        statusText = "Preparando imagen"
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.generationTasks[requestID] = nil
                if self.session == mySession {
                    self.runningCount = max(0, self.runningCount - 1)
                    if self.runningCount == 0 { self.statusText = "" }
                }
            }
            do {
                // Nano Banana 3 no acepta máscaras de más de 2K: la imagen se envía a ese tamaño como mucho.
                let maxDimension = sendsMask ? model.maxMaskedImageDimension : ImageEncoder.defaultMaxDimension
                let base = try await Task.detached(priority: .userInitiated) {
                    try ImageEncoder.encode(fileURL: sourceURL, maxDimension: maxDimension)
                }.value
                // La máscara, al tamaño exacto de la imagen que se envía (misma proporción que la imagen 1).
                var mask: String?
                if sendsMask {
                    mask = try await Self.maskBase64(strokes: strokes, inverted: inverted,
                                                     width: base.pixelWidth, height: base.pixelHeight,
                                                     grow: grow, feather: feather)
                }
                let body = model.request(prompt: prompt, images: [base.base64] + regionRefs + extraRefs,
                                         options: options, mask: mask, boxes: boxes)
                let parameters = (try? JSONValue(encoding: body))?.strippingLargeStrings() ?? .null
                if session == mySession { statusText = "Enviando" }

                var failures: [String] = []
                await withTaskGroup(of: Result<AppState.JobOutput, Error>.self) { group in
                    for index in 0..<n {
                        group.addTask { @MainActor in
                            do {
                                return .success(try await state.runJob(
                                    client: client, endpoint: body.endpoint, body: body,
                                    modelName: "Editar", prefix: "precise-edit", index: index,
                                    prompt: summaryText, sentPrompt: prompt, parameters: parameters,
                                    referenceCount: regionRefs.count + extraRefs.count,
                                    source: sourceURL, group: requestID, transform: jobTransform
                                ) { [weak self] phase, _, _ in
                                    guard let self, self.session == mySession else { return }
                                    self.statusText = Self.describe(phase)
                                })
                            } catch {
                                return .failure(error)
                            }
                        }
                    }
                    for await result in group {
                        switch result {
                        case .success(let output):
                            // Si mientras tanto se ha abierto otra imagen, el resultado solo va a la tira.
                            guard self.session == mySession else { break }
                            // Solo pasa a la versión nueva si el Estudio la ha seleccionado (selección estable).
                            self.appendVersion(from: output, parent: parentIndex,
                                               select: state.focusedURL == output.stored.fileURL)
                        case .failure(let error):
                            if !(error is CancellationError), !(error is ReportedJobError) { failures.append(error.localizedDescription) }
                        }
                    }
                }
                if !failures.isEmpty {
                    state.alert = AppAlert(title: "No se ha podido editar", message: failures.first ?? "")
                }
            } catch is CancellationError {
            } catch {
                state.alert = AppAlert(title: "No se ha podido editar", message: error.localizedDescription)
            }
        }
        generationTasks[requestID] = (mySession, task)
    }

    // MARK: - Escalar (Nano Banana 3)

    /// Tamaños a los que se puede escalar la imagen abierta (vacío si no se puede o el motor no escala).
    var upscaleSizes: [String] {
        guard model.supportsUpscale, let size = current?.pixelSize else { return [] }
        return NanoBananaUpscale.availableSizes(width: Int(size.width), height: Int(size.height))
    }

    /// Por qué «Escalar» está desactivado, o nil si se puede usar.
    var upscaleDisabledReason: String? {
        guard model.supportsUpscale else { return "Escalar funciona con Nano Banana 3: cambia de motor arriba a la izquierda." }
        guard let size = current?.pixelSize else { return "Abre una imagen para escalarla." }
        return NanoBananaUpscale.unavailableReason(width: Int(size.width), height: Int(size.height))
    }

    /// Sube la imagen abierta a 2K, 4K u 8K sin cambiar su contenido. El resultado es una versión más.
    func upscale(to size: String, using state: AppState) {
        guard let version = current, model.supportsUpscale else { return }
        let account = state.settings.keyAccount(for: model.endpoint)
        guard state.settings.keyLoaded(account) else {
            state.settings.loadKey(account) { [weak self] in self?.upscale(to: size, using: state) }
            return
        }
        let client: SettingsStore.JobClient
        do {
            client = try state.settings.makeJobClient(for: model.endpoint)
        } catch {
            state.alert = AppAlert(title: "Falta la API key", message: error.localizedDescription, opensSettings: true)
            return
        }
        let endpoint = model.endpoint
        let format = state.settings.imageOutputFormat
        let parentIndex = currentIndex
        let sourceURL = version.fileURL
        let requestID = UUID()
        let mySession = session
        let title = "Escalar a \(size)"

        runningCount += 1
        statusText = "Preparando imagen"
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.generationTasks[requestID] = nil
                if self.session == mySession {
                    self.runningCount = max(0, self.runningCount - 1)
                    if self.runningCount == 0 { self.statusText = "" }
                }
            }
            do {
                let base = try await Task.detached(priority: .userInitiated) {
                    try ImageEncoder.encode(fileURL: sourceURL, maxDimension: NanoBananaUpscale.maxInputDimension)
                }.value
                let body = FluxImageRequest.nanoBanana(.upscale(image: base.base64, imageSize: size, outputFormat: format))
                let parameters = (try? JSONValue(encoding: body))?.strippingLargeStrings() ?? .null
                if self.session == mySession { self.statusText = "Escalando a \(size)" }
                let output = try await state.runJob(
                    client: client, endpoint: endpoint, body: body,
                    modelName: "Escalar", prefix: "upscale", index: 0,
                    prompt: title, sentPrompt: "", parameters: parameters, referenceCount: 0,
                    source: sourceURL, group: requestID, transform: nil
                ) { [weak self] phase, _, _ in
                    guard let self, self.session == mySession, case .downloading = phase else { return }
                    self.statusText = "Guardando"
                }
                guard self.session == mySession else { return }
                self.appendVersion(from: output, parent: parentIndex,
                                   select: state.focusedURL == output.stored.fileURL)
            } catch is CancellationError {
            } catch is ReportedJobError {
            } catch {
                state.alert = AppAlert(title: "No se ha podido escalar", message: error.localizedDescription)
            }
        }
        generationTasks[requestID] = (mySession, task)
    }

    private static func maskBase64(strokes: [MaskStroke], inverted: Bool, width: Int, height: Int,
                                   grow: Int, feather: Int) async throws -> String {
        try await Task.detached(priority: .userInitiated) { () throws -> String in
            guard let png = MaskFill.flux31MaskPNG(strokes: strokes, inverted: inverted, width: width, height: height,
                                                   grow: grow, feather: feather)
            else { throw MaskToolModel.MaskError() }
            return png.base64EncodedString()
        }.value
    }

    /// Cancela las ediciones de la imagen abierta (las de otras imágenes siguen).
    func cancelGeneration() {
        for (_, entry) in generationTasks where entry.session == session {
            entry.task.cancel()
        }
    }

    private func appendVersion(from output: AppState.JobOutput, parent: Int, select: Bool) {
        // Puede que ya se haya añadido al seleccionarla en el Estudio.
        if let existing = versions.firstIndex(where: { $0.fileURL == output.stored.fileURL }) {
            if select { setCurrent(existing) }
            return
        }
        guard let image = NSImage(data: output.data) else { return }
        let size = ImageEncoder.pixelSize(fileURL: output.stored.fileURL).map { CGSize(width: $0.width, height: $0.height) } ?? image.size
        versions.append(EditVersion(fileURL: output.stored.fileURL, image: image, pixelSize: size, parentIndex: parent))
        if select { setCurrent(versions.count - 1) }
    }

    static func describe(_ phase: ResultSlot.Phase) -> String {
        switch phase {
        case .submitting: return "Enviando"
        case .running(let s): return s.spanishLabel
        case .downloading: return "Descargando"
        default: return ""
        }
    }
}

extension CGRect {
    /// Recorta un rectángulo normalizado al cuadrado 0–1.
    var clampedToUnit: CGRect {
        var r = standardized
        r.size.width = min(max(r.width, 0.005), 1)
        r.size.height = min(max(r.height, 0.005), 1)
        r.origin.x = min(max(r.minX, 0), 1 - r.width)
        r.origin.y = min(max(r.minY, 0), 1 - r.height)
        return r
    }
}

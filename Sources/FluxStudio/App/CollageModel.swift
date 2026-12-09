import AppKit
import Combine
import CoreImage
import FluxCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// Una capa del collage: una imagen colocada sobre la base con su cuadrilátero.
struct CollageLayer: Identifiable, Equatable {
    let id: UUID
    let sourceURL: URL
    /// Imagen de partida de la capa (reducida si era muy grande; ya recortada si se quitó el fondo).
    private(set) var original: CGImage
    /// Máscara de la goma (gris, mismo tamaño: blanco = se ve). nil = no se ha borrado nada.
    private(set) var mask: CGImage?
    /// Lo que se pinta y se aplana: `original` con la máscara aplicada.
    private(set) var cgImage: CGImage
    private(set) var image: NSImage
    var quad: CollageQuad
    var opacity: Double = 1
    var isVisible = true
    /// Se le ha quitado el fondo.
    var isCutOut = false
    /// Recorte automático sin retocar (de «Quitar fondo»), para poder ajustar el borde después.
    private(set) var autoMask: CGImage?
    /// Ajustes del borde del recorte automático (en píxeles de la imagen de la capa).
    private(set) var maskEdge: Double = 0
    private(set) var maskFeather: Double = 1
    /// Cambian cuando cambia la imagen o la máscara (nombres de archivo al guardar).
    private(set) var originalToken = CollageLayer.newToken()
    private(set) var maskToken = CollageLayer.newToken()
    private(set) var autoMaskToken = CollageLayer.newToken()
    /// Nombre propio («Objeto 1»…); sin él se usa el del archivo de origen.
    var title: String?
    /// Sacada de la propia base con «Separar en capas» (no se envía como foto original).
    var isFromBase = false

    static func newToken() -> String { String(UUID().uuidString.prefix(8)).lowercased() }

    init(id: UUID = UUID(), sourceURL: URL, original: CGImage, mask: CGImage? = nil, quad: CollageQuad,
         opacity: Double = 1, isVisible: Bool = true, isCutOut: Bool = false,
         autoMask: CGImage? = nil, maskEdge: Double = 0, maskFeather: Double = 1,
         title: String? = nil, isFromBase: Bool = false) {
        self.id = id
        self.title = title
        self.isFromBase = isFromBase
        self.autoMask = autoMask
        self.maskEdge = maskEdge
        self.maskFeather = maskFeather
        self.sourceURL = sourceURL
        self.original = original
        self.mask = mask
        let shown = mask.flatMap { Self.composite(original, mask: $0) } ?? original
        self.cgImage = shown
        self.image = NSImage(cgImage: shown, size: .zero)
        self.quad = quad
        self.opacity = opacity
        self.isVisible = isVisible
        self.isCutOut = isCutOut
    }

    /// Cambia la máscara de la goma (nil = todo visible) y recalcula la imagen.
    mutating func setMask(_ newMask: CGImage?) {
        mask = newMask
        maskToken = Self.newToken()
        let shown = newMask.flatMap { Self.composite(original, mask: $0) } ?? original
        cgImage = shown
        image = NSImage(cgImage: shown, size: .zero)
    }

    /// Nueva imagen de partida (p. ej. tras quitar el fondo); la goma empieza de cero.
    mutating func setOriginal(_ newOriginal: CGImage) {
        original = newOriginal
        originalToken = Self.newToken()
        autoMask = nil
        isCutOut = false
        setMask(nil)
    }

    /// Recorte automático: guarda la máscara sin retocar y aplica la ajustada.
    mutating func setAutoMask(_ raw: CGImage?, edge: Double, feather: Double, effective: CGImage?) {
        if raw !== autoMask { autoMaskToken = Self.newToken() }
        autoMask = raw
        maskEdge = edge
        maskFeather = feather
        isCutOut = raw != nil
        setMask(effective)
    }

    /// Recorta la imagen (y sus máscaras) a un rectángulo en píxeles, sin moverla en el lienzo.
    mutating func crop(to rect: CGRect) {
        guard let cropped = original.cropping(to: rect) else { return }
        let w = CGFloat(original.width), h = CGFloat(original.height)
        let hm = quad.homography
        quad = CollageQuad(corners: [
            hm.apply(u: rect.minX / w, v: rect.minY / h), hm.apply(u: rect.maxX / w, v: rect.minY / h),
            hm.apply(u: rect.maxX / w, v: rect.maxY / h), hm.apply(u: rect.minX / w, v: rect.maxY / h),
        ])
        let newMask = mask?.cropping(to: rect)
        autoMask = autoMask?.cropping(to: rect)
        autoMaskToken = Self.newToken()
        original = cropped
        originalToken = Self.newToken()
        setMask(newMask)
    }

    /// Solo la imagen mostrada, sin tocar la máscara (vista previa mientras se pinta).
    mutating func setPreview(_ shown: CGImage) {
        cgImage = shown
        image = NSImage(cgImage: shown, size: .zero)
    }

    /// `original` recortada por la máscara (blanco = se ve, negro = borrado).
    static func composite(_ original: CGImage, mask: CGImage) -> CGImage? {
        let w = original.width, h = original.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.clip(to: rect, mask: mask)
        ctx.draw(original, in: rect)
        return ctx.makeImage()
    }

    var name: String {
        title ?? CollageNaming.friendlyName(fileName: sourceURL.lastPathComponent) ?? "Imagen"
    }

    /// ¿Se ve algo de la capa en ese punto de su imagen (u, v de 0 a 1)? Lo transparente —el fondo
    /// quitado, lo borrado con la goma o el margen vacío de una capa— no cuenta al hacer clic.
    func isOpaque(u: CGFloat, v: CGFloat) -> Bool {
        guard u >= 0, u <= 1, v >= 0, v <= 1 else { return false }
        let w = cgImage.width, h = cgImage.height
        guard cgImage.alphaInfo != .none, cgImage.alphaInfo != .noneSkipLast, cgImage.alphaInfo != .noneSkipFirst else { return true }
        let x = min(w - 1, max(0, Int(u * CGFloat(w)))), y = min(h - 1, max(0, Int(v * CGFloat(h))))
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            // Se dibuja solo el píxel pedido (la y del contexto cuenta desde abajo).
            ctx.interpolationQuality = .none
            ctx.draw(cgImage, in: CGRect(x: -CGFloat(x), y: -CGFloat(h - 1 - y), width: CGFloat(w), height: CGFloat(h)))
            return true
        }
        return !drawn || pixel[3] > 12
    }

    static func == (l: CollageLayer, r: CollageLayer) -> Bool {
        l.id == r.id && l.quad == r.quad && l.opacity == r.opacity && l.isVisible == r.isVisible
            && l.cgImage === r.cgImage
    }
}

/// Imagen base del collage (fija el tamaño del lienzo).
struct CollageBase {
    let url: URL
    let cgImage: CGImage
    let image: NSImage
    /// Archivo de la base dentro del proyecto. Cambia con la imagen (así se reescribe al sustituirla)
    /// y sirve también para saber si dos bases son la misma versión.
    let fileName: String
    /// Nombre de esta versión del fondo («Fondo original», «Inpaint – Fondo»…); nil = «Fondo».
    let title: String?
    var size: CGSize { CGSize(width: cgImage.width, height: cgImage.height) }
    var name: String { title ?? "Fondo" }

    init(url: URL, cgImage: CGImage, fileName: String? = nil, title: String? = nil) {
        self.title = title
        self.url = url
        self.cgImage = cgImage
        self.image = NSImage(cgImage: cgImage, size: .zero)
        self.fileName = fileName ?? CollageProjectFile.baseFileName(token: CollageLayer.newToken())
    }
}

/// Una versión anterior del fondo, oculta: la base original tras separar, la de antes de un
/// inpaint o de ampliar el lienzo. Con el ojo vuelve a ser la visible.
struct CollageBaseVersion: Identifiable {
    let id = UUID()
    let base: CollageBase
    /// Dónde queda su esquina superior izquierda en el lienzo actual (≠ 0 si después se amplió).
    var offset: CGPoint = .zero
}

/// Inpaint sobre una capa o sobre el fondo: qué se está pintando.
struct InpaintSession: Equatable {
    enum Target: Equatable { case base, layer(UUID) }
    let id = UUID()
    let target: Target
}

/// Ampliar el lienzo: cuánto se ha arrastrado el marco fuera de la base.
struct ExpandSession: Equatable {
    let id = UUID()
    var insets = CollageExpand.Insets()
}

/// Un objeto detectado (o pintado a mano) en la base mientras se usa «Separar en capas».
struct SplitCandidate: Identifiable, @unchecked Sendable {
    let id = UUID()
    /// Máscara en grises al tamaño de la base (blanco = objeto).
    let mask: CGImage
    /// Copia reducida para saber qué hay bajo el puntero.
    let small: GrayMask
    let area: Int
    /// La máscara teñida, para resaltar el objeto sobre la base.
    let overlay: NSImage
    let isManual: Bool
    var isSelected: Bool
    /// Cómo se llamará su capa (lo que se escribió al buscarlo por texto); nil = «Objeto N».
    var label: String?
    /// Clics con los que SAM 3 lo recortó en «Elegir» (vacío si no salió de un clic). Se guardan
    /// para afinarlo: ⇧-clic añade una zona y ⌥-clic quita otra, con una petición nueva.
    var clicks: [PickPoint] = []
}

/// Estado de «Separar en capas» mientras se eligen los objetos.
struct SplitSession {
    let id = UUID()
    var candidates: [SplitCandidate] = []
    var isDetecting = true
    /// Elegir objetos detectados con un clic, pintar uno a mano o describirlos con texto (fal.ai).
    enum Mode: Hashable { case pick, paint, text }
    var mode: Mode = .pick
    var paints: Bool { mode == .paint }
    /// El último objeto recortado con un clic (al que se suma lo que se marque con ⇧-clic).
    var lastClickedID: UUID?

    var selectedCount: Int { candidates.filter(\.isSelected).count }
    var detectedCount: Int { candidates.filter { !$0.isManual }.count }
}

/// Collage: una foto base y capas encima que se mueven, escalan, estiran, giran y deforman
/// en perspectiva. «Hacer realista» lo aplana y lo envía a FLUX 3 Image para integrarlo.
@MainActor
final class CollageModel: ObservableObject {
    @Published private(set) var base: CollageBase?
    /// Versiones anteriores del fondo (ocultas), de la más antigua a la más reciente.
    @Published private(set) var baseHistory: [CollageBaseVersion] = []
    @Published var layers: [CollageLayer] = []
    @Published var selectedID: UUID?
    @Published var extraPrompt = ""
    @Published var resolution = "2k"
    @Published var count = 1
    @Published var safety = SafetyTolerance.defaultValue
    @Published var sendOriginals = true
    /// «Mantener el fondo»: solo cambian los objetos y su margen; fuera se pega el collage original.
    @Published var keepBackground = true
    @Published private(set) var cuttingOut: Set<UUID> = []
    /// Capas que están esperando su vista girada de fal.ai.
    @Published private(set) var rotatingView: Set<UUID> = []
    /// Cámara y suelo de la foto base, leídos con fal.ai (solo valen para el lienzo en el que se leyeron).
    @Published private var readCamera: RoomCamera?
    /// Zonas de la foto base que son suelo, como máscara para la rejilla (blanco opaco = suelo).
    @Published private(set) var roomFloorMask: CGImage?
    /// Lo mismo, como datos, para saber si una pieza apoya en el suelo.
    private var readFloorMask: RoomFloorMask?
    /// Contorno de lo que se ve en cada capa (u, v de 0 a 1), por capa y versión de su imagen.
    @Published private var contentBoundsCache: [String: CGRect] = [:]
    @Published private(set) var readingRoom = false
    /// Rejilla del suelo y horizonte dibujados sobre el lienzo.
    @Published var showRoomGrid = true
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    let runner = ToolRunner()
    private let settings: SettingsStore

    // Separar en capas
    /// nil = no se está separando.
    @Published var split: SplitSession?
    /// Pincel y polígono para marcar a mano un objeto que no se detecta (los mismos de Borrar).
    let splitMask: MaskToolModel
    /// Se está pidiendo a Borrar la base sin los objetos separados.
    @Published private(set) var cleaningBase = false
    /// Motor de la selección por texto (fal.ai) y lo que se ha escrito.
    @Published var splitEngine: SeparationEngine = .sam3
    @Published var splitPrompt = ""
    /// Capas que se piden a Qwen Image Layered, contando el fondo.
    @Published var qwenLayers = LayerSeparation.defaultQwenLayers
    /// Qué está haciendo la petición a fal.ai; nil = ninguna en marcha.
    @Published private(set) var splitStatus: String?
    private var splitTask: Task<Void, Never>?
    /// La base ya preparada para SAM 3 en «Elegir» (se reutiliza en cada clic de la misma sesión).
    private var pickUpload: (key: String, uri: String, width: Int, height: Int)?
    /// Modo de «Separar en capas» que se usó la última vez (se vuelve a abrir en él).
    private var lastSplitMode: SplitSession.Mode = .pick
    /// Limpieza de la base que ha fallado o se ha cancelado (para reintentarla).
    @Published private(set) var pendingClean: PendingClean?

    struct PendingClean {
        /// Versión de la base (su `fileName`) a la que le falta la limpieza.
        let baseName: String
        /// Máscaras de los objetos separados, al tamaño de la base.
        let masks: [CGImage]
    }

    // Inpaint y ampliar el lienzo
    /// nil = no se está pintando una zona para rellenar.
    @Published var inpaint: InpaintSession?
    /// Pincel y polígono de la zona a rellenar (los mismos de Editar y Borrar).
    let inpaintMask: MaskToolModel
    @Published var inpaintPrompt = ""
    /// Peticiones de inpaint en marcha.
    @Published private(set) var inpaintRunning = 0
    /// nil = no se está ampliando el lienzo.
    @Published var expand: ExpandSession?
    @Published var expandPrompt = ""
    /// Se está pidiendo a Ampliar el lienzo nuevo.
    @Published private(set) var expanding = false

    // Goma
    enum BrushMode: Equatable { case erase, restore }
    /// nil = transformar; si no, la goma o el pincel de recuperar sobre la capa seleccionada.
    @Published var brushMode: BrushMode?
    /// Diámetro del pincel en puntos de pantalla.
    @Published var brushSize: CGFloat = 40
    /// Pincel (trazos a mano) o Lazo (polígono de lados rectos) para la Goma y Recuperar.
    enum BrushShape: Equatable { case brush, lasso }
    @Published var brushShape: BrushShape = .brush
    /// Con el lazo: borrar (o recuperar) lo de dentro o todo lo de fuera.
    @Published var lassoArea: LayerLasso.Area = .inside
    /// Vértices del lazo a medias, en píxeles de la imagen de la capa (y hacia abajo).
    @Published private(set) var lassoPoints: [CGPoint] = []
    @Published private(set) var lassoLayerID: UUID?
    private var stroke: (layerID: UUID, context: CGContext, last: CGPoint?, lastPreview: Date)?

    // Proyecto
    @Published private(set) var projectName = ""
    @Published private(set) var recentProjects: [CollageProjectSummary] = []
    private(set) var projectURL: URL?
    private var projectCreated = Date()
    private var autosave: AnyCancellable?
    private var lastSavedSignature: String?
    /// Archivos de imagen que ya están escritos en la carpeta del proyecto.
    private var savedImages: Set<String> = []
    private var saveChain: Task<Void, Never>?
    /// Lo que se guarda para deshacer: la base y las capas (separar en capas cambia las dos).
    private struct Snapshot {
        var base: CollageBase?
        var baseHistory: [CollageBaseVersion]
        var layers: [CollageLayer]
    }
    private var snapshot: Snapshot { Snapshot(base: base, baseHistory: baseHistory, layers: layers) }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    /// Tamaño máximo de la base y de las capas (en píxeles, lado largo).
    static let maxBaseSide = 3072
    static let maxLayerSide = 2048

    init(settings: SettingsStore) {
        self.settings = settings
        self.splitMask = MaskToolModel(endpoint: .erase, settings: settings)
        self.inpaintMask = MaskToolModel(endpoint: .erase, settings: settings)
        self.safety = SafetyTolerance.clamp(settings.defaultSafety, for: settings.imageModel.endpoint)
        // Autoguardado: un poco después del último cambio.
        autosave = objectWillChange
            .debounce(for: .seconds(1.2), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.saveIfNeeded() }
        reloadRecentProjects()
        model = settings.imageModel
        resolution = settings.imageModel.convertResolution(resolution, forEdit: true)
    }

    var selected: CollageLayer? { layers.first { $0.id == selectedID } }
    var canvasSize: CGSize { base?.size ?? CGSize(width: 1536, height: 1024) }

    // MARK: Cargar

    func setBase(_ url: URL) {
        guard let cg = ImageEncoder.thumbnail(fileURL: url, maxPixelSize: Self.maxBaseSide) else { return }
        let newBase = CollageBase(url: url, cgImage: cg)
        // Lo que estuviera separándose era de la foto anterior. La cámara leída también: si la foto nueva
        // mide lo mismo se daría por buena (con otro tamaño ya deja de valer sola, y vuelve al deshacer).
        cancelTextSplit()
        if let base, base.cgImage.width == cg.width, base.cgImage.height == cg.height { forgetRoomCamera() }
        split = nil
        inpaint = nil
        expand = nil
        // Cambiar de foto base se puede deshacer (la pila guarda también la base).
        if base != nil { pushUndo() }
        // Las versiones anteriores eran de la otra foto.
        baseHistory = []
        // Si ya había capas, se reescalan para que sigan en el mismo sitio relativo.
        if let old = base, old.size.width > 0 {
            let factor = newBase.size.width / old.size.width
            if abs(factor - 1) > 0.001 {
                layers = layers.map { var l = $0; l.quad = l.quad.scaled(by: factor); return l }
            }
        }
        base = newBase
        resolution = Self.suggestedResolution(for: newBase.size, model: model)
    }

    /// Añade imágenes como capas. Si aún no hay base, la primera pasa a ser la base.
    func add(_ urls: [URL]) {
        var pending = urls.filter(ReferenceImage.isSupported)
        guard !pending.isEmpty else { return }
        if base == nil { setBase(pending.removeFirst()) }
        guard !pending.isEmpty else { return }
        pushUndo()
        for (i, url) in pending.enumerated() {
            guard let cg = ImageEncoder.thumbnail(fileURL: url, maxPixelSize: Self.maxLayerSide) else { continue }
            let size = canvasSize
            let w = CGFloat(cg.width), h = CGFloat(cg.height)
            // Cabe en un 35 % del lienzo, centrada (las siguientes, un poco desplazadas).
            let fit = min(size.width * 0.35 / w, size.height * 0.35 / h, 1)
            let shift = CGFloat((layers.count + i) % 6) * size.width * 0.03
            let rect = CGRect(x: (size.width - w * fit) / 2 + shift, y: (size.height - h * fit) / 2 + shift,
                              width: w * fit, height: h * fit)
            // Nombre propio y distinto del de las demás (el del archivo, si dice algo).
            let wanted = CollageNaming.friendlyName(fileName: url.lastPathComponent) ?? "Imagen"
            let layer = CollageLayer(sourceURL: url, original: cg, quad: CollageQuad(rect: rect),
                                     title: uniqueLayerTitle(wanted))
            layers.append(layer)
            selectedID = layer.id
        }
    }

    /// Collage nuevo y vacío (el anterior queda guardado en «Collages guardados»).
    func reset(save: Bool = true) {
        // Tras mandarlo a la Papelera no se guarda: volvería a aparecer.
        if save { flushSave() }
        cancelTextSplit()
        forgetRoomCamera()
        base = nil
        baseHistory = []
        layers = []
        selectedID = nil
        extraPrompt = ""
        // Lo escrito para separar, rellenar o ampliar era del collage anterior.
        splitPrompt = ""
        inpaintPrompt = ""
        expandPrompt = ""
        brushMode = nil
        split = nil
        inpaint = nil
        expand = nil
        pendingClean = nil
        undoStack = []
        redoStack = []
        updateUndoFlags()
        projectURL = nil
        projectName = ""
        projectCreated = Date()
    }

    static func suggestedResolution(for size: CGSize, model: ImageModel = .flux3) -> String {
        model.suggestedEditResolution(width: size.width, height: size.height)
    }

    /// Modelo de imagen elegido (lo fija AppState).
    @Published private(set) var model: ImageModel = .default

    /// Reajusta las opciones al cambiar de modelo.
    func adapt(to newModel: ImageModel) {
        guard newModel != model else { return }
        model = newModel
        if let base {
            resolution = Self.suggestedResolution(for: base.size, model: newModel)
        } else {
            resolution = newModel.convertResolution(resolution, forEdit: true)
        }
        safety = SafetyTolerance.clamp(safety, for: newModel.endpoint)
        // Al volver a FLUX, separar vuelve a su motor (el de Nano Banana se eligió solo al abrir con ese modelo).
        if !newModel.isGoogle, splitEngine.isGoogle { splitEngine = .sam3 }
    }

    // MARK: Capas

    func update(_ id: UUID, _ change: (inout CollageLayer) -> Void) {
        guard let i = layers.firstIndex(where: { $0.id == id }) else { return }
        change(&layers[i])
    }

    /// Para cambios de un solo paso (botones): guarda el estado para deshacer y aplica.
    func edit(_ id: UUID, _ change: (inout CollageLayer) -> Void) {
        pushUndo()
        update(id, change)
    }

    func remove(_ id: UUID) {
        pushUndo()
        layers.removeAll { $0.id == id }
        if selectedID == id { selectedID = layers.last?.id }
    }

    func duplicate(_ id: UUID) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        pushUndo()
        let layer = layers[index]
        let copy = CollageLayer(sourceURL: layer.sourceURL, original: layer.original, mask: layer.mask,
                                quad: layer.quad.translated(by: CGVector(dx: canvasSize.width * 0.03, dy: canvasSize.width * 0.03)),
                                opacity: layer.opacity, isVisible: true, isCutOut: layer.isCutOut,
                                autoMask: layer.autoMask, maskEdge: layer.maskEdge, maskFeather: layer.maskFeather,
                                title: uniqueLayerTitle(layer.name + " copia"), isFromBase: layer.isFromBase)
        layers.insert(copy, at: index + 1)
        selectedID = copy.id
    }

    /// Sube (+1, hacia delante) o baja (-1, hacia atrás) una capa.
    func move(_ id: UUID, by step: Int) {
        guard let i = layers.firstIndex(where: { $0.id == id }) else { return }
        let j = i + step
        guard layers.indices.contains(j) else { return }
        pushUndo()
        layers.swapAt(i, j)
    }

    /// Lleva una capa delante de todas o detrás de todas (justo encima del fondo).
    func moveToEdge(_ id: UUID, front: Bool) {
        guard let i = layers.firstIndex(where: { $0.id == id }) else { return }
        let target = front ? layers.count - 1 : 0
        guard i != target else { return }
        pushUndo()
        let layer = layers.remove(at: i)
        layers.insert(layer, at: target)
    }

    /// Quita giros, estiramientos y perspectiva, manteniendo el centro y el ancho aproximado.
    func resetTransform(_ id: UUID) {
        guard let layer = layers.first(where: { $0.id == id }) else { return }
        let rect = Self.uprightRect(for: layer.cgImage, width: layer.quad.approximateSize.width, center: layer.quad.center)
        edit(id) { $0.quad = CollageQuad(rect: rect) }
    }

    private static func uprightRect(for image: CGImage, width: CGFloat, center c: CGPoint) -> CGRect {
        let aspect = CGFloat(image.height) / CGFloat(max(image.width, 1))
        return CGRect(x: c.x - width / 2, y: c.y - width * aspect / 2, width: width, height: width * aspect)
    }

    /// Capa más alta (visible) bajo un punto del lienzo. Primero la que de verdad se ve ahí: una
    /// capa con mucho margen transparente no tapa el clic a las que tiene debajo. Si en ese punto
    /// no hay nada pintado, vale la caja.
    func layer(at point: CGPoint) -> CollageLayer? {
        let under = layers.filter { $0.isVisible && $0.quad.contains(point) }
        let painted = under.last { layer in
            guard let uv = layer.quad.homography.invert(point) else { return false }
            return layer.isOpaque(u: uv.x, v: uv.y)
        }
        return painted ?? under.last
    }

    /// Un nombre que no repite el de otra capa («Butaca», «Butaca 2»…).
    func uniqueLayerTitle(_ wanted: String, ignoring id: UUID? = nil) -> String {
        CollageNaming.unique(wanted, existing: layers.filter { $0.id != id }.map(\.name))
    }

    /// Cambia el nombre de una capa (doble clic en el panel). Vacío = no cambia.
    fileprivate static let sam3EmptyTitle = "SAM 3 no ha encontrado nada"

    func renameLayer(_ id: UUID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let layer = layers.first(where: { $0.id == id }), layer.name != clean else { return }
        let title = uniqueLayerTitle(String(clean.prefix(60)), ignoring: id)
        edit(id) { $0.title = title }
    }

    /// Las capas sacadas de la foto base entran justo encima del fondo, por debajo de todo lo
    /// demás: son trozos de la foto, así que lo que se haya colocado encima sigue viéndose encima.
    fileprivate func insertBaseLayers(_ newLayers: [CollageLayer]) {
        layers.insert(contentsOf: newLayers, at: 0)
    }

    /// Nombre para una versión del fondo que no repite el de otra («Fondo sin objetos 2»…).
    fileprivate func uniqueBaseTitle(_ wanted: String) -> String {
        CollageNaming.unique(wanted, existing: baseHistory.map(\.base.name) + [base?.name].compactMap { $0 })
    }

    // MARK: Quitar fondo

    /// Detecta el objeto principal con el recorte de sujetos de macOS (Vision), sin gastar créditos.
    /// No destruye nada: el fondo se oculta con una máscara, así se puede ajustar el borde,
    /// recuperar con el pincel lo que sobraba o quitar el recorte.
    func removeBackground(_ id: UUID, state: AppState) {
        guard let layer = layers.first(where: { $0.id == id }), !cuttingOut.contains(id) else { return }
        cuttingOut.insert(id)
        let source = layer.original
        let edge = layer.maskEdge, feather = layer.maskFeather
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (CGImage, CGImage?)? in
                guard let raw = Self.subjectMask(source) else { return nil }
                return (raw, Self.adjustMask(raw, edge: edge, feather: feather))
            }.value
            cuttingOut.remove(id)
            guard let (raw, effective) = result else {
                state.alert = AppAlert(
                    title: "No se ha podido quitar el fondo",
                    message: "No se ha encontrado un objeto claro en «\(layer.name)». Funciona mejor con un objeto bien definido sobre un fondo distinto. Puedes borrar el fondo a mano con la Goma (E)."
                )
                return
            }
            edit(id) { $0.setAutoMask(raw, edge: edge, feather: feather, effective: effective) }
        }
    }

    /// Ajusta el borde del recorte automático: `edge` > 0 agranda, < 0 encoge; `feather` lo suaviza.
    /// Rehace la máscara desde el recorte automático (los retoques con la goma se pierden).
    func adjustCutout(_ id: UUID, edge: Double, feather: Double) {
        guard let layer = layers.first(where: { $0.id == id }), let raw = layer.autoMask else { return }
        let effective = Self.adjustMask(raw, edge: edge, feather: feather)
        edit(id) { $0.setAutoMask(raw, edge: edge, feather: feather, effective: effective) }
    }

    /// Quita el recorte y la goma: vuelve a verse la foto entera de la capa.
    func removeCutout(_ id: UUID) {
        edit(id) { $0.setAutoMask(nil, edge: 0, feather: 1, effective: nil) }
    }

    /// Vuelve a cargar la foto original del archivo (para capas recortadas con versiones anteriores).
    func restoreOriginalPhoto(_ id: UUID, state: AppState) {
        guard let layer = layers.first(where: { $0.id == id }) else { return }
        guard let cg = ImageEncoder.thumbnail(fileURL: layer.sourceURL, maxPixelSize: Self.maxLayerSide) else {
            state.alert = AppAlert(title: "No se encuentra la foto original",
                                   message: "El archivo de «\(layer.name)» ya no está donde estaba.")
            return
        }
        // Misma escala en pantalla y mismo centro.
        let scale = layer.quad.approximateSize.width / CGFloat(max(layer.original.width, 1))
        let rect = Self.uprightRect(for: cg, width: CGFloat(cg.width) * scale, center: layer.quad.center)
        edit(id) {
            $0.setOriginal(cg)
            $0.quad = CollageQuad(rect: rect)
        }
    }

    // MARK: Girar vista (fal.ai)

    /// Lo que costará girar la vista de esa capa, en dólares.
    func rotateViewCost(_ id: UUID) -> Double? {
        guard let layer = layers.first(where: { $0.id == id }) else { return nil }
        return ViewRotation.cost(width: layer.original.width, height: layer.original.height)
    }

    /// Pide a fal.ai la misma pieza vista desde otro ángulo y la pone en la capa, en el mismo sitio
    /// y a la misma escala. Si la capa estaba recortada, se vuelve a quitar el fondo. Se deshace
    /// con ⌘Z; «Recuperar todo lo borrado» no vuelve a la foto anterior.
    func rotateView(_ id: UUID, side: ViewRotation.Side, verticalDegrees: Double, state: AppState) {
        guard let layer = layers.first(where: { $0.id == id }), !rotatingView.contains(id) else { return }
        // La clave se lee del Llavero fuera del hilo principal (la primera vez macOS pregunta).
        guard settings.keyLoaded(.fal) else {
            settings.loadKey(.fal) { [weak self] in self?.rotateView(id, side: side, verticalDegrees: verticalDegrees, state: state) }
            return
        }
        let client: FalClient
        do {
            client = try settings.makeFalClient()
        } catch {
            state.alert = AppAlert(title: "Falta la API key de fal.ai", message: error.localizedDescription, opensSettings: true)
            return
        }
        let source = layer.original
        let wasCutOut = layer.isCutOut
        let name = layer.name
        rotatingView.insert(id)
        Task {
            defer { rotatingView.remove(id) }
            do {
                let uri = try await Task.detached(priority: .userInitiated) {
                    try Self.falImageURI(Self.flattenedOnWhite(source))
                }.value
                let response = try await client.run(
                    .qwenMultipleAngles, body: MultipleAnglesRequest(imageURL: uri, side: side, verticalDegrees: verticalDegrees),
                    as: MultipleAnglesResponse.self
                )
                // La petición ya está hecha (y cobrada), se use o no.
                state.addFalSpend(ViewRotation.cost(width: source.width, height: source.height))
                guard let first = response.images.first, let url = URL(string: first.url) else { throw FalError.noResult }
                let data = try await client.download(url)
                guard let turned = Self.decodeImage(data) else { throw FalError.noResult }
                guard let current = layers.first(where: { $0.id == id }) else { return }
                // Misma escala en pantalla y mismo centro.
                let scale = current.quad.approximateSize.width / CGFloat(max(current.original.width, 1))
                let rect = Self.uprightRect(for: turned, width: CGFloat(turned.width) * scale, center: current.quad.center)
                edit(id) {
                    $0.setOriginal(turned)
                    $0.quad = CollageQuad(rect: rect)
                }
                if wasCutOut { removeBackground(id, state: state) }
            } catch is CancellationError {
            } catch {
                var needsKey = false
                if let falError = error as? FalError, case .http(let status, _) = falError {
                    needsKey = status == 401 || status == 403
                }
                state.alert = AppAlert(title: "No se ha podido girar la vista de «\(name)»",
                                       message: error.localizedDescription, opensSettings: needsKey)
            }
        }
    }

    // MARK: Cámara de la habitación (fal.ai)

    /// La cámara leída, si sigue valiendo para el lienzo actual (al cambiar o ampliar la foto base deja de valer).
    var roomCamera: RoomCamera? {
        guard let camera = readCamera, let base,
              Int(camera.imageWidth) == base.cgImage.width, Int(camera.imageHeight) == base.cgImage.height else { return nil }
        return camera
    }

    /// Lo que costará leer la cámara de la foto base, en dólares.
    var readRoomCost: Double? {
        guard let base else { return nil }
        let side = CGFloat(max(base.cgImage.width, base.cgImage.height))
        let scale = min(1, RoomReading.uploadSide / max(side, 1))
        return RoomReading.cost(width: Int(CGFloat(base.cgImage.width) * scale), height: Int(CGFloat(base.cgImage.height) * scale))
    }

    func forgetRoomCamera() {
        readCamera = nil
        roomFloorMask = nil
        readFloorMask = nil
    }

    /// Pide a fal.ai (MoGe-3) la geometría de la foto base y busca en ella el suelo: de ahí salen
    /// la altura y la inclinación de la cámara, el horizonte y la escala en metros.
    func readRoomCamera(state: AppState) {
        guard let base, !readingRoom else { return }
        guard settings.keyLoaded(.fal) else {
            settings.loadKey(.fal) { [weak self] in self?.readRoomCamera(state: state) }
            return
        }
        let client: FalClient
        do {
            client = try settings.makeFalClient()
        } catch {
            state.alert = AppAlert(title: "Falta la API key de fal.ai", message: error.localizedDescription, opensSettings: true)
            return
        }
        let image = base.cgImage
        let fileName = base.fileName
        let cost = readRoomCost ?? 0
        readingRoom = true
        Task {
            defer { readingRoom = false }
            do {
                // MoGe-3 rechaza fotos de más de 2048 px por lado (comprobado el 6-12-2026). La cámara
                // se calcula igual con la foto reducida: sus focales vienen normalizadas.
                let uri = try await Task.detached(priority: .userInitiated) {
                    try Self.falImageURI(Self.scaledDown(Self.flattenedOnWhite(image), maxSide: RoomReading.uploadSide))
                }.value
                let response = try await client.run(.moge3, body: MoGeRequest(imageURL: uri), as: MoGeResponse.self)
                // La petición ya está hecha (y cobrada), se use o no.
                state.addFalSpend(cost)
                guard let cloud = response.pointCloud, let url = URL(string: cloud.url),
                      let focalX = response.focalX, let focalY = response.focalY else { throw FalError.noResult }
                let data = try await client.download(url)
                let width = Double(image.width), height = Double(image.height)
                let found = try await Task.detached(priority: .userInitiated) { () -> (RoomCamera, CGImage?, RoomFloorMask)? in
                    let points = try PLYPointCloud.positions(from: data, maxPoints: 1_500_000)
                    guard let camera = RoomCamera.fit(points: points, focalX: focalX, focalY: focalY,
                                                      imageWidth: width, imageHeight: height) else { return nil }
                    let mask = camera.floorMask(points: points)
                    return (camera, Self.floorMaskImage(mask), mask)
                }.value
                let camera = found?.0
                // Si mientras tanto se ha cambiado la foto base, el resultado ya no vale.
                guard self.base?.fileName == fileName else { return }
                guard let camera else {
                    state.alert = AppAlert(
                        title: "No se ha encontrado el suelo",
                        message: "La foto no deja ver un suelo claro en su parte baja, así que no se puede saber dónde apoyan los muebles. Funciona mejor con fotos donde se vea una zona de suelo despejada."
                    )
                    return
                }
                readCamera = camera
                roomFloorMask = found?.1
                readFloorMask = found?.2
                showRoomGrid = true
            } catch is CancellationError {
            } catch {
                var needsKey = false
                if let falError = error as? FalError, case .http(let status, _) = falError {
                    needsKey = status == 401 || status == 403
                }
                state.alert = AppAlert(title: "No se ha podido leer la cámara de la habitación",
                                       message: error.localizedDescription, opensSettings: needsKey)
            }
        }
    }

    /// Dónde apoya la capa en el suelo: el centro del borde inferior de lo que se ve de ella
    /// (sin el margen transparente o el fondo blanco de la foto), en píxeles del lienzo.
    func floorContact(_ layer: CollageLayer) -> CGPoint {
        let bounds = contentBounds(layer)
        return layer.quad.homography.apply(u: bounds.midX, v: bounds.maxY)
    }

    /// Ancho en el lienzo del borde inferior de lo que se ve de la capa.
    private func contentWidth(_ layer: CollageLayer) -> CGFloat {
        let bounds = contentBounds(layer)
        let h = layer.quad.homography
        let left = h.apply(u: bounds.minX, v: bounds.maxY), right = h.apply(u: bounds.maxX, v: bounds.maxY)
        return hypot(right.x - left.x, right.y - left.y)
    }

    private func contentKey(_ layer: CollageLayer) -> String {
        "\(layer.id.uuidString)-\(layer.originalToken)-\(layer.maskToken)"
    }

    /// Lo que se ve de la capa (u, v de 0 a 1). Mientras no se ha calculado, la imagen entera.
    func contentBounds(_ layer: CollageLayer) -> CGRect {
        contentBoundsCache[contentKey(layer)] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    /// Calcula (fuera del hilo principal) el contorno de lo que se ve en la capa: lo opaco si tiene
    /// transparencia, o el objeto que detecta macOS si es una foto con fondo (p. ej. blanco).
    func measureContent(_ id: UUID) {
        guard let layer = layers.first(where: { $0.id == id }) else { return }
        let key = contentKey(layer)
        guard contentBoundsCache[key] == nil else { return }
        let shown = layer.cgImage
        Task {
            let bounds = await Task.detached(priority: .userInitiated) { () -> CGRect? in
                let w = CGFloat(shown.width), h = CGFloat(shown.height)
                guard w > 0, h > 0 else { return nil }
                let pixels = Self.alphaBounds(shown)
                    ?? Self.subjectMask(shown).flatMap { Self.visibleBounds($0) }
                guard let pixels, pixels.width >= 2, pixels.height >= 2 else { return nil }
                return CGRect(x: pixels.minX / w, y: pixels.minY / h, width: pixels.width / w, height: pixels.height / h)
            }.value
            contentBoundsCache[key] = bounds ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        }
    }

    /// Corrige a mano la altura de la cámara (si se sabe, o para cuadrar una medida conocida):
    /// cambia la escala y los tamaños reales, no los ángulos.
    func calibrateCameraHeight(_ meters: Double) {
        guard let camera = readCamera, meters > 0 else { return }
        readCamera = camera.withHeight(meters)
    }

    /// ¿Apoya la capa en el suelo? Sin máscara (no se pudo calcular) se da por bueno. Las piezas de
    /// pared (cuadros, manillas…) o puestas encima de un mueble de la foto no lo están.
    func isOnFloor(_ layer: CollageLayer) -> Bool {
        guard let camera = roomCamera else { return false }
        guard let mask = readFloorMask else { return true }
        let contact = floorContact(layer)
        return mask.isNearFloor(x: Double(contact.x), y: Double(contact.y),
                                imageWidth: camera.imageWidth, imageHeight: camera.imageHeight)
    }

    /// Grados «desde arriba» con los que se ve algo apoyado donde está la capa, y su distancia en metros.
    func roomPlacement(_ id: UUID) -> (elevation: Double, distance: Double)? {
        guard let camera = roomCamera, let layer = layers.first(where: { $0.id == id }), isOnFloor(layer) else { return nil }
        let contact = floorContact(layer)
        guard let elevation = camera.viewElevation(at: contact), let distance = camera.distance(at: contact) else { return nil }
        return (elevation, distance)
    }

    /// Ancho real (en centímetros) de lo que se ve de la capa según dónde apoya; nil sin cámara o fuera del suelo.
    func realWidth(_ id: UUID) -> Double? {
        guard let camera = roomCamera, let layer = layers.first(where: { $0.id == id }), isOnFloor(layer),
              let scale = camera.pixelsPerMeter(at: floorContact(layer)), scale > 0 else { return nil }
        return Double(contentWidth(layer)) / scale * 100
    }

    /// Cambia el tamaño de la capa para que mida `centimeters` de ancho donde apoya, sin mover su apoyo.
    func setRealWidth(_ id: UUID, centimeters: Double) {
        guard centimeters > 0, let current = realWidth(id), current > 0,
              let layer = layers.first(where: { $0.id == id }) else { return }
        let factor = CGFloat(centimeters / current)
        guard factor.isFinite, factor > 0.01, factor < 100 else { return }
        let anchor = floorContact(layer)
        edit(id) {
            $0.quad = CollageQuad(corners: $0.quad.corners.map {
                CGPoint(x: anchor.x + ($0.x - anchor.x) * factor, y: anchor.y + ($0.y - anchor.y) * factor)
            })
        }
    }

    /// La imagen reducida para que su lado largo no pase de `maxSide` (igual si ya cabe).
    nonisolated static func scaledDown(_ image: CGImage, maxSide: CGFloat) -> CGImage {
        let side = CGFloat(max(image.width, image.height))
        guard side > maxSide, maxSide > 0 else { return image }
        let scale = maxSide / side
        let w = max(1, Int((CGFloat(image.width) * scale).rounded())), h = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    /// La máscara del suelo como imagen: blanco opaco donde hay suelo, transparente donde no.
    nonisolated static func floorMaskImage(_ mask: RoomFloorMask) -> CGImage? {
        var rgba = [UInt8](repeating: 0, count: mask.width * mask.height * 4)
        for (i, value) in mask.values.enumerated() {
            rgba[i * 4] = value; rgba[i * 4 + 1] = value; rgba[i * 4 + 2] = value; rgba[i * 4 + 3] = value
        }
        return rgba.withUnsafeMutableBytes { buffer -> CGImage? in
            guard let ctx = CGContext(data: buffer.baseAddress, width: mask.width, height: mask.height, bitsPerComponent: 8,
                                      bytesPerRow: mask.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
    }

    /// La imagen sobre blanco, sin transparencia (el modelo de giro espera una foto de producto).
    nonisolated static func flattenedOnWhite(_ image: CGImage) -> CGImage {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: break
        }
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        return ctx.makeImage() ?? image
    }

    /// Ajusta la caja de la capa a lo que se ve (con un pequeño margen), sin moverla.
    func fitBoxToContent(_ id: UUID) {
        guard let layer = layers.first(where: { $0.id == id }), let mask = layer.mask,
              let bounds = Self.visibleBounds(mask) else { return }
        let w = CGFloat(mask.width), h = CGFloat(mask.height)
        let margin = max(w, h) * 0.02
        let rect = bounds.insetBy(dx: -margin, dy: -margin)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        guard rect.width >= 4, rect.height >= 4, rect.size != CGSize(width: w, height: h) else { return }
        edit(id) { $0.crop(to: rect) }
    }

    /// Máscara del sujeto al tamaño de la imagen (gris: blanco = objeto).
    nonisolated static func subjectMask(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        do {
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
            let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
            return maskImage(buffer, width: image.width, height: image.height, context: CIContext())
        } catch {
            return nil
        }
    }

    /// Una máscara por cada objeto que detecta Vision (gris, al tamaño de la imagen), para
    /// «Separar en capas». Vacío si no encuentra ninguno.
    nonisolated static func instanceMasks(_ image: CGImage, limit: Int = 24) -> [CGImage] {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        do {
            try handler.perform([request])
            guard let observation = request.results?.first else { return [] }
            let context = CIContext()
            var masks: [CGImage] = []
            for instance in observation.allInstances.prefix(limit) {
                guard let buffer = try? observation.generateScaledMaskForImage(forInstances: IndexSet(integer: instance), from: handler),
                      let mask = maskImage(buffer, width: image.width, height: image.height, context: context) else { continue }
                masks.append(mask)
            }
            return masks
        } catch {
            return []
        }
    }

    /// Pasa la máscara de Vision a una imagen gris del tamaño pedido.
    nonisolated private static func maskImage(_ buffer: CVPixelBuffer, width: Int, height: Int, context: CIContext) -> CGImage? {
        var ci = CIImage(cvPixelBuffer: buffer)
        // Por si la máscara no sale exactamente al tamaño de la imagen.
        let sx = CGFloat(width) / ci.extent.width, sy = CGFloat(height) / ci.extent.height
        if abs(sx - 1) > 0.001 || abs(sy - 1) > 0.001 {
            ci = ci.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        }
        let extent = CGRect(x: 0, y: 0, width: width, height: height)
        return context.createCGImage(ci.cropped(to: extent), from: extent, format: .L8,
                                     colorSpace: CGColorSpaceCreateDeviceGray())
    }

    /// Agranda o encoge el borde (en píxeles) y lo suaviza.
    nonisolated static func adjustMask(_ raw: CGImage, edge: Double, feather: Double) -> CGImage? {
        var ci = CIImage(cgImage: raw)
        let extent = ci.extent
        if edge > 0.4 {
            ci = ci.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: edge])
        } else if edge < -0.4 {
            ci = ci.applyingFilter("CIMorphologyMinimum", parameters: [kCIInputRadiusKey: -edge])
        }
        if feather > 0.3 {
            ci = ci.clampedToExtent().applyingGaussianBlur(sigma: feather)
        }
        return CIContext().createCGImage(ci.cropped(to: extent), from: extent, format: .L8,
                                         colorSpace: CGColorSpaceCreateDeviceGray())
    }

    /// Rectángulo (en píxeles, con el origen arriba) de lo que se ve en una máscara.
    nonisolated static func visibleBounds(_ mask: CGImage) -> CGRect? {
        let w = mask.width, h = mask.height
        var bytes = [UInt8](repeating: 0, count: w * h)
        let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = y * w
            for x in 0..<w where bytes[row + x] > 16 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // El búfer de un contexto de mapa de bits empieza por la fila de arriba.
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    // MARK: Deshacer

    func pushUndo() {
        undoStack.append(snapshot)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack = []
        updateUndoFlags()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(snapshot)
        restore(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(snapshot)
        restore(next)
    }

    private func restore(_ snapshot: Snapshot) {
        // La base solo se toca si es otra versión (así no se repinta el lienzo en cada ⌘Z).
        if snapshot.base?.fileName != base?.fileName { base = snapshot.base }
        baseHistory = snapshot.baseHistory
        layers = snapshot.layers
        if let id = selectedID, !layers.contains(where: { $0.id == id }) { selectedID = nil }
        updateUndoFlags()
    }

    private func updateUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    // MARK: Aplanar

    /// Lo necesario para aplanar, para poder hacerlo fuera del hilo principal.
    struct FlattenSnapshot: @unchecked Sendable {
        let base: CGImage
        let layers: [(image: CGImage, quad: CollageQuad, opacity: Double)]
    }

    func flattenSnapshot() -> FlattenSnapshot? {
        guard let base else { return nil }
        return FlattenSnapshot(base: base.cgImage, layers: layers.filter { $0.isVisible && $0.opacity > 0 }
            .map { ($0.cgImage, $0.quad, $0.opacity) })
    }

    /// Junta base y capas visibles en una sola imagen del tamaño de la base.
    func flatten() -> CGImage? {
        flattenSnapshot().flatMap { Self.flatten($0) }
    }

    nonisolated static func flatten(_ snapshot: FlattenSnapshot) -> CGImage? {
        let height = CGFloat(snapshot.base.height)
        var result = CIImage(cgImage: snapshot.base)
        let extent = result.extent
        for layer in snapshot.layers {
            // Core Image cuenta la y desde abajo.
            func v(_ p: CGPoint) -> CIVector { CIVector(x: p.x, y: height - p.y) }
            guard let filter = CIFilter(name: "CIPerspectiveTransform") else { continue }
            filter.setValue(CIImage(cgImage: layer.image), forKey: kCIInputImageKey)
            filter.setValue(v(layer.quad.topLeft), forKey: "inputTopLeft")
            filter.setValue(v(layer.quad.topRight), forKey: "inputTopRight")
            filter.setValue(v(layer.quad.bottomRight), forKey: "inputBottomRight")
            filter.setValue(v(layer.quad.bottomLeft), forKey: "inputBottomLeft")
            guard var warped = filter.outputImage else { continue }
            if layer.opacity < 1 {
                warped = warped.applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(layer.opacity)),
                ])
            }
            result = warped.composited(over: result)
        }
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CIContext(options: [.workingColorSpace: sRGB])
        return context.createCGImage(result.cropped(to: extent), from: extent, format: .RGBA8, colorSpace: sRGB)
    }

    /// Guarda el collage aplanado en «<carpeta de salida>/Collages» y devuelve su archivo.
    func saveFlattened(_ flattened: CGImage? = nil) throws -> URL {
        guard let image = flattened ?? flatten() else { throw ImageEncoder.EncodeError.unreadable }
        let folder = settings.outputFolder.appendingPathComponent("Collages", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        let url = folder.appendingPathComponent("collage_\(formatter.string(from: Date())).png")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw ImageEncoder.EncodeError.unreadable
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImageEncoder.EncodeError.unreadable }
        return url
    }

    // MARK: Hacer realista

    var canGenerate: Bool { base != nil && layers.contains(where: \.isVisible) && cuttingOut.isEmpty }

    /// Qué falta para poder enviar el collage (nil = se puede).
    var sendBlocker: String? {
        if base == nil { return "Elige primero una foto de base" }
        if layers.isEmpty { return "Añade al menos un objeto encima de la base" }
        if !layers.contains(where: \.isVisible) { return "Todas las capas están ocultas: muestra alguna" }
        if !cuttingOut.isEmpty { return "Espera a que termine el recorte" }
        return nil
    }

    func generate(state: AppState) {
        guard canGenerate else { return }
        let collageURL: URL
        let flattened = flatten()
        do {
            collageURL = try saveFlattened(flattened)
        } catch {
            state.alert = AppAlert(title: "No se ha podido preparar el collage", message: error.localizedDescription)
            return
        }
        // Fotos originales de los objetos (sin repetir y como mucho las que admite FLUX).
        var originals: [URL] = []
        if sendOriginals {
            // Las capas separadas de la base no tienen foto propia: su origen es la base, que ya va
            // dentro del collage. Enviarla otra vez sería duplicarla (y con los objetos en su sitio antiguo).
            for layer in layers where layer.isVisible && !layer.isFromBase && !originals.contains(layer.sourceURL) {
                originals.append(layer.sourceURL)
            }
            // Con máscara (Mantener el fondo en FLUX 3.1), BFL admite una imagen menos.
            let limit = model.isGoogle ? model.maxReferences
                : (keepBackground && model.supportsMask ? ImageModel.maxReferenceImagesWithMask : ImageModel.maxReferenceImages)
            originals = Array(originals.prefix(limit - 1))
        }
        let refs = originals
        let prompt = CollagePrompt.build(extra: extraPrompt, referenceCount: refs.count)
        let note = extraPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = note.isEmpty ? "Collage realista (\(layers.filter(\.isVisible).count) objetos)" : "Collage realista: \(note)"
        let model = model
        // Mantener el fondo: solo se repintan los objetos y su margen (máscara en FLUX 3.1) y del
        // resultado se pega solo esa zona sobre el collage, que conserva así el punto de vista.
        let keep = keepBackground ? flattened : nil
        let quads = layers.filter { $0.isVisible && $0.opacity > 0 }.map(\.quad)
        let sendResolution = keep.map { model.suggestedEditResolution(width: Double($0.width), height: Double($0.height)) } ?? resolution
        let options = FluxImageOptions(aspectRatio: model.editAspectRatio, resolution: sendResolution,
                                       safetyTolerance: safety, grounding: .off,
                                       outputFormat: settings.imageOutputFormat)
        var transform: AppState.JobTransform?
        if let keep {
            transform = { (generated: Data) async throws -> (data: Data, mimeType: String) in
                try await Task.detached(priority: .userInitiated) { () throws -> (data: Data, mimeType: String) in
                    guard let result = Self.decodeImage(generated) else { throw MaskFill.FillError.unreadableResult }
                    guard let pasted = CollageKeepBackground.paste(collage: keep, generated: result, quads: quads),
                          let encoded = MaskFill.encode(pasted, format: .png) else { throw MaskFill.FillError.compositeFailed }
                    return encoded
                }.value
            }
        }
        let collageWidth = flattened?.width ?? 0
        let keepOn = keep != nil
        for _ in 0..<max(1, min(4, count)) {
            runner.run(
                state: state, endpoint: model.endpoint, modelName: "Collage", prompt: summary,
                referenceCount: refs.count, source: collageURL, transform: transform,
                onDone: { url in
                    // Aviso «Listo · Ver» aunque sigas en el collage.
                    if state.tool == .collage { state.readyNotice = ReadyNotice(url: url, label: "Collage realista") }
                }
            ) {
                let (images, mask) = try await Task.detached(priority: .userInitiated) { () -> ([String], String?) in
                    // Con máscara, Nano Banana 3 no acepta imágenes de más de 2K.
                    let maxDimension = keepOn && model.supportsMask ? model.maxMaskedImageDimension : ImageEncoder.defaultMaxDimension
                    let collage = try ImageEncoder.encode(fileURL: collageURL, maxDimension: maxDimension)
                    var list = [collage.base64]
                    for url in refs {
                        if let encoded = try? ImageEncoder.encode(fileURL: url) { list.append(encoded.base64) }
                    }
                    var mask: String?
                    if keepOn, model.supportsMask {
                        // La máscara, al tamaño exacto de la imagen que se envía.
                        guard let data = CollageKeepBackground.maskPNG(quads: quads, collageWidth: collageWidth,
                                                                       sentWidth: collage.pixelWidth,
                                                                       sentHeight: collage.pixelHeight)
                        else { throw MaskToolModel.MaskError() }
                        mask = data.base64EncodedString()
                    }
                    return (list, mask)
                }.value
                return model.request(prompt: prompt, images: images, options: options, mask: mask)
            }
        }
    }
}

// MARK: - Separar en capas

/// Lo que se calcula al preparar la limpieza de la base y hace falta al recibir el resultado.
@MainActor
private final class CleanBaseContext {
    var union: GrayMask?
    var sentWidth = 0
}

extension CollageModel {
    struct SplitError: LocalizedError {
        var errorDescription: String? { "No se ha podido preparar la máscara de los objetos separados." }
    }

    var canSplit: Bool { base != nil && !cleaningBase && !expanding && inpaint == nil && expand == nil }

    /// Hay una limpieza de la base pendiente (falló o se canceló) para la base actual.
    var canRetryClean: Bool {
        guard !cleaningBase, let pendingClean, let base else { return false }
        return pendingClean.baseName == base.fileName
    }

    /// Entra en «Separar en capas»: detecta los objetos de la base (Vision, gratis y sin internet)
    /// y los deja resaltados para elegirlos con un clic.
    func beginSplit(nanoBanana: Bool = false) {
        guard let base, split == nil, canSplit else { return }
        brushMode = nil
        selectedID = nil
        splitMask.clearMask()
        splitMask.shape = .brush
        var session = SplitSession()
        if nanoBanana || (model.isGoogle && settings.hasGoogleKey) {
            // Con Nano Banana elegido, se abre directamente en su separación automática.
            splitEngine = .nanoBanana
            session.mode = .text
        } else {
            // Con FLUX, el motor de Nano Banana solo se queda si se eligió a mano y hay clave de Google.
            if splitEngine.isGoogle, !settings.hasGoogleKey { splitEngine = .sam3 }
            // Se abre en el modo que se usó la última vez (el de texto, solo si sigue habiendo clave).
            session.mode = lastSplitMode == .text && !hasSplitEngineKey ? .pick : lastSplitMode
        }
        split = session
        let image = base.cgImage
        let sessionID = session.id
        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> [SplitCandidate] in
                Self.instanceMasks(image).compactMap { Self.makeCandidate(mask: $0, isManual: false, isSelected: false) }
            }.value
            guard split?.id == sessionID else { return }
            split?.candidates.insert(contentsOf: found, at: 0)
            split?.isDetecting = false
            // Sin nada detectado (pasa con muebles dentro de una estancia): con la clave de fal.ai se
            // sigue en «Elegir», donde un clic recorta el objeto con SAM 3; sin ella, a pintar.
            if found.isEmpty, split?.mode == .pick, !settings.hasFalKey { split?.mode = .paint }
        }
    }

    func cancelSplit() {
        cancelTextSplit()
        rememberSplitMode()
        split = nil
        splitMask.clearMask()
    }

    fileprivate func rememberSplitMode() {
        if let mode = split?.mode { lastSplitMode = mode }
    }

    /// Objeto que hay bajo un punto de la base (normalizado 0–1), si lo hay.
    func splitCandidate(u: Double, v: Double) -> UUID? {
        guard let candidates = split?.candidates,
              let index = CollageSplit.hitIndex(u: u, v: v, masks: candidates.map(\.small), areas: candidates.map(\.area))
        else { return nil }
        return candidates[index].id
    }

    func toggleSplitCandidate(_ id: UUID) {
        guard let index = split?.candidates.firstIndex(where: { $0.id == id }) else { return }
        split?.candidates[index].isSelected.toggle()
    }

    func removeSplitCandidate(_ id: UUID) {
        split?.candidates.removeAll { $0.id == id }
    }

    /// Hay algo pintado a mano que todavía no se ha añadido como objeto.
    var hasPaintedObject: Bool { !splitMask.maskIsEmpty || splitMask.canClosePolygon }

    /// Convierte lo pintado (pincel o polígono) en un objeto más, ya elegido, y limpia el pincel
    /// para poder pintar otro.
    func addPaintedObject() {
        guard let base, split != nil else { return }
        if splitMask.canClosePolygon { splitMask.closePolygon() }
        guard !splitMask.maskIsEmpty,
              let mask = MaskRenderer.cgImage(strokes: splitMask.strokes, inverted: splitMask.inverted,
                                              width: base.cgImage.width, height: base.cgImage.height),
              let painted = Self.makeCandidate(mask: mask, isManual: true, isSelected: true) else { return }
        // Pintar encima de un objeto ya elegido lo completa (el armazón de una butaca de la que solo
        // se detectó el cuero): se funden en un solo objeto en vez de crear otra capa que lo tape.
        let touched = (split?.candidates ?? []).filter { other in
            other.isSelected && other.small.overlap(with: painted.small) >= max(4, min(other.area, painted.area) / 50)
        }
        if !touched.isEmpty,
           let union = CollageSplit.union(touched.map(\.mask) + [mask], width: base.cgImage.width, height: base.cgImage.height),
           let merged = union.cgImage(),
           let candidate = Self.makeCandidate(mask: merged, isManual: touched.allSatisfy(\.isManual), isSelected: true,
                                              label: touched.compactMap(\.label).first) {
            let ids = Set(touched.map(\.id))
            if let index = split?.candidates.firstIndex(where: { ids.contains($0.id) }) {
                split?.candidates.removeAll { ids.contains($0.id) }
                split?.candidates.insert(candidate, at: min(index, split?.candidates.count ?? 0))
            }
        } else {
            split?.candidates.append(painted)
        }
        splitMask.clearMask()
    }

    /// Prepara un objeto para elegirlo: copia reducida (para el clic) y la máscara teñida (para verlo).
    nonisolated static func makeCandidate(mask: CGImage, isManual: Bool, isSelected: Bool,
                                          label: String? = nil) -> SplitCandidate? {
        let size = GrayMask.fittedSize(width: mask.width, height: mask.height, maxSide: 768)
        guard let small = GrayMask(mask, width: size.width, height: size.height) else { return nil }
        let area = small.area
        // Menos de un 0,02 % de la imagen es ruido de la detección.
        guard area >= max(4, small.width * small.height / 5000), let smallImage = small.cgImage(),
              let ctx = CGContext(data: nil, width: small.width, height: small.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: small.width, height: small.height)
        ctx.clip(to: rect, mask: smallImage)
        // El violeta de las zonas (Theme.region).
        ctx.setFillColor(red: 0.545, green: 0.486, blue: 0.965, alpha: 1)
        ctx.fill(rect)
        guard let tinted = ctx.makeImage() else { return nil }
        return SplitCandidate(mask: mask, small: small, area: area, overlay: NSImage(cgImage: tinted, size: .zero),
                              isManual: isManual, isSelected: isSelected, label: label)
    }

    /// Cada objeto elegido pasa a ser una capa en su mismo sitio (recorte de la base + su máscara como
    /// recorte automático, así hereda «Ajustar borde», Goma y Recuperar) y se pide a Borrar la base
    /// sin ellos. Todo es un solo paso de deshacer.
    func confirmSplit(state: AppState) {
        addPaintedObject()
        guard let base, let session = split, splitStatus == nil else { return }
        let chosen = session.candidates.filter(\.isSelected)
        guard !chosen.isEmpty else { return }
        let width = base.cgImage.width, height = base.cgImage.height
        var number = layers.filter(\.isFromBase).count
        var newLayers: [CollageLayer] = []
        var masks: [CGImage] = []
        for candidate in chosen {
            guard candidate.mask.width == width, candidate.mask.height == height,
                  let bounds = Self.visibleBounds(candidate.mask),
                  let rect = CollageSplit.cropRect(bounds: bounds, imageWidth: width, imageHeight: height),
                  rect.width >= 4, rect.height >= 4,
                  let piece = base.cgImage.cropping(to: rect),
                  let raw = candidate.mask.cropping(to: rect) else { continue }
            number += 1
            let wanted = candidate.label.map(CollageNaming.capitalizedFirst) ?? "Objeto \(number)"
            let title = CollageNaming.unique(wanted, existing: layers.map(\.name) + newLayers.map(\.name))
            newLayers.append(CollageLayer(
                sourceURL: base.url, original: piece, mask: Self.adjustMask(raw, edge: 0, feather: 1),
                quad: CollageQuad(rect: rect), isCutOut: true, autoMask: raw, maskEdge: 0, maskFeather: 1,
                title: title, isFromBase: true
            ))
            masks.append(candidate.mask)
        }
        guard !newLayers.isEmpty else {
            state.alert = AppAlert(title: "No se ha podido separar",
                                   message: "Los objetos elegidos son demasiado pequeños para convertirlos en capas.")
            return
        }
        rememberSplitMode()
        split = nil
        splitMask.clearMask()
        pushUndo()
        // Si quedaba una limpieza pendiente de esta misma base, se hace junto con la nueva.
        if let pendingClean, pendingClean.baseName == base.fileName { masks = pendingClean.masks + masks }
        // La base original queda como versión oculta del fondo: el ojo la recupera.
        keepInHistory(base, defaultTitle: "Fondo original")
        // Misma imagen con otro nombre: es la versión «a falta de limpiar». Deshacer vuelve a la anterior.
        let working = CollageBase(url: base.url, cgImage: base.cgImage, title: uniqueBaseTitle("Fondo sin objetos"))
        self.base = working
        insertBaseLayers(newLayers)
        selectedID = newLayers.last?.id
        requestCleanBase(working, masks: masks, state: state)
    }

    /// Vuelve a pedir la base limpia cuando la petición anterior falló o se canceló.
    func retryCleanBase(state: AppState) {
        guard canRetryClean, let base, let pendingClean else { return }
        requestCleanBase(base, masks: pendingClean.masks, state: state)
    }

    /// Envía la base con la unión de las máscaras a `flux-tools/erase-v1`.
    private func requestCleanBase(_ working: CollageBase, masks: [CGImage], state: AppState) {
        pendingClean = PendingClean(baseName: working.fileName, masks: masks)
        cleaningBase = true
        let image = working.cgImage
        let safety = settings.defaultSafety
        let context = CleanBaseContext()
        runner.run(
            state: state, endpoint: .erase, modelName: "Borrar", prompt: "Collage: base sin los objetos separados",
            source: working.url, prefix: "collage-base",
            onDone: { [weak self] url in
                self?.finishCleanBase(working, resultURL: url, context: context, state: state)
            },
            onFail: { [weak self] failure in
                self?.cleanBaseFailed(working, failure: failure, state: state)
            }
        ) { () async throws -> EraseRequest in
            let prepared = try await Task.detached(priority: .userInitiated) {
                try Self.prepareErase(image: image, masks: masks, safety: safety)
            }.value
            context.union = prepared.union
            context.sentWidth = prepared.sentWidth
            return prepared.request
        }
    }

    struct PreparedErase: @unchecked Sendable {
        let request: EraseRequest
        let union: GrayMask
        let sentWidth: Int
    }

    /// Codifica la base como la envía Borrar (lado largo ≤ 2560) y la máscara a ese mismo tamaño.
    nonisolated static func prepareErase(image: CGImage, masks: [CGImage], safety: Int) throws -> PreparedErase {
        guard let png = MaskFill.encode(image, format: .png)?.data else { throw ImageEncoder.EncodeError.encodeFailed }
        let encoded = try ImageEncoder.encode(data: png)
        guard let union = CollageSplit.union(masks, width: image.width, height: image.height),
              let mask = CollageSplit.eraseMaskPNG(union: union, width: encoded.pixelWidth, height: encoded.pixelHeight)
        else { throw SplitError() }
        let request = EraseRequest(image: encoded.base64, mask: mask.base64EncodedString(),
                                   dilatePixels: CollageSplit.eraseDilate, safetyTolerance: safety, outputFormat: .png)
        return PreparedErase(request: request, union: union, sentWidth: encoded.pixelWidth)
    }

    /// Pega el resultado de Borrar solo en la zona de los objetos y sustituye la base.
    private func finishCleanBase(_ working: CollageBase, resultURL: URL, context: CleanBaseContext, state: AppState) {
        guard let union = context.union else {
            cleaningBase = false
            return
        }
        let original = working.cgImage
        let grow = CollageSplit.pasteGrow(dilate: CollageSplit.eraseDilate, baseWidth: original.width,
                                          sentWidth: context.sentWidth)
        let feather = max(4, Int((Double(max(original.width, original.height)) / 2000 * Double(MaskFill.defaultFeather)).rounded()))
        Task {
            let cleaned = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard let erased = Self.loadImage(resultURL) else { return nil }
                return CollageSplit.cleanBase(original: original, erased: erased, mask: union, grow: grow, feather: feather)
            }.value
            cleaningBase = false
            guard let cleaned else {
                cleanBaseFailed(working, failure: .failed, state: state)
                return
            }
            applyCleanBase(cleaned, replacing: working, state: state)
        }
    }

    /// Sustituye la versión «a falta de limpiar» por la limpia, también en los pasos de deshacer
    /// posteriores a la separación. El paso anterior conserva la base original: ⌘Z deshace la
    /// separación entera y ⇧⌘Z la rehace entera.
    private func applyCleanBase(_ image: CGImage, replacing working: CollageBase, state: AppState) {
        let clean = CollageBase(url: working.url, cgImage: image, title: working.title)
        let old = working.fileName
        var used = false
        if base?.fileName == old {
            base = clean
            used = true
        }
        for i in undoStack.indices where undoStack[i].base?.fileName == old {
            undoStack[i].base = clean
            used = true
        }
        for i in redoStack.indices where redoStack[i].base?.fileName == old {
            redoStack[i].base = clean
            used = true
        }
        if pendingClean?.baseName == old { pendingClean = nil }
        if used { state.notice = "Base limpia: ya puedes mover los objetos sin dejar hueco" }
    }

    private func cleanBaseFailed(_ working: CollageBase, failure: ToolRunner.Failure, state: AppState) {
        cleaningBase = false
        // Si ya se deshizo la separación, no hay nada que avisar.
        guard base?.fileName == working.fileName else { return }
        let reason: String
        switch failure {
        case .missingKey: reason = "falta la API key de BFL"
        case .cancelled: reason = "la petición se ha cancelado"
        case .failed: reason = "la petición a Borrar ha fallado"
        }
        state.alert = AppAlert(
            title: "La base no se ha limpiado",
            message: "Las capas ya están creadas y se conservan, pero \(reason): la base sigue como estaba, con los objetos todavía dentro. Puedes reintentarlo con «Limpiar la base» en el panel de capas, o deshacer la separación con ⌘Z."
        )
    }
}

// MARK: - Separar por texto (fal.ai)

extension CollageModel {
    /// Objetos escritos en el campo de texto (SAM 3 hace una petición por cada uno).
    var splitPrompts: [String] { LayerSeparation.splitPrompts(splitPrompt) }

    /// Coste aproximado de la petición a fal.ai con el motor y el texto actuales.
    var splitCost: LayerSeparation.Cost? {
        guard let base else { return nil }
        // Se envía con el lado largo ≤ 2560 px.
        let scale = min(1, Double(ImageEncoder.defaultMaxDimension) / Double(max(base.cgImage.width, base.cgImage.height, 1)))
        let pixels = Int(Double(base.cgImage.width * base.cgImage.height) * scale * scale)
        let count = splitEngine == .qwenLayered ? qwenLayers : splitPrompts.count
        return LayerSeparation.estimatedCost(engine: splitEngine, objectCount: count, basePixels: pixels)
    }

    /// Hay clave guardada para el motor elegido: la de Google para Nano Banana 3, la de fal.ai para el resto.
    var hasSplitEngineKey: Bool { splitEngine.isGoogle ? settings.hasGoogleKey : settings.hasFalKey }

    var canRunTextSplit: Bool {
        guard split != nil, splitStatus == nil, hasSplitEngineKey else { return false }
        return !splitEngine.needsPrompts || !splitPrompts.isEmpty
    }

    func cancelTextSplit() {
        splitTask?.cancel()
        splitTask = nil
        splitStatus = nil
    }

    /// Coste de cada clic que recorta con SAM 3 en «Elegir».
    var pickClickCost: Double { LayerSeparation.sam3PerRequest }

    /// Un clic en «Elegir» (u, v normalizados sobre la base). Sobre un objeto ya resaltado lo marca
    /// o lo desmarca, gratis. Fuera de ellos, con la clave de fal.ai, SAM 3 recorta lo que hay bajo
    /// el clic y lo deja elegido. ⇧-clic suma esa zona al último objeto recortado; ⌥-clic sobre un
    /// objeto recortado con clics le quita la zona, y sobre uno detectado por macOS lo descarta.
    func pick(u: Double, v: Double, adding: Bool, removing: Bool, state: AppState) {
        guard let session = split, splitStatus == nil else { return }
        let hit = splitCandidate(u: u, v: v)
        let point = PickPoint(u: u, v: v, positive: !removing)
        if removing {
            guard let hit, let target = session.candidates.first(where: { $0.id == hit }) else { return }
            if target.clicks.isEmpty {
                // Detectado por macOS (o pintado): no se puede afinar con clics, se descarta. Así un
                // bloque que tapa varios muebles deja de interceptar los clics y SAM 3 llega a ellos.
                removeSplitCandidate(hit)
            } else {
                runPointSplit(points: target.clicks + [point], replacing: hit, state: state)
            }
            return
        }
        if adding, let last = session.lastClickedID,
           let target = session.candidates.first(where: { $0.id == last }) {
            // Sobre el propio objeto no hay nada que sumar.
            if hit != last { runPointSplit(points: target.clicks + [point], replacing: last, state: state) }
            return
        }
        if let hit {
            toggleSplitCandidate(hit)
            return
        }
        guard settings.hasFalKey else { return }
        runPointSplit(points: [point], replacing: nil, state: state)
    }

    /// Recorta con SAM 3 el objeto señalado por `points`. Con `replacing`, el resultado sustituye a
    /// ese objeto (afinarlo con ⇧/⌥); si no, entra como objeto nuevo ya elegido.
    private func runPointSplit(points: [PickPoint], replacing: UUID?, state: AppState) {
        guard let base, let session = split, splitStatus == nil, settings.hasFalKey, !points.isEmpty else { return }
        guard settings.keyLoaded(.fal) else {
            settings.loadKey(.fal) { [weak self] in self?.runPointSplit(points: points, replacing: replacing, state: state) }
            return
        }
        let client: FalClient
        do {
            client = try settings.makeFalClient()
        } catch {
            state.alert = AppAlert(title: "Falta la API key de fal.ai", message: error.localizedDescription, opensSettings: true)
            return
        }
        let image = base.cgImage
        let width = image.width, height = image.height
        let sessionID = session.id
        let uploadKey = "\(sessionID.uuidString)-\(base.fileName)"
        let cached = pickUpload?.key == uploadKey ? pickUpload : nil
        splitStatus = cached == nil ? "Preparando imagen" : "Recortando con SAM 3"
        if state.alert?.title == Self.sam3EmptyTitle { state.alert = nil }
        splitTask = Task {
            do {
                let upload: (uri: String, width: Int, height: Int)
                if let cached {
                    upload = (cached.uri, cached.width, cached.height)
                } else {
                    upload = try await Task.detached(priority: .userInitiated) { try Self.falImageUpload(image) }.value
                    pickUpload = (uploadKey, upload.uri, upload.width, upload.height)
                }
                try Task.checkCancellation()
                splitStatus = "Recortando con SAM 3"
                let request = Sam3PointRequest(imageURL: upload.uri, points: points, width: upload.width, height: upload.height)
                let response = try await client.run(.sam3Image, body: request, as: Sam3Response.self)
                var candidate: SplitCandidate?
                if let first = response.masks.first, let url = URL(string: first.url) {
                    let data = try await client.download(url)
                    candidate = await Task.detached(priority: .userInitiated) {
                        Self.candidate(fromMaskData: data, width: width, height: height, label: nil)
                    }.value
                }
                // La petición ya está hecha (y cobrada), se use o no.
                state.addFalSpend(pickClickCost)
                try Task.checkCancellation()
                guard split?.id == sessionID else { return }
                splitStatus = nil
                guard var found = candidate else {
                    state.alert = AppAlert(
                        title: Self.sam3EmptyTitle,
                        message: "No hay ningún objeto claro bajo el clic. Prueba a hacer clic más en el centro del mueble, o márcalo a mano con «Pintar»."
                    )
                    return
                }
                found.clicks = points
                found.isSelected = true
                if let replacing, let index = split?.candidates.firstIndex(where: { $0.id == replacing }) {
                    found.label = split?.candidates[index].label
                    split?.candidates[index] = found
                } else {
                    split?.candidates.append(found)
                }
                split?.lastClickedID = found.id
            } catch is CancellationError {
                if split?.id == sessionID { splitStatus = nil }
            } catch {
                if split?.id == sessionID { splitStatus = nil }
                var needsKey = false
                if let falError = error as? FalError, case .http(let status, _) = falError {
                    needsKey = status == 401 || status == 403
                }
                state.alert = AppAlert(title: "No se ha podido recortar con SAM 3",
                                       message: error.localizedDescription, opensSettings: needsKey)
            }
        }
    }

    /// Selección por texto. Con SAM 3, cada objeto escrito se busca por separado y sus máscaras
    /// entran como objetos ya elegidos (después se separa igual que al marcarlos a mano). Con
    /// Seedream Layerize, el modelo devuelve la base reconstruida y las capas, y se aplican tal cual.
    func runTextSplit(state: AppState) {
        guard let base, let session = split, canRunTextSplit else { return }
        if splitEngine.isGoogle {
            runNanoBananaSplit(state: state)
            return
        }
        // La clave se lee del Llavero fuera del hilo principal (la primera vez macOS pregunta).
        guard settings.keyLoaded(.fal) else {
            settings.loadKey(.fal) { [weak self] in self?.runTextSplit(state: state) }
            return
        }
        let client: FalClient
        do {
            client = try settings.makeFalClient()
        } catch {
            state.alert = AppAlert(title: "Falta la API key de fal.ai", message: error.localizedDescription, opensSettings: true)
            return
        }
        let engine = splitEngine
        let prompts = splitPrompts
        let text = splitPrompt
        let layerCount = qwenLayers
        let image = base.cgImage
        let width = image.width, height = image.height
        let sessionID = session.id
        splitStatus = "Preparando imagen"
        // El aviso de una búsqueda anterior sin resultado ya no vale para esta.
        if state.alert?.title == Self.sam3EmptyTitle { state.alert = nil }
        splitTask = Task {
            do {
                let uri = try await Task.detached(priority: .userInitiated) { try Self.falImageURI(image) }.value
                if engine == .sam3 {
                    var found: [SplitCandidate] = []
                    for (i, prompt) in prompts.enumerated() {
                        try Task.checkCancellation()
                        splitStatus = prompts.count > 1
                            ? "Buscando «\(prompt)» (\(i + 1) de \(prompts.count))" : "Buscando «\(prompt)»"
                        let response = try await client.run(.sam3Image, body: Sam3Request(imageURL: uri, prompt: prompt),
                                                            as: Sam3Response.self)
                        for mask in response.masks {
                            guard let url = URL(string: mask.url) else { continue }
                            let data = try await client.download(url)
                            let candidate = await Task.detached(priority: .userInitiated) {
                                Self.candidate(fromMaskData: data, width: width, height: height, label: prompt)
                            }.value
                            if let candidate { found.append(candidate) }
                        }
                    }
                    // Las búsquedas ya están hechas (y cobradas), se usen o no.
                    state.addFalSpend(LayerSeparation.spent(engine: engine, objectCount: prompts.count, returnedLayers: 0,
                                                            basePixels: width * height))
                    try Task.checkCancellation()
                    guard split?.id == sessionID else { return }
                    splitStatus = nil
                    split?.candidates.append(contentsOf: found)
                    if found.isEmpty {
                        state.alert = AppAlert(
                            title: Self.sam3EmptyTitle,
                            message: "No hay ningún objeto que encaje con «\(text.trimmingCharacters(in: .whitespacesAndNewlines))». Prueba con un nombre corto y concreto, mejor en inglés («lamp», «wooden table»), o márcalo a mano con «Pintar»."
                        )
                    }
                } else if engine == .qwenLayered {
                    splitStatus = "\(engine.displayName): enviando"
                    let response = try await client.run(
                        .qwenImageLayered, body: QwenLayeredRequest(imageURL: uri, prompt: text, layers: layerCount),
                        as: QwenLayeredResponse.self
                    ) { status in
                        await MainActor.run { if self.split?.id == sessionID { self.splitStatus = "\(engine.displayName): \(status.label.lowercased())" } }
                    }
                    // Se cobran todas las imágenes devueltas, el fondo incluido, se usen o no.
                    state.addFalSpend(LayerSeparation.spent(engine: engine, objectCount: layerCount,
                                                            returnedLayers: response.images.count, basePixels: width * height))
                    var found: [SplitCandidate] = []
                    for (i, layer) in response.objects.enumerated() {
                        try Task.checkCancellation()
                        splitStatus = "Descargando capas (\(i + 1) de \(response.objects.count))"
                        guard let url = URL(string: layer.url) else { continue }
                        let data = try await client.download(url)
                        let candidate = await Task.detached(priority: .userInitiated) {
                            Self.candidate(fromLayerData: data, width: width, height: height)
                        }.value
                        if let candidate { found.append(candidate) }
                    }
                    try Task.checkCancellation()
                    guard split?.id == sessionID else { return }
                    splitStatus = nil
                    split?.candidates.append(contentsOf: found)
                    if found.isEmpty {
                        state.alert = AppAlert(
                            title: "Qwen no ha separado ningún objeto",
                            message: "Qwen Image Layered ha devuelto solo el fondo. Prueba a pedir más capas, a describir la foto («salón con sofá, mesa y butaca») o a separar con SAM 3."
                        )
                    }
                } else {
                    splitStatus = "\(engine.displayName): enviando"
                    guard let endpoint = engine.endpoint else { throw FalError.noResult }
                    let response = try await client.run(
                        endpoint, body: LayerizeRequest(imageURL: uri, prompt: text, engine: engine),
                        as: LayerizeResponse.self
                    ) { status in
                        await MainActor.run { if self.split?.id == sessionID { self.splitStatus = "\(engine.displayName): \(status.label.lowercased())" } }
                    }
                    guard let baseLayer = response.base, let baseURL = URL(string: baseLayer.image.url) else {
                        throw FalError.noResult
                    }
                    splitStatus = "Descargando capas"
                    let baseData = try await client.download(baseURL)
                    var pieces: [LayerizePiece] = []
                    for layer in response.objects {
                        guard let url = URL(string: layer.image.url) else { continue }
                        pieces.append(LayerizePiece(layer: layer, data: try await client.download(url)))
                    }
                    let downloaded = pieces
                    state.addFalSpend(LayerSeparation.spent(engine: engine, objectCount: prompts.count,
                                                            returnedLayers: response.objects.count, basePixels: width * height))
                    let built = await Task.detached(priority: .userInitiated) {
                        Self.buildLayerize(baseData: baseData, pieces: downloaded, canvasWidth: width, canvasHeight: height)
                    }.value
                    try Task.checkCancellation()
                    guard split?.id == sessionID else { return }
                    splitStatus = nil
                    guard let built, !built.layers.isEmpty else { throw FalError.noResult }
                    applyLayerize(built, engine: engine, state: state)
                }
            } catch is CancellationError {
                if split?.id == sessionID { splitStatus = nil }
            } catch {
                if split?.id == sessionID { splitStatus = nil }
                var needsKey = false
                if let falError = error as? FalError, case .http(let status, _) = falError {
                    needsKey = status == 401 || status == 403
                }
                state.alert = AppAlert(title: "No se ha podido separar con \(engine.displayName)",
                                       message: error.localizedDescription, opensSettings: needsKey)
            }
        }
    }

    /// La base como `data:` URI (lado largo ≤ 2560 px; JPEG, o PNG si tiene transparencia).
    nonisolated static func falImageURI(_ image: CGImage) throws -> String {
        try falImageUpload(image).uri
    }

    /// Lo mismo, con el tamaño en píxeles de la imagen enviada (para llevar los clics a ella).
    nonisolated static func falImageUpload(_ image: CGImage) throws -> (uri: String, width: Int, height: Int) {
        guard let png = MaskFill.encode(image, format: .png)?.data else { throw ImageEncoder.EncodeError.encodeFailed }
        let encoded = try ImageEncoder.encode(data: png)
        return (LayerSeparation.dataURI(base64: encoded.base64, isPNG: encoded.isPNG), encoded.pixelWidth, encoded.pixelHeight)
    }

    nonisolated private static func decodeImage(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Rectángulo (en píxeles, origen arriba) de lo que no es transparente; nil si la imagen no
    /// tiene alfa o está vacía.
    nonisolated static func alphaBounds(_ image: CGImage) -> CGRect? {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return nil
        default: break
        }
        let w = image.width, h = image.height
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: w * h)
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = y * ctx.bytesPerRow
            for x in 0..<w where bytes[row + x] > 12 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// Una máscara de SAM 3 como objeto elegible, llevada al tamaño de la base.
    nonisolated static func candidate(fromMaskData data: Data, width: Int, height: Int, label: String?) -> SplitCandidate? {
        guard let image = decodeImage(data),
              let gray = GrayMask.fromModelOutput(image, width: width, height: height),
              let mask = gray.cgImage(),
              let candidate = makeCandidate(mask: mask, isManual: false, isSelected: true, label: label) else { return nil }
        // Una «máscara» que lo cubre todo no es un objeto (p. ej. si no ha encontrado nada).
        let total = candidate.small.width * candidate.small.height
        return candidate.area > total * 97 / 100 ? nil : candidate
    }

    /// Una capa de Qwen Image Layered (RGBA a lienzo completo, más pequeña que la base) como objeto
    /// elegido: su alfa, estirada al tamaño de la base, es la máscara sobre los píxeles originales.
    nonisolated static func candidate(fromLayerData data: Data, width: Int, height: Int) -> SplitCandidate? {
        guard let image = decodeImage(data),
              let gray = GrayMask.fromModelOutput(image, width: width, height: height)?.droppingFaint(below: 16),
              let mask = gray.cgImage(),
              let candidate = makeCandidate(mask: mask, isManual: false, isSelected: true) else { return nil }
        let total = candidate.small.width * candidate.small.height
        return candidate.area > total * 97 / 100 ? nil : candidate
    }

    struct LayerizePiece: @unchecked Sendable {
        let layer: LayerizeResponse.Layer
        let data: Data
    }

    struct LayerizeBuilt: @unchecked Sendable {
        let base: CGImage
        let layers: [(image: CGImage, rect: CGRect, name: String?)]
    }

    /// Convierte la respuesta de Layerize en la base (al tamaño de nuestro lienzo) y las capas con
    /// su rectángulo en el lienzo.
    nonisolated static func buildLayerize(baseData: Data, pieces: [LayerizePiece], canvasWidth: Int, canvasHeight: Int) -> LayerizeBuilt? {
        guard let returned = decodeImage(baseData) else { return nil }
        let baseSize = CGSize(width: returned.width, height: returned.height)
        let canvas = CGSize(width: canvasWidth, height: canvasHeight)
        var base = returned
        if returned.width != canvasWidth || returned.height != canvasHeight {
            // La base devuelta puede venir a otra resolución: se lleva a la del lienzo para que
            // las capas que ya hubiera sigan en su sitio.
            guard let ctx = CGContext(data: nil, width: canvasWidth, height: canvasHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(returned, in: CGRect(origin: .zero, size: canvas))
            guard let scaled = ctx.makeImage() else { return nil }
            base = scaled
        }
        var layers: [(image: CGImage, rect: CGRect, name: String?)] = []
        for piece in pieces {
            guard let image = decodeImage(piece.data) else { continue }
            let layerSize = CGSize(width: image.width, height: image.height)
            let full = CGRect(origin: .zero, size: canvas)
            var rect: CGRect
            if let box = piece.layer.boundingBox,
               let boxRect = LayerSeparation.canvasRect(box: box, baseSize: baseSize, canvas: canvas) {
                rect = LayerSeparation.isFullCanvas(layerSize: layerSize, baseSize: baseSize, rect: boxRect, canvas: canvas)
                    ? full : boxRect
            } else if abs(layerSize.width - baseSize.width) <= 2, abs(layerSize.height - baseSize.height) <= 2 {
                rect = full
            } else {
                continue
            }
            rect = rect.standardized
            guard rect.width >= 1, rect.height >= 1 else { continue }
            // Las capas suelen venir con mucho margen transparente (a veces, el lienzo entero): la
            // caja se ajusta a lo que se ve, para que los tiradores queden en el objeto.
            if let content = alphaBounds(image),
               let fitted = LayerSeparation.fitted(content: content, imageWidth: image.width, imageHeight: image.height, rect: rect),
               let cropped = image.cropping(to: fitted.crop) {
                layers.append((cropped, fitted.rect, piece.layer.name))
            } else {
                layers.append((image, rect, piece.layer.name))
            }
        }
        return LayerizeBuilt(base: base, layers: layers)
    }

    /// Aplica el resultado de Layerize: la base pasa a ser la que devuelve el modelo (no hace falta
    /// Borrar) y cada capa entra en su sitio. Un solo paso de deshacer.
    private func applyLayerize(_ built: LayerizeBuilt, engine: SeparationEngine, state: AppState) {
        guard let base else { return }
        rememberSplitMode()
        split = nil
        splitMask.clearMask()
        pushUndo()
        if pendingClean?.baseName == base.fileName { pendingClean = nil }
        keepInHistory(base, defaultTitle: "Fondo original")
        self.base = CollageBase(url: base.url, cgImage: built.base, title: uniqueBaseTitle("Fondo de \(engine.displayName)"))
        var number = layers.filter(\.isFromBase).count
        var newLayers: [CollageLayer] = []
        for item in built.layers {
            number += 1
            let wanted = LayerSeparation.layerTitle(name: item.name, number: number)
            let title = CollageNaming.unique(wanted, existing: layers.map(\.name) + newLayers.map(\.name))
            newLayers.append(CollageLayer(sourceURL: base.url, original: item.image, quad: CollageQuad(rect: item.rect),
                                          title: title, isFromBase: true))
        }
        insertBaseLayers(newLayers)
        selectedID = newLayers.last?.id
        state.notice = "\(engine.displayName): \(built.layers.count) capas (regeneradas por el modelo)"
    }
}

// MARK: - Separar en capas con Nano Banana 3 (Google)

extension CollageModel {
    /// Envía el fondo a Nano Banana 3 y aplica lo que devuelve: el fondo reconstruido y una capa
    /// transparente por objeto, cada una en su sitio. Lo escrito en el campo de texto (opcional)
    /// dice qué objetos sacar; sin texto, el modelo elige los principales.
    fileprivate func runNanoBananaSplit(state: AppState) {
        guard let base, let session = split, splitStatus == nil else { return }
        // La clave se lee del Llavero fuera del hilo principal (la primera vez macOS pregunta).
        guard settings.keyLoaded(.google) else {
            settings.loadKey(.google) { [weak self] in self?.runNanoBananaSplit(state: state) }
            return
        }
        let client: GoogleClient
        do {
            client = try settings.makeGoogleClient()
        } catch {
            state.alert = AppAlert(title: "Falta la API key de Google", message: error.localizedDescription, opensSettings: true)
            return
        }
        let text = splitPrompt
        let image = base.cgImage
        let width = image.width, height = image.height
        let sessionID = session.id
        splitStatus = "Preparando imagen"
        splitTask = Task {
            do {
                let encoded = try await Task.detached(priority: .userInitiated) {
                    try Self.nanoBananaLayerInput(image)
                }.value
                try Task.checkCancellation()
                splitStatus = "Nano Banana 3 está separando las capas (1–2 min)"
                let request = NanoBananaLayers.request(image: encoded.base64, width: encoded.pixelWidth,
                                                       height: encoded.pixelHeight, objects: text)
                let response = try await client.generate(request)
                let dollars = response.usage.dollars
                state.addGoogleSpend(dollars)
                try Task.checkCancellation()
                guard split?.id == sessionID else { return }
                splitStatus = "Colocando las capas"
                let built = await Task.detached(priority: .userInitiated) {
                    Self.buildNanoBananaLayers(response, canvasWidth: width, canvasHeight: height)
                }.value
                try Task.checkCancellation()
                guard split?.id == sessionID else { return }
                splitStatus = nil
                guard let built, !built.layers.isEmpty else {
                    throw GoogleError.noResult(detail: "no ha devuelto ninguna capa con transparencia. Prueba a escribir qué objetos quieres separar.")
                }
                applyLayerize(built, engine: .nanoBanana, state: state)
                state.notice = "Nano Banana 3: \(built.layers.count) capas en su sitio y fondo reconstruido · \(formatDollars(dollars))"
            } catch is CancellationError {
                if split?.id == sessionID { splitStatus = nil }
            } catch {
                if split?.id == sessionID { splitStatus = nil }
                var needsKey = false
                if let googleError = error as? GoogleError, case .http(let status, _) = googleError {
                    needsKey = status == 401 || status == 403
                }
                state.alert = AppAlert(title: "No se ha podido separar con Nano Banana 3",
                                       message: error.localizedDescription, opensSettings: needsKey)
            }
        }
    }

    /// El fondo listo para enviar: estirado a la proporción admitida más parecida (así las capas
    /// vuelven en el mismo lienzo y, al estirarlas de vuelta, caen exactamente en su sitio) y con
    /// el lado largo ≤ 2048 px.
    nonisolated static func nanoBananaLayerInput(_ image: CGImage) throws -> ImageEncoder.Encoded {
        let ratioName = ImageModel.nearestNanoBananaAspectRatio(width: Double(image.width), height: Double(image.height))
        let parts = ratioName.split(separator: ":").compactMap { Double($0) }
        let ratio = parts.count == 2 && parts[1] > 0 ? parts[0] / parts[1] : Double(image.width) / Double(max(image.height, 1))
        let longSide = Double(min(max(image.width, image.height), NanoBanana.maxMaskDimension))
        let targetWidth = ratio >= 1 ? longSide : (longSide * ratio).rounded()
        let targetHeight = ratio >= 1 ? (longSide / ratio).rounded() : longSide
        guard let stretched = scaled(image, width: max(1, Int(targetWidth)), height: max(1, Int(targetHeight))),
              let png = MaskFill.encode(stretched, format: .png)?.data
        else { throw ImageEncoder.EncodeError.encodeFailed }
        return try ImageEncoder.encode(data: png, maxDimension: NanoBanana.maxMaskDimension)
    }

    /// La imagen llevada a ese tamaño exacto (sin conservar la proporción).
    nonisolated static func scaled(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        if image.width == width, image.height == height { return image }
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    /// Convierte la respuesta en el fondo (al tamaño de nuestro lienzo) y las capas con su
    /// rectángulo. El fondo es la primera imagen opaca; las demás son capas RGBA a lienzo completo,
    /// que se recortan a lo que se ve para que los tiradores queden en el objeto.
    nonisolated static func buildNanoBananaLayers(_ response: NanoBananaResponse, canvasWidth: Int, canvasHeight: Int) -> LayerizeBuilt? {
        let names = NanoBananaLayers.names(manifest: NanoBananaLayers.parseManifest(response.text),
                                           imageCount: response.images.count)
        var decoded: [(index: Int, image: CGImage, content: CGRect?)] = []
        for (index, item) in response.images.enumerated() {
            guard let data = item.data, let image = decodeImage(data) else { continue }
            decoded.append((index, image, alphaBounds(image)))
        }
        // Opaca = sin canal alfa, o con alfa pero cubriendo prácticamente todo el lienzo.
        func isOpaque(_ entry: (index: Int, image: CGImage, content: CGRect?)) -> Bool {
            guard let content = entry.content else { return true }
            return content.width >= CGFloat(entry.image.width) * 0.98 && content.height >= CGFloat(entry.image.height) * 0.98
        }
        guard let baseEntry = decoded.first(where: isOpaque),
              let base = scaled(baseEntry.image, width: canvasWidth, height: canvasHeight) else { return nil }
        let canvas = CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
        var layers: [(image: CGImage, rect: CGRect, name: String?)] = []
        for entry in decoded where entry.index != baseEntry.index {
            // Una imagen sin transparencia no sirve como capa (taparía todo el collage).
            guard let content = entry.content, !isOpaque(entry) else { continue }
            let name = names.indices.contains(entry.index) ? names[entry.index] : nil
            if let fitted = LayerSeparation.fitted(content: content, imageWidth: entry.image.width,
                                                   imageHeight: entry.image.height, rect: canvas),
               let cropped = entry.image.cropping(to: fitted.crop) {
                layers.append((cropped, fitted.rect, name))
            } else {
                layers.append((entry.image, canvas, name))
            }
        }
        return LayerizeBuilt(base: base, layers: layers)
    }
}

// MARK: - Versiones del fondo

extension CollageModel {
    /// Guarda una versión del fondo como oculta (si no lo estaba ya).
    fileprivate func keepInHistory(_ version: CollageBase, defaultTitle: String? = nil, offset: CGPoint = .zero) {
        guard !baseHistory.contains(where: { $0.base.fileName == version.fileName }) else { return }
        let named = version.title == nil && defaultTitle != nil
            ? CollageBase(url: version.url, cgImage: version.cgImage, fileName: version.fileName, title: defaultTitle)
            : version
        baseHistory.append(CollageBaseVersion(base: named, offset: offset))
    }

    /// No se cambia de fondo mientras hay algo pendiente que depende del actual.
    var canSwitchBase: Bool { !cleaningBase && !expanding && split == nil && inpaint == nil && expand == nil }

    /// El ojo de una versión anterior: pasa a ser el fondo visible y el actual queda oculto.
    /// Si es de antes de ampliar el lienzo (más pequeña), se muestra en su sitio y vacía alrededor.
    func showBaseVersion(_ id: UUID) {
        guard canSwitchBase, let current = base, let index = baseHistory.firstIndex(where: { $0.id == id }) else { return }
        let version = baseHistory[index]
        var shown = version.base
        let canvas = current.cgImage
        if shown.cgImage.width != canvas.width || shown.cgImage.height != canvas.height || version.offset != .zero {
            guard let padded = CollageExpand.padded(shown.cgImage, canvasWidth: canvas.width, canvasHeight: canvas.height,
                                                    originX: Int(version.offset.x.rounded()), originY: Int(version.offset.y.rounded()))
            else { return }
            shown = CollageBase(url: shown.url, cgImage: padded, title: shown.title)
        }
        pushUndo()
        baseHistory.remove(at: index)
        keepInHistory(current)
        base = shown
    }

    func removeBaseVersion(_ id: UUID) {
        guard baseHistory.contains(where: { $0.id == id }) else { return }
        pushUndo()
        baseHistory.removeAll { $0.id == id }
    }
}

// MARK: - Inpaint en una capa o en el fondo

extension CollageModel {
    var canInpaint: Bool { base != nil && split == nil && expand == nil && !expanding }

    /// Imagen y sitio de lo que se está rellenando.
    var inpaintTarget: (image: CGImage, quad: CollageQuad, name: String)? {
        guard let session = inpaint, let base else { return nil }
        switch session.target {
        case .base:
            return (base.cgImage, CollageQuad(rect: CGRect(origin: .zero, size: base.size)), base.name)
        case .layer(let id):
            guard let layer = layers.first(where: { $0.id == id }) else { return nil }
            return (layer.original, layer.quad, layer.name)
        }
    }

    /// Entra en inpaint: sobre la capa seleccionada o, sin ninguna, sobre el fondo.
    func beginInpaint() {
        guard canInpaint, inpaint == nil else { return }
        brushMode = nil
        inpaintMask.clearMask()
        inpaintMask.shape = .brush
        if let layer = selected, layer.isVisible {
            inpaint = InpaintSession(target: .layer(layer.id))
        } else {
            selectedID = nil
            inpaint = InpaintSession(target: .base)
        }
    }

    func cancelInpaint() {
        inpaint = nil
        inpaintMask.clearMask()
    }

    var hasInpaintMask: Bool { !inpaintMask.maskIsEmpty || inpaintMask.canClosePolygon }

    /// Qué falta para poder rellenar la zona pintada (nil = se puede).
    var inpaintBlocker: String? {
        guard let session = inpaint, !canRunInpaint else { return nil }
        let hasText = !inpaintPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !hasInpaintMask { return hasText ? "Pinta la zona que debe cambiar" : "Pinta una zona y escribe qué quieres en ella" }
        if !hasText { return "Escribe qué quieres en la zona pintada" }
        if session.target == .base, cleaningBase { return "Espera a que termine de limpiarse el fondo" }
        return nil
    }

    var canRunInpaint: Bool {
        guard let session = inpaint, hasInpaintMask,
              !inpaintPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        // El fondo no se rellena mientras se está limpiando: esa petición lo va a sustituir.
        return session.target != .base || !cleaningBase
    }

    /// Envía solo la imagen de esa capa (o el fondo) con la zona pintada. Con FLUX 3.1 va la máscara;
    /// con FLUX 3 y Klein, el camino en dos pasos de Editar (prompt con la caja de lo pintado). En los
    /// dos casos, del resultado solo se pega la zona pintada sobre la imagen original de la capa.
    func runInpaint(state: AppState) {
        if inpaintMask.canClosePolygon { inpaintMask.closePolygon() }
        guard canRunInpaint, let session = inpaint, let target = inpaintTarget, let base else { return }
        let original = target.image
        let strokes = inpaintMask.strokes, inverted = inpaintMask.inverted
        let instruction = inpaintPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = model
        let width = Double(original.width), height = Double(original.height)
        let prompt: String
        if model.supportsMask {
            prompt = MaskFill.flux31Prompt(instruction: instruction)
        } else if let box = MaskFill.paintedBox(strokes: strokes, inverted: inverted, imageWidth: width, imageHeight: height) {
            prompt = MaskFill.prompt(instruction: instruction, box: box, imageWidth: width, imageHeight: height)
        } else {
            return
        }
        let options = FluxImageOptions(aspectRatio: model.editAspectRatio,
                                       resolution: model.suggestedEditResolution(width: width, height: height),
                                       safetyTolerance: safety, grounding: .off,
                                       outputFormat: settings.imageOutputFormat)
        let title = CollageInpaint.title(for: target.name)
        let baseName = base.fileName
        let source: URL
        switch session.target {
        case .base: source = base.url
        case .layer(let id): source = layers.first(where: { $0.id == id })?.sourceURL ?? base.url
        }
        // Del resultado solo se guarda (y se usa) la imagen de la capa con la zona pintada pegada.
        let transform: AppState.JobTransform = { (generated: Data) async throws -> (data: Data, mimeType: String) in
            try await Task.detached(priority: .userInitiated) { () throws -> (data: Data, mimeType: String) in
                guard let result = Self.decodeImage(generated) else { throw MaskFill.FillError.unreadableResult }
                guard let pasted = CollageInpaint.paste(original: original, generated: result, strokes: strokes, inverted: inverted),
                      let encoded = MaskFill.encode(pasted, format: .png) else { throw MaskFill.FillError.compositeFailed }
                return encoded
            }.value
        }
        inpaint = nil
        inpaintMask.clearMask()
        // El texto era para esta zona: la siguiente empieza en blanco.
        inpaintPrompt = ""
        inpaintRunning += 1
        runner.run(
            state: state, endpoint: model.endpoint, modelName: "Inpaint", prompt: "\(title): \(instruction)",
            source: source, sentPrompt: prompt, prefix: "collage-inpaint", transform: transform,
            onDone: { [weak self] url in
                self?.finishInpaint(session.target, baseName: baseName, resultURL: url, title: title,
                                    strokes: strokes, inverted: inverted, state: state)
            },
            onFail: { [weak self] _ in
                guard let self else { return }
                self.inpaintRunning = max(0, self.inpaintRunning - 1)
            }
        ) { () async throws -> FluxImageRequest in
            try await Task.detached(priority: .userInitiated) { () throws -> FluxImageRequest in
                guard let png = MaskFill.encode(original, format: .png)?.data else { throw ImageEncoder.EncodeError.encodeFailed }
                let maxDimension = model.supportsMask ? model.maxMaskedImageDimension : ImageEncoder.defaultMaxDimension
                let encoded = try ImageEncoder.encode(data: png, maxDimension: maxDimension)
                var mask: String?
                if model.supportsMask {
                    // La máscara, al tamaño exacto de la imagen que se envía.
                    guard let data = MaskFill.flux31MaskPNG(strokes: strokes, inverted: inverted,
                                                            width: encoded.pixelWidth, height: encoded.pixelHeight)
                    else { throw MaskToolModel.MaskError() }
                    mask = data.base64EncodedString()
                }
                return model.request(prompt: prompt, images: [encoded.base64], options: options, mask: mask)
            }.value
        }
    }

    /// El resultado entra como capa nueva justo encima de la de origen, que queda oculta (el ojo
    /// la recupera). En el fondo, la versión anterior pasa a las versiones ocultas.
    private func finishInpaint(_ target: InpaintSession.Target, baseName: String, resultURL: URL, title: String,
                               strokes: [MaskStroke], inverted: Bool, state: AppState) {
        Task {
            let image = await Task.detached(priority: .userInitiated) { Self.loadImage(resultURL) }.value
            inpaintRunning = max(0, inpaintRunning - 1)
            guard let image else {
                state.alert = AppAlert(title: "No se ha podido aplicar el inpaint", message: "No se ha podido leer el resultado.")
                return
            }
            switch target {
            case .base:
                guard let current = base, current.fileName == baseName,
                      image.width == current.cgImage.width, image.height == current.cgImage.height else {
                    state.alert = AppAlert(title: "Inpaint sin aplicar",
                                           message: "El fondo ha cambiado mientras se generaba. El resultado está en la tira, pero no se ha añadido al collage.")
                    return
                }
                pushUndo()
                keepInHistory(current)
                let next = CollageBase(url: current.url, cgImage: image, title: title)
                // Si quedaba por limpiar el hueco de los objetos separados, sigue pendiente en el fondo nuevo.
                if let pendingClean, pendingClean.baseName == current.fileName {
                    self.pendingClean = PendingClean(baseName: next.fileName, masks: pendingClean.masks)
                }
                base = next
            case .layer(let id):
                guard let index = layers.firstIndex(where: { $0.id == id }),
                      image.width == layers[index].original.width, image.height == layers[index].original.height else {
                    state.alert = AppAlert(title: "Inpaint sin aplicar",
                                           message: "La capa ya no existe o ha cambiado mientras se generaba. El resultado está en la tira, pero no se ha añadido al collage.")
                    return
                }
                let old = layers[index]
                let mask = CollageInpaint.visibleMask(existing: old.mask, strokes: strokes, inverted: inverted,
                                                      width: image.width, height: image.height)
                pushUndo()
                // Misma posición, giro y perspectiva que la capa de origen en este momento. No se envía
                // su foto de origen a «Hacer realista»: ya no es lo que se ve.
                let layer = CollageLayer(sourceURL: old.sourceURL, original: image, mask: mask, quad: old.quad,
                                         opacity: old.opacity, title: title, isFromBase: true)
                layers[index].isVisible = false
                layers.insert(layer, at: index + 1)
                selectedID = layer.id
            }
            state.notice = "\(title): capa nueva; la anterior queda oculta"
        }
    }
}

// MARK: - Ampliar el lienzo

/// Lo que se calcula al preparar la ampliación y hace falta al recibir el resultado.
@MainActor
private final class ExpandContext {
    var plan: CollageExpand.Plan?
}

extension CollageModel {
    var canExpand: Bool {
        base != nil && split == nil && inpaint == nil && !cleaningBase && !expanding && inpaintRunning == 0
    }

    func beginExpand() {
        guard canExpand, expand == nil else { return }
        brushMode = nil
        selectedID = nil
        expand = ExpandSession()
    }

    func cancelExpand() {
        expand = nil
    }

    /// Cuentas de la ampliación con el marco actual (tamaño nuevo y coste), o nil si no se ha movido.
    var expandPlan: CollageExpand.Plan? {
        guard let base, let insets = expand?.insets, !insets.isEmpty else { return nil }
        let side = CollageExpand.sendDimension(baseSize: base.size, insets: insets)
        let scale = min(1, Double(side) / Double(max(base.size.width, base.size.height, 1)))
        let sent = CGSize(width: max(1, (Double(base.size.width) * scale).rounded()),
                          height: max(1, (Double(base.size.height) * scale).rounded()))
        return CollageExpand.plan(baseSize: base.size, insets: insets, sentSize: sent)
    }

    /// Agranda el marco un tanto por ciento por los cuatro lados.
    func growExpand(by fraction: Double) {
        guard let base, var session = expand else { return }
        let dx = Double(base.size.width) * fraction, dy = Double(base.size.height) * fraction
        session.insets = CollageExpand.Insets(left: session.insets.left + dx, top: session.insets.top + dy,
                                              right: session.insets.right + dx, bottom: session.insets.bottom + dy)
            .clamped(limit: CollageExpand.maxInset(baseSize: base.size))
        expand = session
    }

    /// Pide a Ampliar (`flux-tools/outpainting-v1`) el lienzo nuevo con el fondo dentro. Al volver,
    /// el fondo pasa a ser el ampliado y todas las capas se desplazan lo mismo que la foto, así
    /// que siguen exactamente en su sitio.
    func runExpand(state: AppState) {
        guard canExpand, let working = base, let insets = expand?.insets, !insets.isEmpty else { return }
        let image = working.cgImage
        let baseSize = working.size
        let prompt = expandPrompt
        let safety = settings.defaultSafety
        let context = ExpandContext()
        expand = nil
        expanding = true
        runner.run(
            state: state, endpoint: .outpaint, modelName: "Ampliar", prompt: "Collage: ampliar el lienzo",
            source: working.url, prefix: "collage-ampliar",
            onDone: { [weak self] url in
                self?.finishExpand(working, resultURL: url, plan: context.plan, state: state)
            },
            onFail: { [weak self] _ in self?.expanding = false }
        ) { () async throws -> OutpaintRequest in
            let prepared = try await Task.detached(priority: .userInitiated) { () throws -> (OutpaintRequest, CollageExpand.Plan) in
                guard let png = MaskFill.encode(image, format: .png)?.data else { throw ImageEncoder.EncodeError.encodeFailed }
                // La base se reduce lo necesario para que el lienzo pedido no pase de 4 MP.
                let side = CollageExpand.sendDimension(baseSize: baseSize, insets: insets)
                let encoded = try ImageEncoder.encode(data: png, maxDimension: side)
                guard let plan = CollageExpand.plan(baseSize: baseSize, insets: insets,
                                                    sentSize: CGSize(width: encoded.pixelWidth, height: encoded.pixelHeight))
                else { throw ImageEncoder.EncodeError.encodeFailed }
                let request = OutpaintRequest(inputImage: encoded.base64, width: plan.requestWidth, height: plan.requestHeight,
                                              prompt: prompt, offset: CGPoint(x: plan.offsetX, y: plan.offsetY),
                                              mode: .high, safetyTolerance: safety, outputFormat: .png)
                return (request, plan)
            }.value
            context.plan = prepared.1
            return prepared.0
        }
    }

    private func finishExpand(_ working: CollageBase, resultURL: URL, plan: CollageExpand.Plan?, state: AppState) {
        guard let plan else {
            expanding = false
            return
        }
        let original = working.cgImage
        Task {
            let composed = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard let result = Self.loadImage(resultURL) else { return nil }
                return CollageExpand.compose(result: result, original: original, plan: plan)
            }.value
            expanding = false
            guard let composed, base?.fileName == working.fileName else {
                state.alert = AppAlert(title: "El lienzo no se ha ampliado",
                                       message: composed == nil
                                           ? "No se ha podido leer el resultado de Ampliar."
                                           : "El fondo ha cambiado mientras se generaba. El resultado está en la tira, pero no se ha aplicado al collage.")
                return
            }
            pushUndo()
            let shift = CGPoint(x: plan.originX, y: plan.originY)
            // Las versiones anteriores del fondo recuerdan dónde quedan dentro del lienzo nuevo.
            baseHistory = baseHistory.map { version in
                var moved = version
                moved.offset = CGPoint(x: version.offset.x + shift.x, y: version.offset.y + shift.y)
                return moved
            }
            keepInHistory(working, offset: shift)
            // Las máscaras pendientes eran del lienzo anterior.
            pendingClean = nil
            base = CollageBase(url: working.url, cgImage: composed, title: "Fondo ampliado")
            layers = layers.map { layer in
                var moved = layer
                moved.quad = CollageExpand.shifted(layer.quad, by: plan)
                return moved
            }
            resolution = Self.suggestedResolution(for: CGSize(width: composed.width, height: composed.height), model: model)
            state.notice = "Lienzo ampliado a \(composed.width) × \(composed.height) px; las capas siguen en su sitio"
        }
    }
}

// MARK: - Goma

extension CollageModel {
    /// Empieza un trazo de goma o de recuperar en la capa seleccionada.
    func beginStroke() {
        guard brushMode != nil, let layer = selected else { return }
        let w = layer.original.width, h = layer.original.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        if let mask = layer.mask {
            ctx.draw(mask, in: rect)
        } else {
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(rect)
        }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        pushUndo()
        stroke = (layer.id, ctx, nil, .distantPast)
    }

    /// Pinta hasta `imagePoint` (en píxeles de la imagen de la capa, y hacia abajo) con radio en píxeles.
    func continueStroke(to imagePoint: CGPoint, radius: CGFloat) {
        guard var current = stroke, let mode = brushMode else { return }
        let ctx = current.context
        // El contexto cuenta la y desde abajo.
        let p = CGPoint(x: imagePoint.x, y: CGFloat(ctx.height) - imagePoint.y)
        let value: CGFloat = mode == .erase ? 0 : 1
        ctx.setStrokeColor(gray: value, alpha: 1)
        ctx.setFillColor(gray: value, alpha: 1)
        if let last = current.last {
            ctx.setLineWidth(radius * 2)
            ctx.move(to: last)
            ctx.addLine(to: p)
            ctx.strokePath()
        } else {
            ctx.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        }
        current.last = p
        // Vista previa como mucho ~30 veces por segundo.
        if Date().timeIntervalSince(current.lastPreview) > 0.033, let mask = ctx.makeImage(),
           let layer = layers.first(where: { $0.id == current.layerID }),
           let shown = CollageLayer.composite(layer.original, mask: mask) {
            update(current.layerID) { $0.setPreview(shown) }
            current.lastPreview = Date()
        }
        stroke = current
    }

    func endStroke() {
        guard let current = stroke else { return }
        stroke = nil
        let mask = current.context.makeImage()
        update(current.layerID) { $0.setMask(mask) }
    }

    /// Quita todo lo borrado con la goma.
    func clearMask(_ id: UUID) {
        edit(id) { $0.setMask(nil) }
    }

    // MARK: Lazo

    /// Vértices del lazo de la capa seleccionada (vacío si el lazo es de otra capa).
    var pendingLasso: [CGPoint] {
        guard let layer = selected, lassoLayerID == layer.id else { return [] }
        return lassoPoints
    }

    func addLassoPoint(_ imagePoint: CGPoint) {
        guard brushMode != nil, let layer = selected else { return }
        if lassoLayerID != layer.id {
            lassoLayerID = layer.id
            lassoPoints = []
        }
        lassoPoints.append(imagePoint)
    }

    func removeLastLassoPoint() {
        guard !lassoPoints.isEmpty else { return }
        lassoPoints.removeLast()
    }

    func cancelLasso() {
        lassoPoints = []
        lassoLayerID = nil
    }

    var canCloseLasso: Bool { pendingLasso.count >= 3 }

    /// Cierra el lazo y borra (Goma) o recupera (Recuperar) lo de dentro o lo de fuera. Un paso de deshacer.
    func closeLasso() {
        guard canCloseLasso, let mode = brushMode, let layer = selected else { return }
        let points = lassoPoints
        cancelLasso()
        guard let mask = LayerLasso.apply(mask: layer.mask, polygon: points,
                                          width: layer.original.width, height: layer.original.height,
                                          visible: mode == .restore, area: lassoArea) else { return }
        edit(layer.id) { $0.setMask(mask) }
    }
}

// MARK: - Proyectos guardados

/// Collage guardado (para la lista «Abrir»).
struct CollageProjectSummary: Identifiable, Equatable {
    let url: URL
    let name: String
    let modified: Date
    let layerCount: Int
    var id: URL { url }
    var preview: URL { url.appendingPathComponent("vista.jpg") }
}

extension CollageModel {
    var projectsFolder: URL {
        settings.outputFolder.appendingPathComponent("Collages", isDirectory: true)
            .appendingPathComponent("Proyectos", isDirectory: true)
    }

    static func defaultName(_ date: Date = Date()) -> String {
        "Collage " + date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    func rename(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        projectName = clean
        saveIfNeeded(force: true)
    }

    /// Guarda ya lo pendiente (al cambiar de collage o al abrir otro).
    func flushSave() {
        saveIfNeeded()
    }

    /// Guarda el collage en su carpeta si ha cambiado algo desde la última vez.
    func saveIfNeeded(force: Bool = false) {
        guard base != nil, stroke == nil else { return }
        if projectURL == nil {
            projectCreated = Date()
            if projectName.isEmpty { projectName = Self.defaultName(projectCreated) }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd_HHmmss"
            projectURL = projectsFolder.appendingPathComponent("collage_\(f.string(from: projectCreated))")
                .appendingPathExtension(CollageProjectFile.folderExtension)
        }
        guard let folder = projectURL, let snapshot = projectSnapshot() else { return }
        var file = snapshot.file
        let images = snapshot.images
        let signature = snapshot.signature
        guard force || signature != lastSavedSignature else { return }
        lastSavedSignature = signature
        file.modified = Date()

        let alreadyWritten = savedImages
        let toWrite = images.filter { !alreadyWritten.contains($0.name) }
        let keep = Set(images.map(\.name))
        savedImages = keep
        let flat = flattenSnapshot()
        let previous = saveChain
        saveChain = Task.detached(priority: .utility) { [file] in
            await previous?.value
            let preview = flat.flatMap { Self.preview(Self.flatten($0)) }
            Self.write(file: file, images: toWrite, keep: keep, preview: preview, to: folder)
        }
        Task { [weak self] in
            await self?.saveChain?.value
            self?.reloadRecentProjects()
        }
    }

    /// El collage tal como se guardaría ahora: el archivo del proyecto, las imágenes que necesita y
    /// una firma (sin la fecha) para saber si ha cambiado algo desde la última vez.
    private func projectSnapshot() -> (file: CollageProjectFile, images: [(name: String, image: CGImage)], signature: String)? {
        guard let base else { return nil }
        // Nombre de archivo por imagen: cambia solo si cambia la imagen (así no se reescribe todo).
        var images: [(name: String, image: CGImage)] = []
        // También la base: «base.png» fijo no se reescribía al cambiarla dentro de un proyecto.
        let baseName = base.fileName
        images.append((baseName, base.cgImage))
        for version in baseHistory { images.append((version.base.fileName, version.base.cgImage)) }
        var fileLayers: [CollageProjectFile.Layer] = []
        for layer in layers {
            let imageName = "capa-\(layer.id.uuidString.prefix(8))-\(layer.originalToken).png"
            images.append((imageName, layer.original))
            var maskName: String?
            if let mask = layer.mask {
                let name = "goma-\(layer.id.uuidString.prefix(8))-\(layer.maskToken).png"
                images.append((name, mask))
                maskName = name
            }
            var autoName: String?
            if let auto = layer.autoMask {
                let name = "auto-\(layer.id.uuidString.prefix(8))-\(layer.autoMaskToken).png"
                images.append((name, auto))
                autoName = name
            }
            fileLayers.append(.init(id: layer.id, source: layer.sourceURL.path, imageFile: imageName, maskFile: maskName,
                                    corners: layer.quad.cornerArrays, opacity: layer.opacity,
                                    visible: layer.isVisible, cutOut: layer.isCutOut,
                                    autoMaskFile: autoName, maskEdge: layer.maskEdge, maskFeather: layer.maskFeather,
                                    title: layer.title, fromBase: layer.isFromBase ? true : nil))
        }
        var file = CollageProjectFile(
            name: projectName, created: projectCreated, modified: Date(), baseFile: baseName,
            baseSource: base.url.path, extraPrompt: extraPrompt, resolution: resolution,
            sendOriginals: sendOriginals, layers: fileLayers,
            baseTitle: base.title,
            baseHistory: baseHistory.isEmpty ? nil : baseHistory.map {
                CollageProjectFile.BaseVersion(file: $0.base.fileName, title: $0.base.title,
                                               offsetX: Double($0.offset.x), offsetY: Double($0.offset.y))
            },
            keepBackground: keepBackground
        )
        // Firma sin la fecha: si nada ha cambiado, no se escribe.
        file.modified = .distantPast
        let signature = (try? file.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return (file, images, signature)
    }

    nonisolated private static func write(file: CollageProjectFile, images: [(name: String, image: CGImage)],
                                          keep: Set<String>, preview: CGImage?, to folder: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for item in images {
            writePNG(item.image, to: folder.appendingPathComponent(item.name))
        }
        if let preview { writeJPEG(preview, to: folder.appendingPathComponent("vista.jpg")) }
        if let data = try? file.encoded() {
            try? data.write(to: folder.appendingPathComponent(CollageProjectFile.fileName), options: .atomic)
        }
        // Borra imágenes que ya no usa ninguna capa.
        let existing = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in existing where name.hasSuffix(".png") && !keep.contains(name) {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    nonisolated private static func writePNG(_ image: CGImage, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    nonisolated private static func writeJPEG(_ image: CGImage, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        CGImageDestinationFinalize(dest)
    }

    /// Miniatura del collage para la lista de guardados.
    nonisolated private static func preview(_ full: CGImage?) -> CGImage? {
        guard let full else { return nil }
        let maxSide: CGFloat = 480
        let scale = min(1, maxSide / CGFloat(max(full.width, full.height)))
        let w = Int(CGFloat(full.width) * scale), h = Int(CGFloat(full.height) * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(full, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    func reloadRecentProjects() {
        let folder = projectsFolder
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        recentProjects = dirs
            .filter { $0.pathExtension == CollageProjectFile.folderExtension }
            .compactMap { dir -> CollageProjectSummary? in
                guard let data = try? Data(contentsOf: dir.appendingPathComponent(CollageProjectFile.fileName)),
                      let file = try? CollageProjectFile.decode(data) else { return nil }
                return CollageProjectSummary(url: dir, name: file.name, modified: file.modified, layerCount: file.layers.count)
            }
            .sorted { $0.modified > $1.modified }
    }

    /// Abre un collage guardado (el actual queda guardado antes).
    func open(_ summary: CollageProjectSummary, state: AppState) {
        flushSave()
        cancelTextSplit()
        forgetRoomCamera()
        let folder = summary.url
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(CollageProjectFile.fileName)),
              let file = try? CollageProjectFile.decode(data),
              let baseImage = Self.loadImage(folder.appendingPathComponent(file.baseFile)) else {
            state.alert = AppAlert(title: "No se ha podido abrir el collage",
                                   message: "Faltan archivos en «\(summary.name)».")
            return
        }
        var loaded: [CollageLayer] = []
        var missing = 0
        for item in file.layers {
            guard let image = Self.loadImage(folder.appendingPathComponent(item.imageFile)),
                  let quad = item.quad else { missing += 1; continue }
            let mask = item.maskFile.flatMap { Self.loadImage(folder.appendingPathComponent($0), gray: true) }
            let auto = item.autoMaskFile.flatMap { Self.loadImage(folder.appendingPathComponent($0), gray: true) }
            loaded.append(CollageLayer(id: item.id, sourceURL: URL(fileURLWithPath: item.source), original: image,
                                       mask: mask, quad: quad, opacity: item.opacity,
                                       isVisible: item.visible, isCutOut: item.cutOut,
                                       autoMask: auto, maskEdge: item.maskEdge ?? 0, maskFeather: item.maskFeather ?? 1,
                                       title: item.title, isFromBase: item.fromBase ?? false))
        }
        let baseURL = file.baseSource.map { URL(fileURLWithPath: $0) } ?? folder.appendingPathComponent(file.baseFile)
        // Conserva el nombre con el que está guardada («base.png» en collages de versiones anteriores):
        // no hace falta reescribirla hasta que cambie.
        base = CollageBase(url: baseURL, cgImage: baseImage, fileName: file.baseFile, title: file.baseTitle)
        baseHistory = (file.baseHistory ?? []).compactMap { saved -> CollageBaseVersion? in
            guard let image = Self.loadImage(folder.appendingPathComponent(saved.file)) else { return nil }
            return CollageBaseVersion(base: CollageBase(url: baseURL, cgImage: image, fileName: saved.file, title: saved.title),
                                      offset: CGPoint(x: saved.offsetX, y: saved.offsetY))
        }
        layers = loaded
        selectedID = nil
        brushMode = nil
        split = nil
        inpaint = nil
        expand = nil
        pendingClean = nil
        extraPrompt = file.extraPrompt
        splitPrompt = ""
        inpaintPrompt = ""
        expandPrompt = ""
        resolution = model.convertResolution(file.resolution, forEdit: true)
        sendOriginals = file.sendOriginals
        keepBackground = file.keepBackground ?? true
        undoStack = []
        redoStack = []
        updateUndoFlags()
        projectURL = folder
        projectName = file.name
        projectCreated = file.created
        // Al guardar de nuevo se reescriben las capas con nombres nuevos y se borran los antiguos.
        savedImages = Set([file.baseFile] + baseHistory.map(\.base.fileName))
        // Abrir no es modificar: solo se guarda (y cambia la fecha) cuando se toque algo.
        lastSavedSignature = projectSnapshot()?.signature
        if missing > 0 {
            state.alert = AppAlert(title: "Collage abierto con avisos",
                                   message: "No se han podido cargar \(missing) capa(s) de «\(file.name)».")
        }
    }

    func revealProjectInFinder() {
        guard let projectURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([projectURL])
    }

    func deleteProject(_ summary: CollageProjectSummary) {
        if summary.url == projectURL { projectURL = nil; lastSavedSignature = nil; savedImages = [] }
        NSWorkspace.shared.recycle([summary.url]) { [weak self] _, _ in
            Task { @MainActor in self?.reloadRecentProjects() }
        }
    }

    nonisolated private static func loadImage(_ url: URL, gray: Bool = false) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        guard gray else { return image }
        // La máscara tiene que ser gris sin alfa para recortar.
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }
}

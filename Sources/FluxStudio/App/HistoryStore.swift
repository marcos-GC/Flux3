import AppKit
import FluxCore
import Foundation

/// Lista de resultados guardados en la carpeta de salida.
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var items: [StoredResult] = [] {
        didSet { rebuildIndex() }
    }
    /// Índice por archivo: evita recorrer toda la lista por cada miniatura visible.
    private var byURL: [URL: StoredResult] = [:]
    /// Todo lo guardado agrupado por día, lo más reciente primero (se calcula al cambiar la lista).
    private(set) var itemsByDay: [DayGroup] = []
    @Published private(set) var isLoading = false
    /// Lo que se ha generado o abierto desde el Historial en esta sesión (la tira del Estudio).
    @Published private(set) var sessionURLs: Set<URL> = []

    private let settings: SettingsStore
    private var loadedFolder: URL?
    /// Solo cuenta la última lectura pedida (si se cambia de carpeta a media lectura).
    private var loadGeneration = 0
    private var loadingFolder: URL?

    init(settings: SettingsStore) {
        self.settings = settings
    }

    /// Vuelve a leer la carpeta (si `force` o si ha cambiado la carpeta de salida).
    func reload(force: Bool = false) {
        let base = settings.outputFolder
        guard force || loadedFolder != base else { return }
        // Ya se está leyendo esa carpeta: no se empieza otra vez.
        if !force, isLoading, loadingFolder == base { return }
        loadingFolder = base
        isLoading = true
        let firstLoad = loadedFolder != base
        loadGeneration += 1
        let generation = loadGeneration
        Task {
            if firstLoad {
                // Primero solo los últimos días: la tira aparece al instante aunque haya miles.
                let recent = await Task.detached(priority: .userInitiated) {
                    ResultStore.loadRecent(base: base, days: 3)
                }.value
                guard generation == loadGeneration else { return }
                if !recent.isEmpty { items = merged(recent, base: base) }
            }
            let loaded = await Task.detached(priority: .userInitiated) { ResultStore.loadAll(base: base) }.value
            guard generation == loadGeneration else { return }
            items = merged(loaded, base: base)
            loadedFolder = base
            loadingFolder = nil
            isLoading = false
        }
    }

    /// Lo leído del disco más lo que se haya guardado mientras se leía (para no perderlo).
    private func merged(_ loaded: [StoredResult], base: URL) -> [StoredResult] {
        let known = Set(loaded.map(\.fileURL))
        let pending = items.filter { sessionURLs.contains($0.fileURL) && !known.contains($0.fileURL)
            && $0.fileURL.path.hasPrefix(base.path)
            && FileManager.default.fileExists(atPath: $0.fileURL.path) }
        guard !pending.isEmpty else { return loaded }
        return (loaded + pending).sorted { $0.record.createdAt > $1.record.createdAt }
    }

    func add(_ result: StoredResult) {
        items.insert(result, at: 0)
        sessionURLs.insert(result.fileURL)
    }

    /// Añade a la tira de esta sesión un resultado guardado (p. ej. abierto desde el Historial).
    func includeInSession(_ url: URL) {
        guard !sessionURLs.contains(url), contains(url) else { return }
        sessionURLs.insert(url)
    }

    /// Resultados de esta sesión, lo más reciente arriba.
    var sessionItems: [StoredResult] {
        items.filter { sessionURLs.contains($0.fileURL) }
    }

    func isFavorite(_ url: URL) -> Bool {
        byURL[url]?.record.isFavorite ?? false
    }

    /// Marca o desmarca la estrella y lo guarda en el .json del resultado.
    func toggleFavorite(_ url: URL) {
        guard let index = items.firstIndex(where: { $0.fileURL == url }) else { return }
        var result = items[index]
        result.record.favorite = result.record.isFavorite ? nil : true
        items[index] = result
        let record = result.record, metadataURL = result.metadataURL
        Task.detached(priority: .utility) {
            try? ResultStore.updateRecord(record, metadataURL: metadataURL)
        }
    }

    /// Todo lo guardado agrupado por día, lo más reciente primero (la tira de la derecha).
    struct DayGroup: Identifiable {
        let day: Date
        var items: [StoredResult]
        var id: Date { day }
    }

    private func rebuildIndex() {
        byURL = Dictionary(items.map { ($0.fileURL, $0) }, uniquingKeysWith: { first, _ in first })
        itemsByDay = Self.groupByDay(items)
        // Lo último que costó cada herramienta (los elementos van del más reciente al más antiguo).
        var costs: [String: Double] = [:]
        for item in items {
            guard let cost = item.record.cost, cost > 0 else { continue }
            if costs[item.record.model] == nil { costs[item.record.model] = cost }
            // Editar, Collage e Inpaint cuestan distinto según el modelo de imagen (su endpoint).
            let key = Self.costKey(model: item.record.model, endpoint: item.record.endpoint)
            if costs[key] == nil { costs[key] = cost }
        }
        lastCosts = costs
    }

    private var lastCosts: [String: Double] = [:]

    private static func costKey(model: String, endpoint: String) -> String { model + "\u{1F}" + endpoint }

    /// Créditos que costó la última petición hecha con esa herramienta o modelo (como figura en el
    /// Historial: «Borrar», «Ampliar», «FLUX 3.1 Image»…); nil si no hay ninguna. Con `endpoint`,
    /// solo cuentan las hechas con ese mismo modelo de imagen.
    func lastCost(model: String, endpoint: String? = nil) -> Double? {
        guard let endpoint else { return lastCosts[model] }
        return lastCosts[Self.costKey(model: model, endpoint: endpoint)]
    }

    /// Agrupa por día una lista ya ordenada de más reciente a más antigua.
    static func groupByDay(_ items: [StoredResult]) -> [DayGroup] {
        let calendar = Calendar.current
        var groups: [DayGroup] = []
        for item in items {
            let day = calendar.startOfDay(for: item.record.createdAt)
            if groups.last?.day == day {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append(DayGroup(day: day, items: [item]))
            }
        }
        return groups
    }

    /// Resultado guardado de un archivo (nil si se abrió desde el Mac y no es de la app).
    func item(for url: URL?) -> StoredResult? {
        guard let url else { return nil }
        return byURL[url]
    }

    func record(for url: URL?) -> GenerationRecord? {
        item(for: url)?.record
    }

    func contains(_ url: URL) -> Bool { byURL[url] != nil }

    /// Mueve el archivo y su .json a la Papelera (se pueden recuperar desde la Papelera de macOS).
    func moveToTrash(_ result: StoredResult) {
        NSWorkspace.shared.recycle([result.fileURL, result.metadataURL]) { _, _ in }
        items.removeAll { $0.id == result.id }
        sessionURLs.remove(result.fileURL)
    }

    /// Nombres de modelo presentes, para el filtro.
    var models: [String] {
        Array(Set(items.map { ToolNames.display($0.record.model) })).sorted()
    }
}

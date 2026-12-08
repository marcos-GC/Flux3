import AppKit
import FluxCore
import Foundation

/// Apariencia de la app: la del sistema, o forzada a clara u oscura.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "Sistema"
        case .light: return "Claro"
        case .dark: return "Oscuro"
        }
    }
    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum OutputFormat: String, CaseIterable, Identifiable {
    case jpeg, png, webp
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

/// Preferencias guardadas en UserDefaults. La API key NO va aquí: va al Llavero.
@MainActor
final class SettingsStore: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var region: APIRegion {
        didSet { defaults.set(region.rawValue, forKey: Keys.region) }
    }
    @Published var outputFolder: URL {
        didSet { defaults.set(outputFolder.path, forKey: Keys.outputFolder) }
    }
    @Published var defaultFormat: OutputFormat {
        didSet { defaults.set(defaultFormat.rawValue, forKey: Keys.format) }
    }
    @Published var defaultSafety: Int {
        didSet { defaults.set(defaultSafety, forKey: Keys.safety) }
    }
    @Published var defaultImageCount: Int {
        didSet { defaults.set(defaultImageCount, forKey: Keys.count) }
    }
    /// Claro, oscuro o como el sistema. Se aplica a toda la app (ventanas, menús y diálogos).
    @Published var appearance: AppAppearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            NSApplication.shared.appearance = appearance.nsAppearance
        }
    }
    /// Modelo de imagen (FLUX 3 o FLUX 3.1). Al cambiarlo se reajustan las opciones de todas las
    /// herramientas, el mejorador de prompts y el asistente.
    @Published var imageModel: ImageModel {
        didSet {
            defaults.set(imageModel.rawValue, forKey: Keys.imageModel)
            // Se recuerda el último modelo de FLUX para volver a él desde Nano Banana.
            if imageModel.provider == .flux, lastFluxModel != imageModel { lastFluxModel = imageModel }
        }
    }
    /// Último modelo de FLUX usado: al pasar de Nano Banana a FLUX se vuelve a este.
    @Published private(set) var lastFluxModel: ImageModel {
        didSet { defaults.set(lastFluxModel.rawValue, forKey: Keys.lastFluxModel) }
    }
    /// Motor de imagen elegido en la barra lateral: FLUX (BFL) o Nano Banana (Google).
    var provider: ImageModel.Provider {
        get { imageModel.provider }
        set {
            guard newValue != imageModel.provider else { return }
            imageModel = newValue == .flux ? lastFluxModel : .nanoBanana3
        }
    }
    @Published private(set) var hasAPIKey: Bool
    @Published private(set) var hasAnthropicKey: Bool
    @Published private(set) var hasFalKey: Bool
    @Published private(set) var hasGoogleKey: Bool

    private enum Keys {
        static let region = "region"
        static let outputFolder = "outputFolder"
        static let format = "defaultFormat"
        static let safety = "defaultSafety"
        static let count = "defaultImageCount"
        static let appearance = "appearance"
        static let imageModel = "imageModel"
        static let lastFluxModel = "lastFluxModel"
    }

    static var standardOutputFolder: URL {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        return pictures.appendingPathComponent("FLUX Studio", isDirectory: true)
    }

    init() {
        region = APIRegion(rawValue: defaults.string(forKey: Keys.region) ?? "") ?? .eu
        if let path = defaults.string(forKey: Keys.outputFolder), !path.isEmpty {
            outputFolder = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            outputFolder = Self.standardOutputFolder
        }
        defaultFormat = OutputFormat(rawValue: defaults.string(forKey: Keys.format) ?? "") ?? .jpeg
        defaultSafety = defaults.object(forKey: Keys.safety) as? Int ?? SafetyTolerance.defaultValue
        let count = defaults.integer(forKey: Keys.count)
        defaultImageCount = (1...4).contains(count) ? count : 1
        // La app nació solo en claro: quien no haya elegido nada la sigue viendo igual.
        let appearance = AppAppearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .light
        self.appearance = appearance
        NSApplication.shared.appearance = appearance.nsAppearance
        let model = ImageModel(rawValue: defaults.string(forKey: Keys.imageModel) ?? "") ?? .default
        imageModel = model
        let lastFlux = ImageModel(rawValue: defaults.string(forKey: Keys.lastFluxModel) ?? "")
        lastFluxModel = model.provider == .flux ? model : (lastFlux?.provider == .flux ? lastFlux! : .default)
        // Al abrir la app solo se comprueba que exista la clave, sin leerla:
        // así macOS no pide la contraseña del Llavero al arrancar.
        hasAPIKey = KeychainService.hasAPIKey()
        hasAnthropicKey = KeychainService.hasAPIKey(account: KeychainService.anthropicAccount)
        hasFalKey = KeychainService.hasAPIKey(account: KeychainService.falAccount)
        hasGoogleKey = KeychainService.hasAPIKey(account: KeychainService.googleAccount)
    }

    // MARK: Claves (Llavero)

    /// Las claves que guarda la app.
    enum KeyAccount: Hashable {
        case bfl, anthropic, fal, google
        var keychainAccount: String {
            switch self {
            case .bfl: return KeychainService.bflAccount
            case .anthropic: return KeychainService.anthropicAccount
            case .fal: return KeychainService.falAccount
            case .google: return KeychainService.googleAccount
            }
        }
    }

    /// Lo que se sabe de cada clave en esta sesión. Se lee del Llavero una sola vez y se guarda
    /// en memoria (nunca en disco). `.some(nil)` = se intentó leer y no se pudo (p. ej. se denegó).
    private var loadedKeys: [KeyAccount: String?] = [:]
    private var keyLoads: [KeyAccount: Task<Void, Never>] = [:]

    private func hasKey(_ account: KeyAccount) -> Bool {
        switch account {
        case .bfl: return hasAPIKey
        case .anthropic: return hasAnthropicKey
        case .fal: return hasFalKey
        case .google: return hasGoogleKey
        }
    }

    /// `true` si ya se puede pedir la clave (o el cliente) sin tocar el Llavero: está en memoria,
    /// ya se intentó leer, o no hay ninguna guardada.
    func keyLoaded(_ account: KeyAccount) -> Bool {
        loadedKeys[account] != nil || !hasKey(account)
    }

    /// Lee la clave del Llavero FUERA del hilo principal. La primera vez macOS puede mostrar su
    /// diálogo de permiso: mientras está abierto la ventana sigue respondiendo.
    func ensureKey(_ account: KeyAccount) async {
        guard !keyLoaded(account) else { return }
        if let running = keyLoads[account] {
            await running.value
            return
        }
        let name = account.keychainAccount
        let task = Task { [weak self] in
            let value = await Task.detached(priority: .userInitiated) {
                KeychainService.loadAPIKey(account: name)
            }.value
            self?.loadedKeys[account] = .some(value)
            self?.keyLoads[account] = nil
        }
        keyLoads[account] = task
        await task.value
    }

    /// Igual que `ensureKey`, para código que no es asíncrono: avisa al terminar (haya clave o no).
    func loadKey(_ account: KeyAccount, then: @escaping @MainActor () -> Void) {
        Task { [weak self] in
            await self?.ensureKey(account)
            then()
        }
    }

    /// La clave en memoria. Si se intentó leer y falló, se olvida el intento para que la próxima
    /// acción vuelva a pedirla al Llavero. Solo lee en este hilo si nadie llamó antes a `ensureKey`.
    private func key(_ account: KeyAccount) -> String? {
        if let known = loadedKeys[account] {
            if let value = known, !value.isEmpty { return value }
            loadedKeys[account] = nil
            return nil
        }
        guard hasKey(account) else { return nil }
        let value = KeychainService.loadAPIKey(account: account.keychainAccount)
        if let value, !value.isEmpty { loadedKeys[account] = .some(value) }
        return value
    }

    // MARK: API key de Google (Gemini) para Nano Banana 3

    func saveGoogleKey(_ key: String) throws {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        try KeychainService.saveAPIKey(clean, account: KeychainService.googleAccount)
        loadedKeys[.google] = .some(clean)
        hasGoogleKey = true
    }

    func deleteGoogleKey() {
        KeychainService.deleteAPIKey(account: KeychainService.googleAccount)
        loadedKeys[.google] = nil
        hasGoogleKey = false
    }

    /// Cliente de la API de Gemini listo para usar, o error si falta la clave.
    func makeGoogleClient() throws -> GoogleClient {
        guard let key = key(.google), !key.isEmpty else { throw GoogleError.missingAPIKey }
        return GoogleClient(apiKey: key)
    }

    // MARK: Cliente según quién sirve el endpoint

    /// Con qué se envía un trabajo: BFL (envío + sondeo + descarga) o Google (una llamada).
    enum JobClient: @unchecked Sendable {
        case bfl(BFLClient)
        case google(GoogleClient)
    }

    /// La clave que hace falta para ese endpoint.
    func keyAccount(for endpoint: BFLEndpoint) -> KeyAccount { endpoint.isGoogle ? .google : .bfl }

    /// `true` si hay clave guardada para el modelo de imagen elegido.
    var hasImageKey: Bool { imageModel.isGoogle ? hasGoogleKey : hasAPIKey }

    func makeJobClient(for endpoint: BFLEndpoint) throws -> JobClient {
        endpoint.isGoogle ? .google(try makeGoogleClient()) : .bfl(try makeClient())
    }

    // MARK: API key de fal.ai (para separar en capas por texto en el Collage)

    func saveFalKey(_ key: String) throws {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        try KeychainService.saveAPIKey(clean, account: KeychainService.falAccount)
        loadedKeys[.fal] = .some(clean)
        hasFalKey = true
    }

    func deleteFalKey() {
        KeychainService.deleteAPIKey(account: KeychainService.falAccount)
        loadedKeys[.fal] = nil
        hasFalKey = false
    }

    /// Cliente de fal.ai listo para usar, o error si falta la clave.
    func makeFalClient() throws -> FalClient {
        guard let key = key(.fal), !key.isEmpty else { throw FalError.missingAPIKey }
        return FalClient(apiKey: key)
    }

    // MARK: API key de Anthropic (para «Mejorar» prompts con Claude Haiku)

    func saveAnthropicKey(_ key: String) throws {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        try KeychainService.saveAPIKey(clean, account: KeychainService.anthropicAccount)
        loadedKeys[.anthropic] = .some(clean)
        hasAnthropicKey = true
    }

    func deleteAnthropicKey() {
        KeychainService.deleteAPIKey(account: KeychainService.anthropicAccount)
        loadedKeys[.anthropic] = nil
        hasAnthropicKey = false
    }

    func anthropicKey() throws -> String {
        guard let key = key(.anthropic), !key.isEmpty else { throw PromptEnhancer.EnhanceError.missingKey }
        return key
    }

    // MARK: API key de BFL

    func saveAPIKey(_ key: String) throws {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        try KeychainService.saveAPIKey(clean)
        loadedKeys[.bfl] = .some(clean)
        hasAPIKey = true
    }

    func deleteAPIKey() {
        KeychainService.deleteAPIKey()
        loadedKeys[.bfl] = nil
        hasAPIKey = false
    }

    /// Formato de salida de FLUX 3.1 Image (solo admite JPEG o PNG): PNG si es el formato por defecto.
    var imageOutputFormat: ToolOutputFormat { defaultFormat == .png ? .png : .jpeg }

    /// Cliente listo para usar, o error si falta la clave.
    func makeClient() throws -> BFLClient {
        guard let key = key(.bfl), !key.isEmpty else { throw BFLError.missingAPIKey }
        return BFLClient(apiKey: key, region: region)
    }
}

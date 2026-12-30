import AppKit
import FluxCore
import Foundation

/// Buscar actualizaciones desde la app: mira la versión publicada en GitHub y, si es más nueva,
/// descarga el instalador y lo abre. La instalación la hace el instalador de macOS (pide la
/// contraseña del Mac y cierra la app él solo).
@MainActor
final class UpdateModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(AppRelease)
        case downloading(AppRelease)
        /// Instalador descargado y abierto.
        case installerOpened(AppRelease)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    /// Mirar si hay versión nueva al abrir la app.
    @Published var checksAtLaunch: Bool {
        didSet { UserDefaults.standard.set(checksAtLaunch, forKey: Self.launchKey) }
    }

    private static let launchKey = "updates.checkAtLaunch"
    private var didLaunchCheck = false

    init() {
        checksAtLaunch = UserDefaults.standard.object(forKey: Self.launchKey) as? Bool ?? true
    }

    /// Versión instalada; nil si se ejecuta fuera de un .app (desarrollo).
    var installedVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    var isAvailable: Bool {
        if case .available = phase { return true }
        return false
    }

    var isBusy: Bool {
        switch phase {
        case .checking, .downloading: return true
        default: return false
        }
    }

    /// Una vez por arranque y sin molestar: si falla (sin red…), no se dice nada.
    func checkAtLaunchIfNeeded() {
        guard !didLaunchCheck else { return }
        didLaunchCheck = true
        guard checksAtLaunch, installedVersion != nil else { return }
        check(silent: true)
    }

    func check(silent: Bool = false) {
        guard !isBusy else { return }
        guard let installed = installedVersion else {
            if !silent { phase = .failed("Esta copia es de desarrollo y no tiene número de versión.") }
            return
        }
        phase = .checking
        Task {
            do {
                var request = URLRequest(url: AppUpdate.releaseAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    throw AppUpdateError.http(http.statusCode)
                }
                let release = try AppUpdate.parseRelease(data)
                phase = AppUpdate.isNewer(release.version, than: installed) ? .available(release) : .upToDate
            } catch {
                phase = silent ? .idle : .failed(error.localizedDescription)
            }
        }
    }

    /// Descarga el instalador, comprueba su huella y lo abre.
    func downloadAndInstall() {
        guard case .available(let release) = phase else { return }
        phase = .downloading(release)
        Task {
            do {
                let (data, response) = try await URLSession.shared.data(from: release.installerURL)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    throw AppUpdateError.http(http.statusCode)
                }
                try AppUpdate.verify(data, sha256: release.sha256)
                let folder = FileManager.default.temporaryDirectory
                    .appendingPathComponent("FLUX-Studio-\(release.version)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appendingPathComponent("Instalar FLUX Studio.pkg")
                try data.write(to: file, options: .atomic)
                guard NSWorkspace.shared.open(file) else {
                    throw CocoaError(.fileReadUnknown)
                }
                phase = .installerOpened(release)
            } catch {
                phase = .failed("No se ha podido descargar la actualización. \(error.localizedDescription)")
            }
        }
    }
}

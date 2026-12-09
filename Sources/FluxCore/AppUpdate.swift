import CryptoKit
import Foundation

/// Versión publicada de la app (la «ultima» de Releases en GitHub), con su instalador .pkg.
public struct AppRelease: Equatable, Sendable {
    public let version: String
    public let installerURL: URL
    /// Huella SHA-256 del instalador en hexadecimal, si GitHub la da.
    public let sha256: String?
    public let size: Int

    public init(version: String, installerURL: URL, sha256: String?, size: Int) {
        self.version = version
        self.installerURL = installerURL
        self.sha256 = sha256
        self.size = size
    }
}

public enum AppUpdateError: LocalizedError, Equatable {
    case noVersion
    case noInstaller
    case untrustedURL
    case checksumMismatch
    case http(Int)

    public var errorDescription: String? {
        switch self {
        case .noVersion: return "La versión publicada no indica su número. Vuelve a intentarlo cuando se publique la siguiente."
        case .noInstaller: return "La versión publicada no trae el instalador."
        case .untrustedURL: return "El instalador no está en el repositorio de FLUX Studio: no se descarga."
        case .checksumMismatch: return "El instalador descargado no coincide con el publicado. No se ha abierto."
        case .http(let code): return "GitHub ha respondido con un error (\(code)). Prueba de nuevo dentro de un rato."
        }
    }
}

/// Buscar actualizaciones: lee la versión publicada y decide si es más nueva que la instalada.
public enum AppUpdate {
    public static let repository = "marcos-GC/Flux3"
    public static let installerName = "Instalar-FLUX-Studio.pkg"
    public static let releaseAPI = URL(string: "https://api.github.com/repos/\(repository)/releases/tags/ultima")!

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
            let digest: String?
            let size: Int?
        }
        let name: String?
        let body: String?
        let assets: [Asset]
    }

    /// Interpreta la respuesta de la API de GitHub para la versión publicada.
    public static func parseRelease(_ data: Data) throws -> AppRelease {
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard let version = version(in: release.body ?? "") ?? version(in: release.name ?? "") else {
            throw AppUpdateError.noVersion
        }
        guard let asset = release.assets.first(where: { $0.name == installerName }),
              let url = URL(string: asset.browser_download_url) else {
            throw AppUpdateError.noInstaller
        }
        guard isTrusted(url) else { throw AppUpdateError.untrustedURL }
        let digest = asset.digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)).lowercased() : nil }
        return AppRelease(version: version, installerURL: url, sha256: digest, size: asset.size ?? 0)
    }

    /// Solo se descarga de las Releases del repositorio de la app, por HTTPS.
    public static func isTrusted(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com"
            && url.path.hasPrefix("/\(repository)/releases/download/")
    }

    /// Primer número de versión «a.b.c» que aparece en un texto.
    public static func version(in text: String) -> String? {
        guard let range = text.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression) else { return nil }
        return String(text[range])
    }

    /// Compara número a número («0.1.130» es más nueva que «0.1.99»).
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = numbers(candidate), b = numbers(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    }

    /// Comprueba la huella del instalador descargado. Sin huella publicada no hay nada que comparar.
    public static func verify(_ data: Data, sha256 expected: String?) throws {
        guard let expected else { return }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actual == expected.lowercased() else { throw AppUpdateError.checksumMismatch }
    }
}

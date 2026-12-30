import XCTest
@testable import FluxCore

final class AppUpdateTests: XCTestCase {
    private func release(body: String, asset: String = "Instalar-FLUX-Studio.pkg",
                         url: String = "https://github.com/marcos-GC/Flux3/releases/download/ultima/Instalar-FLUX-Studio.pkg",
                         digest: String? = "sha256:ABCDEF") -> Data {
        let digestField = digest.map { "\"digest\": \"\($0)\"," } ?? ""
        return Data("""
        {"name": "FLUX Studio (última versión)", "body": "\(body)",
         "assets": [{"name": "FLUX-Studio.dmg", "browser_download_url": "https://github.com/marcos-GC/Flux3/releases/download/ultima/FLUX-Studio.dmg", "size": 9},
                    {"name": "\(asset)", \(digestField) "browser_download_url": "\(url)", "size": 7311714}]}
        """.utf8)
    }

    func testParsesVersionInstallerAndDigest() throws {
        let parsed = try AppUpdate.parseRelease(release(body: "Versión 0.1.131. Instalador generado desde el commit abc1234."))
        XCTAssertEqual(parsed.version, "0.1.131")
        XCTAssertEqual(parsed.installerURL.lastPathComponent, "Instalar-FLUX-Studio.pkg")
        XCTAssertEqual(parsed.sha256, "abcdef")
        XCTAssertEqual(parsed.size, 7_311_714)
    }

    func testReleaseWithoutVersionOrInstallerFails() {
        XCTAssertThrowsError(try AppUpdate.parseRelease(release(body: "Instalador generado desde el commit d0441a3."))) {
            XCTAssertEqual($0 as? AppUpdateError, .noVersion)
        }
        XCTAssertThrowsError(try AppUpdate.parseRelease(release(body: "Versión 0.1.131.", asset: "otro.pkg"))) {
            XCTAssertEqual($0 as? AppUpdateError, .noInstaller)
        }
    }

    func testOnlyDownloadsFromTheAppRepository() {
        XCTAssertThrowsError(try AppUpdate.parseRelease(
            release(body: "Versión 0.1.131.", url: "https://example.com/Instalar-FLUX-Studio.pkg"))) {
            XCTAssertEqual($0 as? AppUpdateError, .untrustedURL)
        }
        XCTAssertFalse(AppUpdate.isTrusted(URL(string: "http://github.com/marcos-GC/Flux3/releases/download/ultima/a.pkg")!))
        XCTAssertFalse(AppUpdate.isTrusted(URL(string: "https://github.com/otro/Flux3/releases/download/ultima/a.pkg")!))
    }

    func testVersionComparisonIsNumeric() {
        XCTAssertTrue(AppUpdate.isNewer("0.1.130", than: "0.1.99"))
        XCTAssertTrue(AppUpdate.isNewer("0.2.0", than: "0.1.500"))
        XCTAssertFalse(AppUpdate.isNewer("0.1.130", than: "0.1.130"))
        XCTAssertFalse(AppUpdate.isNewer("0.1.129", than: "0.1.130"))
        XCTAssertTrue(AppUpdate.isNewer("1.0", than: "0.9.9"))
    }

    func testChecksumVerification() throws {
        let data = Data("hola".utf8)
        // sha256("hola")
        let digest = "b221d9dbb083a7f33428d7c2a3c3198ae925614d70210e28716ccaa7cd4ddb79"
        XCTAssertNoThrow(try AppUpdate.verify(data, sha256: digest))
        XCTAssertNoThrow(try AppUpdate.verify(data, sha256: digest.uppercased()))
        XCTAssertNoThrow(try AppUpdate.verify(data, sha256: nil))
        XCTAssertThrowsError(try AppUpdate.verify(Data("otra".utf8), sha256: digest)) {
            XCTAssertEqual($0 as? AppUpdateError, .checksumMismatch)
        }
    }
}

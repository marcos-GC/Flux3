import AppKit
import CoreText
import SwiftUI

/// Tipografía de la app: Geist (Vercel) para la interfaz e IBM Plex Mono para cifras y etiquetas,
/// las mismas familias que usa FLUX Studio de BFL (ambas con licencia OFL). Los .ttf van en «FLUX Studio.app/Contents/Resources/Fonts» (los copia build_app.sh)
/// y se registran al arrancar. Si no están (p. ej. con `swift run`), se usa la del sistema.
enum AppFonts {
    /// Nombre PostScript de cada archivo («Geist-Medium» → el que haya registrado el sistema).
    private static var names: [String: String] = [:]

    /// Registra las fuentes de la app. Se llama una vez, al arrancar.
    static func register() {
        for url in fontURLs() {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            let file = url.deletingPathExtension().lastPathComponent
            if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
               let first = descriptors.first,
               let name = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String {
                names[file] = name
            }
        }
    }

    private static func fontURLs() -> [URL] {
        var folders: [URL] = []
        if let resources = Bundle.main.resourceURL { folders.append(resources.appendingPathComponent("Fonts")) }
        // `swift run` desde la carpeta del proyecto.
        folders.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Fonts"))
        for folder in folders {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            let fonts = files.filter { ["ttf", "otf"].contains($0.pathExtension.lowercased()) }
            if !fonts.isEmpty { return fonts }
        }
        return []
    }

    static func name(_ file: String) -> String? { names[file] }

    static func sansFile(for weight: Font.Weight) -> String {
        switch weight {
        case .medium: return "Geist-Medium"
        case .semibold: return "Geist-SemiBold"
        case .bold, .heavy, .black: return "Geist-Bold"
        default: return "Geist-Regular"
        }
    }

    static func monoFile(for weight: Font.Weight) -> String {
        weight == .regular || weight == .light || weight == .thin || weight == .ultraLight
            ? "IBMPlexMono-Regular" : "IBMPlexMono-Medium"
    }
}

extension Font {
    /// Texto de la interfaz (Geist). Mismos parámetros que `.system(size:weight:)`.
    static func ui(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        guard let name = AppFonts.name(AppFonts.sansFile(for: weight)) else {
            return .system(size: size, weight: weight)
        }
        return .custom(name, fixedSize: size)
    }

    /// Cifras, medidas y etiquetas técnicas (IBM Plex Mono, la de FLUX Studio de BFL).
    static func mono(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        guard let name = AppFonts.name(AppFonts.monoFile(for: weight)) else {
            return .system(size: size, weight: weight, design: .monospaced)
        }
        return .custom(name, fixedSize: size)
    }
}

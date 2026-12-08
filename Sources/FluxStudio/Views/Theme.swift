import AppKit
import FluxCore
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension Color {
    /// Color que cambia con la apariencia (clara u oscura) de la ventana.
    init(light: UInt32, dark: UInt32, lightOpacity: Double = 1, darkOpacity: Double = 1) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: CGFloat(isDark ? darkOpacity : lightOpacity)
            )
        })
    }
}

/// Paleta de la app, en claro y en oscuro (se elige en Ajustes → Apariencia).
/// Tomada de FLUX Studio de BFL (flux.bfl.ai): crema cálido con texto casi negro verdoso
/// en claro, y grises neutros en oscuro.
enum Theme {
    /// Fondo de la ventana (--background).
    static let background = Color(light: 0xF8F7F2, dark: 0x141414)
    /// Barra lateral (--sidebar).
    static let sidebar = Color(light: 0xF2F0E9, dark: 0x0F0F0F)
    /// Tarjetas, barras y cajas flotantes (--card).
    static let surface = Color(light: 0xFDFDFC, dark: 0x1C1C1C)
    static let border = Color(light: 0xE6E3D6, dark: 0x2B2B2B)
    static let textPrimary = Color(light: 0x07130E, dark: 0xFAFAFA)
    static let textSecondary = Color(light: 0x5C6660, dark: 0xA3A3A3)
    /// Botón principal y elemento elegido (casi negro en claro, casi blanco en oscuro).
    static let action = Color(light: 0x07130E, dark: 0xFAFAFA)
    /// Texto e iconos encima de `action`.
    static let onAction = Color(light: 0xF9F9F5, dark: 0x0A0A0A)
    /// Relleno de chips, campos y botones secundarios.
    static let control = Color(light: 0xFDFDFC, dark: 0xFFFFFF, lightOpacity: 1, darkOpacity: 0.06)
    /// Relleno al pasar el ratón (--secondary).
    static let hover = Color(light: 0xF0EEE5, dark: 0x262626)
    /// Elemento elegido de la barra lateral (--sidebar-accent).
    static let selection = Color(light: 0xE2E0D4, dark: 0x262626)
    /// Campo de texto dentro de una tarjeta.
    static let field = Color(light: 0xFDFDFC, dark: 0x141414)
    /// Color de marca (violeta de BFL) y su versión suave.
    static let brand = Color(light: 0x7769BF, dark: 0xBAA3FF)
    static let brandSoft = Color(light: 0xECEAF6, dark: 0x291F47)
    static let region = Color(hex: 0x8B7CF6)
    /// Texto encima de un color de región (oscuro: el blanco no llegaba al contraste mínimo).
    static let onRegion = Color(hex: 0x16122B)
    static let placeholder = Color(light: 0xF0EEE5, dark: 0x262626)
    static let danger = Color(light: 0xDC2828, dark: 0xE06060)
    static let success = Color(light: 0x22774E, dark: 0xA5CFB0)
    /// Estrella de las favoritas.
    static let favorite = Color(hex: 0xF5B800)

    /// Un color por región, como en la herramienta oficial (1 violeta, 2 azul…).
    static let regionPalette: [Color] = [
        Color(hex: 0x8B7CF6), Color(hex: 0x4F8EF7), Color(hex: 0x22A699), Color(hex: 0xE0962F),
        Color(hex: 0xE0559A), Color(hex: 0x6B7FD7), Color(hex: 0xB0703A), Color(hex: 0x7A9B2F),
    ]
    static let anchorColor = Color(hex: 0x3F9D6B)

    static func regionColor(_ index: Int, kind: RegionKind = .edit) -> Color {
        kind == .anchor ? anchorColor : regionPalette[index % regionPalette.count]
    }

    /// Ancho máximo de las cajas de abajo y de su barra de iconos: el mismo en todas las
    /// herramientas, para que nada salte de sitio al cambiar de una a otra.
    static let barWidth: CGFloat = 880

    static let cornerResult: CGFloat = 12
    static let cornerPromptBar: CGFloat = 28
}

/// Botón de las barras de herramientas: icono y, en las acciones principales, también su
/// nombre (que se esconde si falta sitio). El resto se explica al pasar el ratón.
struct ToolIconButton: View {
    let icon: String
    var label: String?
    let help: String
    var isActive = false
    let action: () -> Void
    @Environment(\.compactBars) private var compactBars
    @Environment(\.isEnabled) private var isEnabled

    init(icon: String, label: String? = nil, help: String, isActive: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.help = help
        self.isActive = isActive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Icon(icon, size: 13)
                if let label, !compactBars {
                    Text(label)
                        .font(.ui(size: 12, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(Theme.textPrimary.opacity(isEnabled ? 1 : 0.35))
            .padding(.horizontal, label != nil && !compactBars ? 8 : 0)
            .frame(minWidth: 32, minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label ?? help)
    }
}

/// Etiqueta pequeña en mayúsculas con tracking (estilo FLUX Tools).
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.ui(size: 11, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(Theme.textSecondary)
    }
}

extension View {
    /// Superficie clara con borde de 1 px y sombra muy suave.
    func surfaceStyle(cornerRadius: CGFloat) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: Color(hex: 0x07130E).opacity(0.05), radius: 12, x: 0, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }
}

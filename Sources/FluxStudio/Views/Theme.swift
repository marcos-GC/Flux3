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
enum Theme {
    static let background = Color(light: 0xEDEDED, dark: 0x1B1B1D)
    static let surface = Color(light: 0xF7F7F7, dark: 0x262629)
    static let border = Color(light: 0xDADADA, dark: 0x3A3A3F)
    static let textPrimary = Color(light: 0x1A1A1A, dark: 0xF2F2F2)
    static let textSecondary = Color(light: 0x6B6B6B, dark: 0xA3A3A8)
    /// Botón principal y elemento elegido (negro en claro, casi blanco en oscuro).
    static let action = Color(light: 0x1A1A1A, dark: 0xF2F2F2)
    /// Texto e iconos encima de `action`.
    static let onAction = Color(light: 0xFFFFFF, dark: 0x1A1A1A)
    /// Relleno de chips, campos y botones secundarios.
    static let control = Color(light: 0xFFFFFF, dark: 0xFFFFFF, lightOpacity: 0.7, darkOpacity: 0.07)
    /// Relleno al pasar el ratón.
    static let hover = Color(light: 0xFFFFFF, dark: 0xFFFFFF, lightOpacity: 0.8, darkOpacity: 0.1)
    /// Campo de texto dentro de una tarjeta.
    static let field = Color(light: 0xFFFFFF, dark: 0x1B1B1D)
    static let region = Color(hex: 0x8B7CF6)
    /// Texto encima de un color de región (oscuro: el blanco no llegaba al contraste mínimo).
    static let onRegion = Color(hex: 0x16122B)
    static let placeholder = Color(light: 0xE2E2E2, dark: 0x323236)
    static let danger = Color(light: 0xC2410C, dark: 0xFF8A5B)
    static let success = Color(light: 0x2E8B57, dark: 0x5CCB8F)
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

/// Silueta de un plátano, para el icono de Nano Banana (SF Symbols no tiene ninguno). Se dibuja
/// en trazo, con el grosor de los símbolos del sistema, y toma el color del texto de alrededor.
struct BananaShape: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        // Rabito arriba a la derecha; el cuerpo baja en curva hasta la punta, abajo a la izquierda.
        path.move(to: point(0.76, 0.07))
        path.addLine(to: point(0.89, 0.11))
        path.addQuadCurve(to: point(0.89, 0.31), control: point(0.86, 0.20))
        path.addCurve(to: point(0.17, 0.89), control1: point(0.95, 0.64), control2: point(0.60, 0.96))
        path.addQuadCurve(to: point(0.08, 0.79), control: point(0.08, 0.87))
        path.addCurve(to: point(0.71, 0.27), control1: point(0.40, 0.80), control2: point(0.68, 0.60))
        path.addQuadCurve(to: point(0.76, 0.07), control: point(0.73, 0.16))
        path.closeSubpath()
        return path
    }
}

/// Icono de la app: un símbolo del sistema o, con `AppIcon.nanoBanana`, el plátano dibujado.
/// Así el icono de Nano Banana se usa igual que cualquier otro (barra lateral, chips, botones).
struct AppIcon: View {
    /// Nombre reservado para el icono de Nano Banana.
    static let nanoBanana = "app.nanobanana"

    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular

    var body: some View {
        if name == Self.nanoBanana {
            let heavy = weight == .semibold || weight == .bold || weight == .medium
            BananaShape()
                .stroke(style: StrokeStyle(lineWidth: size * (heavy ? 0.115 : 0.09), lineCap: .round, lineJoin: .round))
                .frame(width: size * 1.15, height: size * 1.15)
                .accessibilityHidden(true)
        } else {
            Image(systemName: name).font(.system(size: size, weight: weight))
        }
    }
}

extension ImageModel.Provider {
    /// Icono del motor: destellos para FLUX, el plátano para Nano Banana.
    var icon: String { self == .flux ? "sparkle" : AppIcon.nanoBanana }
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
                AppIcon(name: icon, size: 13)
                if let label, !compactBars {
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(Theme.textPrimary.opacity(isEnabled ? 1 : 0.35))
            .padding(.horizontal, label != nil && !compactBars ? 8 : 0)
            .frame(minWidth: 32, minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(isActive ? Theme.border.opacity(0.6) : .clear))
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
            .font(.system(size: 11, weight: .semibold))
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
                .shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }
}

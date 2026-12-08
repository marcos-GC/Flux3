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
    /// Ancho de la barra lateral (icono y nombre en línea, como en FLUX Studio de BFL).
    static let sidebarWidth: CGFloat = 208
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

/// Icono por nombre, como `Icon`; se conserva para el código que lo usa. El plátano de
/// Nano Banana (`AppIcon.nanoBanana`) lo dibuja también `Icon`.
struct AppIcon: View {
    /// Nombre reservado para el icono de Nano Banana.
    static let nanoBanana = "app.nanobanana"

    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular

    var body: some View {
        Icon(name, size: size, weight: weight)
    }
}

extension ImageModel.Provider {
    /// Icono del motor: destellos para FLUX, el plátano para Nano Banana.
    var icon: String { self == .flux ? "sparkle" : AppIcon.nanoBanana }
}

/// Botón de las barras de herramientas: solo el icono. Al pasar el ratón aparece una nube
/// pequeña con su nombre (`label`, o el principio de `help`); `help` completo queda para
/// VoiceOver.
struct ToolIconButton: View {
    let icon: String
    var label: String?
    let help: String
    var isActive = false
    /// Dónde sale la nube: encima (barras de abajo) o debajo (controles de arriba).
    var tipEdge: VerticalEdge = .top
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(icon: String, label: String? = nil, help: String, isActive: Bool = false,
         tipEdge: VerticalEdge = .top, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.help = help
        self.isActive = isActive
        self.tipEdge = tipEdge
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 13)
                .foregroundStyle(Theme.textPrimary.opacity(isEnabled ? 1 : 0.35))
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? Theme.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverTip(label ?? Self.shortName(help), edge: tipEdge)
        .accessibilityLabel(label ?? Self.shortName(help))
        .accessibilityHint(help)
    }

    /// «Recortar: el recorte se guarda…» → «Recortar»; «Rehacer (⇧⌘Z)» → «Rehacer».
    static func shortName(_ help: String) -> String {
        var name = help
        if let colon = name.range(of: ": ") { name = String(name[..<colon.lowerBound]) }
        if let paren = name.range(of: " (") { name = String(name[..<paren.lowerBound]) }
        return name
    }
}

/// Nube oscura pequeña con un nombre, encima o debajo de la vista, al pasar el ratón.
private struct HoverTip: ViewModifier {
    let text: String
    let edge: VerticalEdge
    @State private var hovering = false
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                hovering = inside
                if !inside { visible = false; return }
                // Un instante de espera, para que no parpadee al cruzar la barra con el ratón.
                Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    if hovering { visible = true }
                }
            }
            .overlay(alignment: edge == .top ? .top : .bottom) {
                if visible && !text.isEmpty {
                    // Anclada al borde del control, hacia fuera (ver `floatingMenu`).
                    Color.clear
                        .frame(width: 0, height: 0)
                        .overlay(alignment: edge == .top ? .bottom : .top) {
                            Text(text)
                                .font(.ui(size: 11, weight: .medium))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(light: 0x07130E, dark: 0x2B2B2B)))
                                .offset(y: edge == .top ? -6 : 6)
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.12), value: visible)
            .zIndex(visible ? 50 : 0)
    }
}

extension View {
    /// Nube con el nombre del control al pasar el ratón (sustituye al tooltip de macOS).
    func hoverTip(_ text: String, edge: VerticalEdge = .top) -> some View {
        modifier(HoverTip(text: text, edge: edge))
    }
}

/// Etiqueta pequeña en mayúsculas con tracking (estilo FLUX Tools).
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.mono(size: 10.5, weight: .medium))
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

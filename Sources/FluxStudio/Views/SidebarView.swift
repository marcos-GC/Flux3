import FluxCore
import SwiftUI

/// Barra lateral: herramientas del Estudio arriba; Historial y Ajustes abajo.
struct SidebarView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 4) {
            // Hueco para los botones de la ventana (barra de título oculta).
            Spacer().frame(height: 34)

            EngineSwitch()
                .padding(.bottom, 8)

            SidebarItem(icon: "plus.square", title: "Nuevo", isSelected: false, shortcut: "⌘N", outlined: true,
                        help: "Empezar de cero: sin imagen, prompt ni referencias (⌘N)") {
                state.requestNew()
            }
            .padding(.bottom, 6)
            // Si la ventana es baja, las herramientas se desplazan en vez de salirse.
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 4) {
                    ForEach(WorkspaceTool.sidebarTools) { tool in
                        let reason = disabledReason(tool)
                        SidebarItem(
                            icon: tool.icon,
                            title: tool.title,
                            isSelected: state.mode == .generate && state.tool.sidebarTool == tool,
                            disabled: reason != nil,
                            help: reason.map { "\(tool.help(for: state.imageModel)). \($0)" }
                                ?? "\(tool.help(for: state.imageModel)) (⌘\(tool.shortcutNumber))"
                        ) {
                            state.selectTool(tool)
                        }
                    }
                    Divider().padding(.horizontal, 4).padding(.vertical, 6)
                    AssistantSidebarItem(store: state.assistant)
                }
            }

            SidebarGroupLabel("Biblioteca")
            SidebarItem(icon: AppMode.history.icon, title: AppMode.history.title,
                        isSelected: state.mode == .history, help: "Historial: todo lo generado (⌘Y)") { state.mode = .history }
            SidebarItem(icon: AppMode.library.icon, title: AppMode.library.title,
                        isSelected: state.mode == .library, help: "Prompts guardados con su título y explicación (⇧⌘P)") { state.mode = .library }
            SettingsSidebarItem(updates: state.updates)

            if state.sessionCredits > 0 || state.sessionFalDollars > 0 || state.sessionGoogleDollars > 0 {
                Divider().padding(.horizontal, 4).padding(.top, 6)
                // Una sola cifra y una sola moneda; el desglose por proveedor, al pasar el ratón.
                spentRow("Gastado", state.sessionSpentText)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .help(state.sessionSpentBreakdown)
                    .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(width: Theme.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
    }

    /// Una línea del gasto de la sesión: etiqueta a la izquierda, importe en monoespaciada a la derecha.
    private func spentRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label.uppercased())
                .font(.mono(size: 10, weight: .medium))
                .tracking(0.8)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 4)
            Text(value)
                .font(.mono(size: 11))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        }
    }

    /// Por qué una herramienta no se puede usar ahora (nil = disponible).
    private func disabledReason(_ tool: WorkspaceTool) -> String? {
        // Con Nano Banana elegido, las herramientas que solo existen en FLUX quedan apagadas.
        if state.imageModel.isGoogle, !tool.worksWithNanoBanana {
            return "Solo funciona con FLUX: cambia de motor arriba, en la barra lateral."
        }
        guard tool.needsImage else { return nil }
        guard let url = state.focusedURL else { return "Selecciona o genera una imagen primero." }
        return VideoModel.isVideo(url) ? "No funciona con vídeos: selecciona una imagen." : nil
    }
}

/// «0,15 $»; por debajo de diez céntimos, hasta tres decimales («0,03 $», «0,005 $»).
func formatDollars(_ value: Double) -> String {
    let digits = value < 0.1 ? 2...3 : 2...2
    return value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "es_ES"))) + " $"
}

/// Coste de un resultado guardado, siempre en dólares. Se guarda en créditos de BFL o, si se hizo
/// con otro proveedor, en créditos equivalentes (1 crédito = 0,01 $).
func formatCost(_ credits: Double, endpoint: String?) -> String {
    formatDollars(credits / 100) + (endpoint == BFLEndpoint.nanoBanana3.path ? " (Google)" : "")
}

func formatCredits(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_ES")))
}

/// Ajustes, con un punto cuando hay una versión nueva de la app esperando.
private struct SettingsSidebarItem: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var updates: UpdateModel

    var body: some View {
        SidebarItem(icon: AppMode.settings.icon, title: AppMode.settings.title,
                    isSelected: state.mode == .settings, indicator: updates.isAvailable,
                    help: updates.isAvailable
                        ? "Ajustes (⌘,). Hay una versión nueva de FLUX Studio: se instala desde «Acerca de»."
                        : "Ajustes: claves, generación, apariencia, archivos y actualizaciones (⌘,)") { state.mode = .settings }
            .accessibilityValue(updates.isAvailable ? "Hay una actualización" : "")
    }
}

/// Abre o cierra el panel del Asistente de prompts.
/// No es un modo: es un panel que se abre al lado. Por eso no se resalta como la herramienta
/// elegida; lleva un punto mientras el panel está a la vista.
private struct AssistantSidebarItem: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var store: AssistantStore

    /// El panel solo existe en el Estudio (no en Historial, Prompts ni Ajustes).
    private var isVisible: Bool {
        store.isOpen && ![AppMode.history, .library, .settings].contains(state.mode)
    }

    var body: some View {
        SidebarItem(icon: "bubble.left.and.text.bubble.right", title: "Asistente", isSelected: false,
                    shortcut: "⌘L", indicator: isVisible,
                    help: "Asistente de prompts con Claude: analiza imágenes y escribe prompts de FLUX contigo (⌘L)") {
            withAnimation(.easeOut(duration: 0.18)) {
                // Desde Historial, Prompts o Ajustes, el clic vuelve al Estudio con el panel abierto.
                if store.isOpen && !isVisible {
                    state.mode = .generate
                } else {
                    store.isOpen.toggle()
                    if store.isOpen { state.mode = .generate }
                }
            }
        }
        .accessibilityValue(isVisible ? "Panel abierto" : "Panel cerrado")
    }
}

/// Motor de imagen de toda la app: FLUX (Black Forest Labs) o Nano Banana (Google). Al cambiarlo
/// se reajustan las opciones de cada herramienta y se apagan las que el motor no tiene.
private struct EngineSwitch: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        // Dos píldoras con icono y nombre; la elegida, en oscuro.
        HStack(spacing: 5) {
            ForEach(ImageModel.Provider.allCases) { provider in
                let selected = settings.provider == provider
                Button { state.selectProvider(provider) } label: {
                    HStack(spacing: 4) {
                        if provider == .nanoBanana {
                            AppIcon(name: AppIcon.nanoBanana, size: 12, weight: .medium)
                        }
                        Text(provider.displayName)
                            .font(.ui(size: 12, weight: selected ? .medium : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(selected ? Theme.onAction : Theme.textSecondary)
                    .padding(.horizontal, provider == .flux ? 12 : 9)
                    .frame(height: 30)
                    .background(Capsule().fill(selected ? Theme.action : Theme.control))
                    .overlay(Capsule().strokeBorder(selected ? Color.clear : Theme.border, lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(help(provider))
                .accessibilityLabel("Motor \(provider.displayName)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }

    private func help(_ provider: ImageModel.Provider) -> String {
        switch provider {
        case .flux:
            return "FLUX (Black Forest Labs): Generar, Editar, Collage, Vídeo, Borrar, Ampliar, Enfocar y Probador. Usa \(settings.lastFluxModel.displayName)."
        case .nanoBanana:
            return settings.hasGoogleKey
                ? "Nano Banana 3 (Google): Generar, Editar y Collage, con separación en capas, fondo transparente y hasta 14 referencias. Las herramientas que solo tiene FLUX quedan apagadas."
                : "Nano Banana 3 (Google): Generar, Editar y Collage con separación en capas. Necesita su API key: añádela en Ajustes."
        }
    }
}

/// Título pequeño de un grupo de la barra lateral.
private struct SidebarGroupLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.mono(size: 10, weight: .medium))
            .tracking(0.8)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Fila de la barra lateral, como en FLUX Studio de BFL: icono y nombre en línea.
private struct SidebarItem: View {
    let icon: String
    let title: String
    let isSelected: Bool
    var disabled = false
    /// Atajo que se enseña a la derecha («⌘N»).
    var shortcut: String?
    /// Con borde y fondo claro (el botón «Nuevo»).
    var outlined = false
    /// Punto a la derecha: algo que está abierto sin ser el modo elegido (el panel del Asistente).
    var indicator = false
    var help = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Icon(icon, size: 15, weight: isSelected ? .medium : .regular)
                    .frame(width: 20)
                Text(title)
                    .font(.ui(size: 14, weight: isSelected ? .medium : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if indicator {
                    Circle().fill(Theme.textPrimary).frame(width: 6, height: 6)
                } else if let shortcut {
                    Text(shortcut)
                        .font(.mono(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.hover))
                }
            }
            // El elegido, sobre un crema algo más oscuro (no invertido).
            .foregroundStyle(disabled ? Theme.textSecondary.opacity(0.45)
                             : (isSelected || outlined || indicator ? Theme.textPrimary : Theme.textSecondary))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Theme.selection
                          : (hovering && !disabled ? Theme.hover : (outlined ? Theme.control : .clear)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(outlined ? Theme.border : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(title)
    }
}

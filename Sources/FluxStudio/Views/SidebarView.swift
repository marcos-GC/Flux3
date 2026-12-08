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
                .padding(.bottom, 10)

            SidebarItem(icon: "plus.square", title: "Nuevo", isSelected: false,
                        help: "Empezar de cero: sin imagen, prompt ni referencias (⌘N)") {
                state.requestNew()
            }
            // Si la ventana es baja, las herramientas se desplazan en vez de salirse.
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 4) {
                    ForEach(WorkspaceTool.groups) { group in
                        SidebarGroupLabel(group.title)
                        ForEach(group.tools) { tool in
                            let reason = disabledReason(tool)
                            SidebarItem(
                                icon: tool.icon,
                                title: tool.title,
                                isSelected: state.mode == .generate && state.tool == tool,
                                disabled: reason != nil,
                                help: reason.map { "\(tool.help(for: state.imageModel)). \($0)" }
                                    ?? "\(tool.help(for: state.imageModel)) (⌘\(tool.shortcutNumber))"
                            ) {
                                state.selectTool(tool)
                            }
                        }
                    }
                    Divider().frame(width: 40).padding(.vertical, 4)
                    AssistantSidebarItem(store: state.assistant)
                }
            }

            if state.sessionCredits > 0 || state.sessionFalDollars > 0 || state.sessionGoogleDollars > 0 {
                // Separado de las herramientas (que se desplazan si la ventana es baja) y con su título.
                Divider().frame(width: 40)
                VStack(spacing: 1) {
                    Text("GASTADO")
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(Theme.textSecondary)
                    if state.sessionCredits > 0 {
                        Text(formatCredits(state.sessionCredits))
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                        Text("créditos")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if state.sessionGoogleDollars > 0 {
                        Text(formatDollars(state.sessionGoogleDollars))
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                        Text("Google")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if state.sessionFalDollars > 0 {
                        Text("≈ " + formatDollars(state.sessionFalDollars))
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                        Text("fal.ai")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .foregroundStyle(Theme.textPrimary)
                .help("Gastado en esta sesión: créditos de BFL (1 crédito = 0,01 $); aparte, lo de Google por Nano Banana 3 (calculado con el consumo que devuelve su API) y lo estimado en fal.ai (fal no devuelve el importe exacto).")
                .accessibilityElement(children: .combine)
                .padding(.vertical, 4)
            }

            SidebarGroupLabel("Biblioteca")
            SidebarItem(icon: AppMode.history.icon, title: AppMode.history.title,
                        isSelected: state.mode == .history, help: "Historial: todo lo generado (⌘Y)") { state.mode = .history }
            SidebarItem(icon: AppMode.library.icon, title: AppMode.library.title,
                        isSelected: state.mode == .library, help: "Prompts guardados con su título y explicación (⇧⌘P)") { state.mode = .library }
            SidebarItem(icon: AppMode.settings.icon, title: AppMode.settings.title,
                        isSelected: state.mode == .settings, help: "Ajustes: API key, región, carpeta y apariencia (⌘,)") { state.mode = .settings }
        }
        .padding(.vertical, 14)
        .frame(width: 78)
        .frame(maxHeight: .infinity)
        .background(Theme.surface)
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

/// «0,15 $» (tres decimales por debajo de diez céntimos).
func formatDollars(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(value < 0.1 ? 3 : 2)).locale(Locale(identifier: "es_ES"))) + " $"
}

/// Coste de un resultado guardado: créditos de BFL o, si se hizo con Nano Banana 3, dólares de Google
/// (se guarda en créditos equivalentes: 1 crédito = 0,01 $).
func formatCost(_ credits: Double, endpoint: String?) -> String {
    endpoint == BFLEndpoint.nanoBanana3.path
        ? formatDollars(credits / 100) + " (Google)"
        : "\(formatCredits(credits)) créditos"
}

func formatCredits(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_ES")))
}

/// Abre o cierra el panel del Asistente de prompts.
private struct AssistantSidebarItem: View {
    @ObservedObject var store: AssistantStore

    var body: some View {
        SidebarItem(icon: "bubble.left.and.text.bubble.right", title: "Asistente", isSelected: store.isOpen,
                    help: "Asistente de prompts con Claude: analiza imágenes y escribe prompts de FLUX contigo (⌘L)") {
            withAnimation(.easeOut(duration: 0.18)) { store.isOpen.toggle() }
        }
    }
}

/// Motor de imagen de toda la app: FLUX (Black Forest Labs) o Nano Banana (Google). Al cambiarlo
/// se reajustan las opciones de cada herramienta y se apagan las que el motor no tiene.
private struct EngineSwitch: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(ImageModel.Provider.allCases) { provider in
                    let selected = settings.provider == provider
                    Button { state.selectProvider(provider) } label: {
                        Group {
                            if provider == .flux {
                                Text("F").font(.system(size: 14, weight: .bold))
                            } else {
                                AppIcon(name: AppIcon.nanoBanana, size: 15, weight: .semibold)
                            }
                        }
                        .foregroundStyle(selected ? Theme.onAction : Theme.textPrimary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(selected ? Theme.action : Theme.control))
                        .overlay(Circle().strokeBorder(selected ? Color.clear : Theme.border, lineWidth: 1))
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(help(provider))
                    .accessibilityLabel("Motor \(provider.displayName)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text(settings.provider.displayName)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 70)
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
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Theme.textSecondary)
            .frame(width: 64, height: 16, alignment: .center)
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SidebarItem: View {
    let icon: String
    let title: String
    let isSelected: Bool
    var disabled = false
    var help = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                AppIcon(name: icon, size: 16, weight: isSelected ? .semibold : .regular)
                    .frame(height: 20)
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? Theme.onAction : (disabled ? Theme.textSecondary.opacity(0.45) : Theme.textPrimary))
            .frame(width: 64, height: 46)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Theme.action : (hovering && !disabled ? Theme.hover : .clear))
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

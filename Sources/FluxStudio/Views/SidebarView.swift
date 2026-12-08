import FluxCore
import SwiftUI

/// Barra lateral: herramientas del Estudio arriba; Historial y Ajustes abajo.
struct SidebarView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 4) {
            // Hueco para los botones de la ventana (barra de título oculta).
            Spacer().frame(height: 34)

            Text("F")
                .font(.ui(size: 15, weight: .bold))
                .foregroundStyle(Theme.onAction)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.action))
                .padding(.bottom, 14)
                .help("FLUX Studio")

            SidebarItem(icon: "plus.square", title: "Nuevo", isSelected: false,
                        help: "Empezar de cero: sin imagen, prompt ni referencias (⌘N)") {
                state.requestNew()
            }
            // Si la ventana es baja, las herramientas se desplazan en vez de salirse.
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 4) {
                    ForEach(WorkspaceTool.sidebarGroups) { group in
                        SidebarGroupLabel(group.title)
                        ForEach(group.tools) { tool in
                            let reason = disabledReason(tool)
                            SidebarItem(
                                icon: tool.icon,
                                title: tool.title,
                                isSelected: state.mode == .generate && state.tool.sidebarTool == tool,
                                disabled: reason != nil,
                                help: reason.map { "\(tool.help). \($0)" } ?? "\(tool.help) (⌘\(tool.shortcutNumber))"
                            ) {
                                state.selectTool(tool)
                            }
                        }
                    }
                    Divider().frame(width: 40).padding(.vertical, 4)
                    AssistantSidebarItem(store: state.assistant)
                }
            }

            if state.sessionCredits > 0 || state.sessionFalDollars > 0 {
                // Separado de las herramientas (que se desplazan si la ventana es baja) y con su título.
                Divider().frame(width: 40)
                VStack(spacing: 1) {
                    Text("GASTADO")
                        .font(.ui(size: 8, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(Theme.textSecondary)
                    if state.sessionCredits > 0 {
                        Text(formatCredits(state.sessionCredits))
                            .font(.ui(size: 11, weight: .semibold))
                            .monospacedDigit()
                        Text("créditos")
                            .font(.ui(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if state.sessionFalDollars > 0 {
                        Text("≈ " + formatDollars(state.sessionFalDollars))
                            .font(.ui(size: 10, weight: .semibold))
                            .monospacedDigit()
                        Text("fal.ai")
                            .font(.ui(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .foregroundStyle(Theme.textPrimary)
                .help("Gastado en esta sesión: créditos de BFL (1 crédito = 0,01 $) y, aparte, lo estimado en fal.ai (fal no devuelve el importe exacto).")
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
        .background(Theme.sidebar)
    }

    /// Por qué una herramienta no se puede usar ahora (nil = disponible).
    private func disabledReason(_ tool: WorkspaceTool) -> String? {
        guard tool.needsImage else { return nil }
        guard let url = state.focusedURL else { return "Selecciona o genera una imagen primero." }
        return VideoModel.isVideo(url) ? "No funciona con vídeos: selecciona una imagen." : nil
    }
}

/// «0,15 $» (tres decimales por debajo de diez céntimos).
func formatDollars(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(value < 0.1 ? 3 : 2)).locale(Locale(identifier: "es_ES"))) + " $"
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

/// Título pequeño de un grupo de la barra lateral.
private struct SidebarGroupLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.ui(size: 9, weight: .semibold))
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
                Icon(icon, size: 16, weight: isSelected ? .medium : .regular)
                    .frame(height: 20)
                Text(title)
                    .font(.ui(size: 10, weight: isSelected ? .medium : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            // Como en FLUX Studio de BFL: el elegido, sobre un crema algo más oscuro (no invertido).
            .foregroundStyle(disabled ? Theme.textSecondary.opacity(0.45) : (isSelected ? Theme.textPrimary : Theme.textSecondary))
            .frame(width: 64, height: 46)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Theme.selection : (hovering && !disabled ? Theme.hover : .clear))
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

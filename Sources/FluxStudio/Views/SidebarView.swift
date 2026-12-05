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
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.action))
                .padding(.bottom, 14)
                .help("FLUX Studio")

            SidebarItem(icon: "plus.square", title: "Nuevo", isSelected: false,
                        help: "Empezar de cero: sin imagen, prompt ni referencias (⌘N)") {
                state.requestNew()
            }
            Divider().frame(width: 40).padding(.vertical, 4)

            ForEach(Array(WorkspaceTool.allCases.enumerated()), id: \.element) { index, tool in
                let reason = disabledReason(tool)
                SidebarItem(
                    icon: tool.icon,
                    title: tool.title,
                    isSelected: state.mode == .generate && state.tool == tool,
                    disabled: reason != nil,
                    help: reason.map { "\(tool.help). \($0)" } ?? "\(tool.help) (⌘\(index + 1))"
                ) {
                    state.selectTool(tool)
                }
            }

            Divider().frame(width: 40).padding(.vertical, 4)
            AssistantSidebarItem(store: state.assistant)

            Spacer()

            if state.sessionCredits > 0 {
                VStack(spacing: 1) {
                    Text(formatCredits(state.sessionCredits))
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                    Text("créditos")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(Theme.textPrimary)
                .help("Créditos gastados en esta sesión")
                .padding(.bottom, 6)
            }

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
        guard tool.needsImage else { return nil }
        guard let url = state.focusedURL else { return "Selecciona o genera una imagen primero." }
        return VideoModel.isVideo(url) ? "No funciona con vídeos: selecciona una imagen." : nil
    }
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
                Image(systemName: icon)
                    .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                    .frame(height: 20)
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? Color.white : (disabled ? Theme.textSecondary.opacity(0.45) : Theme.textPrimary))
            .frame(width: 64, height: 50)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Theme.action : (hovering && !disabled ? Color.white.opacity(0.8) : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
        .help(help)
    }
}

import SwiftUI

/// Modos de Editar (Editar · Borrar · Ampliar · Enfocar), al principio de la barra estrecha de
/// encima de la caja. El elegido muestra su nombre; los demás, solo el icono.
struct EditModeSwitcher: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 2) {
            ForEach(WorkspaceTool.editModes) { mode in
                let isActive = state.tool == mode
                ToolIconButton(icon: mode.icon, label: isActive ? mode.title : nil,
                               help: mode.editModeHelp, isActive: isActive) {
                    if !isActive { state.selectTool(mode) }
                }
            }
        }
    }
}

import SwiftUI

/// Modos de Editar (Editar · Borrar · Ampliar · Enfocar), al principio de la barra estrecha de
/// encima de la caja. Solo iconos; el elegido, resaltado, y el nombre en la nube al pasar el ratón.
struct EditModeSwitcher: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 2) {
            ForEach(WorkspaceTool.editModes) { mode in
                let isActive = state.tool == mode
                ToolIconButton(icon: mode.icon, label: mode.title,
                               help: mode.editModeHelp, isActive: isActive) {
                    if !isActive { state.selectTool(mode) }
                }
            }
        }
    }
}

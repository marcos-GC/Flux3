import SwiftUI

/// Modos de Editar (Editar · Borrar · Ampliar · Enfocar · Probador), al principio de la barra estrecha de
/// encima de la caja. Solo iconos; el elegido, resaltado, y el nombre en la nube al pasar el ratón.
struct EditModeSwitcher: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 2) {
            ForEach(WorkspaceTool.editModes) { mode in
                let isActive = state.tool == mode
                // Borrar, Ampliar, Enfocar y Probador son de FLUX: con Nano Banana quedan apagados.
                let fluxOnly = state.imageModel.isGoogle && !mode.worksWithNanoBanana
                ToolIconButton(icon: mode.icon, label: fluxOnly ? "\(mode.title): solo con FLUX" : mode.title,
                               help: fluxOnly ? "\(mode.editModeHelp). Solo funciona con FLUX: cambia de motor arriba, en la barra lateral."
                                              : mode.editModeHelp,
                               isActive: isActive) {
                    if !isActive { state.selectTool(mode) }
                }
                .disabled(fluxOnly)
            }
        }
    }
}

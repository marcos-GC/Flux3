import FluxCore
import SwiftUI

/// Chip para elegir el modelo de imagen (FLUX 3 o FLUX 3.1). Es una sola elección para toda la
/// app: al cambiarla se reajustan las opciones de Generar, Editar, Rellenar y Collage, el
/// mejorador de prompts y el asistente.
struct ImageModelChip: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ChipPicker(
            icon: "photo",
            title: "Modelo de imagen",
            options: ImageModel.allCases,
            selection: $settings.imageModel,
            label: { $0.displayName }
        )
    }
}

/// «Consultar referencias en internet»: interruptor en FLUX 3; en FLUX 3.1, desactivada,
/// automática o siempre.
struct GroundingControl: View {
    let model: ImageModel
    @Binding var grounding: GroundingMode

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.supportsGroundingModes {
                Text("Consultar referencias en internet").font(.system(size: 13))
                Picker("", selection: $grounding) {
                    ForEach(GroundingMode.allCases) { Text($0.spanishName).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(grounding.detail + " Útil con lugares, edificios, especies u objetos reales que nombres.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Toggle(isOn: Binding(get: { grounding != .off }, set: { grounding = $0 ? .auto : .off })) {
                    Text("Consultar referencias en internet").font(.system(size: 13))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                Text("El modelo busca en internet cómo son personas, lugares o productos reales que nombres.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Calidad o rápido (solo FLUX 3.1; en FLUX 3 no se muestra).
struct QualityModeControl: View {
    let model: ImageModel
    @Binding var quality: QualityMode

    var body: some View {
        if model.supportsQualityMode {
            VStack(alignment: .leading, spacing: 6) {
                Text("Modo").font(.system(size: 13))
                Picker("", selection: $quality) {
                    ForEach(QualityMode.allCases) { Text($0.spanishName).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(quality.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

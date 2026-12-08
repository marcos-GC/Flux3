import FluxCore
import SwiftUI

/// Chip para elegir el modelo de imagen (FLUX 3, FLUX 3.1 o Klein). Es una sola elección para toda la
/// app: al cambiarla se reajustan las opciones de Generar, Editar y Collage, el
/// mejorador de prompts y el asistente.
struct ImageModelChip: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        // Solo los modelos del motor elegido en la barra lateral (FLUX o Nano Banana).
        ChipPicker(
            icon: settings.provider == .nanoBanana ? AppIcon.nanoBanana : "photo",
            title: "Modelo de imagen",
            options: settings.provider.models,
            selection: $settings.imageModel,
            label: { $0.displayName }
        )
        .help(settings.provider == .nanoBanana
              ? "Nano Banana 3 de Google. Para usar FLUX, cambia de motor arriba en la barra lateral."
              : "Modelo de FLUX. Para usar Nano Banana, cambia de motor arriba en la barra lateral.")
    }
}

/// «Consultar referencias en internet»: interruptor en FLUX 3; en FLUX 3.1, desactivada,
/// automática o siempre.
struct GroundingControl: View {
    let model: ImageModel
    @Binding var grounding: GroundingMode

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !model.supportsGrounding {
                Text("\(model.displayName) no consulta internet: si nombras un lugar o producto real, descríbelo o añade una foto de referencia.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.supportsGroundingModes {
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
                Text(model.isGoogle
                     ? "Nano Banana 3 busca en Google (texto e imágenes) cómo son los lugares, edificios o productos reales que nombres. Tarda unos segundos más."
                     : "El modelo busca en internet cómo son personas, lugares o productos reales que nombres.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Semilla y pasos (solo Klein; en los demás modelos no se muestra).
struct SeedControl: View {
    let model: ImageModel
    @Binding var seed: Int?
    @Binding var steps: Int

    var body: some View {
        if model.supportsSeed {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Semilla").font(.system(size: 13))
                    Spacer()
                    TextField("Aleatoria", text: Binding(
                        get: { seed.map(String.init) ?? "" },
                        set: { text in
                            let digits = text.filter(\.isNumber)
                            seed = Int(digits.prefix(10)).map { min($0, Flux3KleinImageRequest.seedRange.upperBound) }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                    Button {
                        seed = Int.random(in: 0...999_999)
                    } label: { Image(systemName: "dice") }
                        .buttonStyle(.borderless)
                        .help("Fijar una semilla al azar")
                }
                Stepper(value: $steps, in: Flux3KleinImageRequest.stepsRange) {
                    Text("Pasos: \(steps)").font(.system(size: 13))
                }
                .controlSize(.small)
                Text("Menos pasos es más rápido pero con menos detalle (por defecto 16).")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Tamaño exacto en píxeles (`width` y `height`). Vacío = se usan proporción y resolución.
struct ExactSizeControl: View {
    let model: ImageModel
    @Binding var width: Int?
    @Binding var height: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Tamaño exacto").font(.system(size: 13))
                Spacer()
                field("Ancho", $width)
                Text("×").foregroundStyle(Theme.textSecondary)
                field("Alto", $height)
                if width != nil || height != nil {
                    Button { width = nil; height = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .help("Usar proporción y resolución")
                }
            }
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(isInvalid ? Color.orange : Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var isInvalid: Bool {
        guard let width, let height else { return width != nil || height != nil }
        return !model.isValidExactSize(width: width, height: height)
    }

    private var note: String {
        if isInvalid { return "Este tamaño no vale y no se enviará. " + model.exactSizeRule }
        if width != nil { return "Manda sobre proporción y resolución. " + model.exactSizeRule }
        return "Opcional, en píxeles. " + model.exactSizeRule
    }

    private func field(_ title: String, _ value: Binding<Int?>) -> some View {
        TextField(title, text: Binding(
            get: { value.wrappedValue.map(String.init) ?? "" },
            set: { text in value.wrappedValue = Int(text.filter(\.isNumber).prefix(5)) }
        ))
        .textFieldStyle(.roundedBorder)
        .frame(width: 62)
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
                Text(model.isGoogle
                     ? (quality == .fast
                        ? "Casi sin razonar: lo más rápido y barato, para probar ideas."
                        : "El modelo planifica antes de dibujar: mejor para texto, varias referencias y composiciones difíciles.")
                     : quality.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Fondo transparente (solo Nano Banana 3): devuelve un PNG con el objeto recortado.
struct TransparentBackgroundControl: View {
    let model: ImageModel
    @Binding var isOn: Bool

    var body: some View {
        if model.supportsTransparentBackground {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $isOn) {
                    Text("Fondo transparente").font(.system(size: 13))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                Text("Devuelve un PNG con el objeto recortado, listo para añadirlo como capa en el Collage. Describe solo el objeto, sin escenario.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

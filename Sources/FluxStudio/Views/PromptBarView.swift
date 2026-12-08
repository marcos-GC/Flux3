import FluxCore
import SwiftUI

/// Barra de prompt flotante, centrada abajo.
struct PromptBarView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        PromptBarContent(draft: state.draft)
    }
}

private struct PromptBarContent: View {
    @EnvironmentObject private var state: AppState
    /// Se observa aquí (y solo aquí) para que teclear no redibuje el resto de la app.
    @ObservedObject var draft: PromptDraft
    @EnvironmentObject private var settings: SettingsStore
    @FocusState private var focused: Bool
    @State private var showSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !state.references.isEmpty {
                ReferenceTray()
            }
            if state.focusedImageForGenerate != nil {
                // Con una imagen seleccionada: qué hacer con ella al generar (se recuerda; no se pregunta).
                HStack(spacing: 8) {
                    Icon("photo", size: 11)
                        .foregroundStyle(Theme.textSecondary)
                    Text("Con la imagen seleccionada:")
                        .font(.ui(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    SegmentedPills(options: FocusedImageUse.allCases, selection: $state.focusedUse,
                                   label: { $0.title }, help: { $0.help })
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
            }
            // Fila 1: referencias · prompt · generar (como en FLUX Studio de BFL).
            HStack(alignment: .top, spacing: 8) {
                Button {
                    state.addReferences(chooseImages())
                } label: {
                    Icon("photo.badge.arrow.up", size: 14)
                        .foregroundStyle(state.references.isEmpty ? Theme.textSecondary : Theme.textPrimary)
                        .frame(width: 28, height: 28)
                        .overlay(alignment: .topTrailing) {
                            if !state.references.isEmpty {
                                Text("\(state.references.count)")
                                    .font(.ui(size: 9, weight: .semibold))
                                    .foregroundStyle(Theme.onAction)
                                    .frame(minWidth: 13, minHeight: 13)
                                    .background(Circle().fill(Theme.action))
                                    .offset(x: 2, y: -1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(state.references.count >= settings.imageModel.maxReferences)
                .help("Añadir imágenes de referencia (hasta \(settings.imageModel.maxReferences)). También puedes arrastrarlas desde el Finder a la zona «Usar como referencia».")
                .accessibilityLabel(state.references.isEmpty ? "Añadir referencias" : "Referencias: \(state.references.count). Añadir más")

                TextField(placeholder, text: $draft.text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.ui(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1...8)
                    .focused($focused)
                    .padding(.top, 5)

                generateButton
            }

            // Fila 2: parámetros, cada uno en un chip pequeño que abre su menú.
            HStack(spacing: 6) {
                ImageModelChip()

                if settings.imageModel.supportsQualityMode {
                    ChipPicker(
                        icon: nil,
                        title: "Modo",
                        options: [QualityMode.fast, .quality],
                        selection: $state.imageParams.quality,
                        label: { $0.spanishName },
                        glyph: { .symbol($0 == .fast ? "bolt" : "diamond") },
                        subtitle: { Self.qualityDetail($0, model: settings.imageModel) },
                        iconOnly: true
                    )
                }

                ChipPicker(
                    icon: "aspectratio",
                    title: "Proporción",
                    options: Self.aspectGrid(settings.imageModel.aspectRatios),
                    selection: $state.imageParams.aspectRatio,
                    label: { ImageModel.aspectRatioLabel($0) },
                    glyph: { .aspect($0) },
                    detail: { $0 == "match_first_image" ? "Usa la proporción de la primera imagen de referencia." : nil },
                    columns: 2
                )

                ChipPicker(
                    icon: nil,
                    title: "Resolución",
                    options: settings.imageModel.resolutions,
                    selection: $state.imageParams.resolution,
                    label: { ImageModel.resolutionLabel($0) },
                    chipLabel: { Self.shortResolution($0) }
                )

                if settings.imageModel.supportsGrounding {
                    let modes = settings.imageModel.supportsGroundingModes
                    ChipPicker(
                        icon: nil,
                        title: "Consultar internet",
                        options: modes ? [GroundingMode.auto, .force, .off] : [.auto, .off],
                        selection: $state.imageParams.grounding,
                        label: { modes ? $0.spanishName : ($0 == .off ? "Desactivada" : "Activada") },
                        glyph: { _ in .symbol("globe") },
                        detail: { modes ? $0.detail : nil },
                        note: settings.imageModel.isGoogle
                            ? "Nano Banana 3 busca en Google (texto e imágenes) cómo son los lugares, edificios o productos reales que nombres. Tarda unos segundos más."
                            : "Busca cómo son lugares, edificios, productos o personas reales que nombres.",
                        iconOnly: true
                    )
                }

                ChipPicker(
                    icon: nil,
                    title: "Número de imágenes",
                    options: [1, 2, 3, 4],
                    selection: $state.imageParams.count,
                    label: { "\($0)" },
                    glyph: { .count($0) }
                )

                Button { showSettings.toggle() } label: {
                    Chip(icon: "slider.horizontal.3", text: "Más ajustes", isActive: showSettings, iconOnly: true)
                }
                .buttonStyle(.plain)
                .help(settings.imageModel.isGoogle
                      ? "Más ajustes: fondo transparente"
                      : "Más ajustes: tolerancia de seguridad\(settings.imageModel.supportsSeed ? ", semilla y pasos" : ""), tamaño exacto")
                .floatingMenu(isPresented: $showSettings) {
                    ImageSettingsPopover(model: settings.imageModel)
                        .environmentObject(state)
                }

                PromptLibraryMenu(library: state.library)

                PromptEnhanceButton(text: $draft.text, compact: true) {
                    PromptEnhancer.Context(
                        kind: .image,
                        referenceCount: state.references.count,
                        aspectRatio: state.imageParams.aspectRatio,
                        grounding: state.imageParams.grounding
                    )
                }

                Spacer(minLength: 8)

                if state.isGenerating {
                    ProgressView().controlSize(.small)
                    Button("Cancelar") { state.cancelAllGenerations() }
                        .buttonStyle(.plain)
                        .font(.ui(size: 12, weight: .medium))
                        .foregroundStyle(Theme.danger)
                        .help("Deja de esperar los resultados. \(settings.imageModel.isGoogle ? "Google" : "BFL") puede cobrar igualmente si ya habían empezado.")
                } else {
                    CostHint(count: state.imageParams.count,
                             known: state.imageModel.knownPrice(resolution: state.imageParams.resolution).map { $0 * 100 })
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: Theme.barWidth)
        .surfaceStyle(cornerRadius: Theme.cornerPromptBar)
        .padding(.horizontal, 28)
        .onAppear { focused = true }
    }

    /// Botón redondo de generar: crema si aún no se puede, casi negro cuando sí.
    private var generateButton: some View {
        Button { state.requestGenerate() } label: {
            Icon("arrow.up", size: 14, weight: .medium)
                .foregroundStyle(state.canGenerate ? Theme.onAction : Theme.textSecondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(state.canGenerate ? Theme.action : Theme.hover))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!state.canGenerate)
        .help("Generar (⌘↩)")
        .accessibilityLabel("Generar")
    }

    /// Proporciones en dos columnas: cada horizontal con su vertical al lado
    /// (Auto · 1:1 / 16:9 · 9:16 / 4:3 · 3:4…).
    static func aspectGrid(_ ratios: [String]) -> [String] {
        func parts(_ ratio: String) -> [Substring]? {
            let p = ratio.split(separator: ":")
            return p.count == 2 && Double(p[0]) != nil && Double(p[1]) != nil ? p : nil
        }
        var head = ratios.filter { parts($0) == nil }
        var tail: [String] = []
        let square = ratios.first { parts($0).map { $0[0] == $0[1] } == true }
        // 1:1 completa la primera fila si hace falta; si no, va al final.
        if let square {
            if head.count % 2 == 1 { head.append(square) } else { tail.append(square) }
        }
        var pairs: [String] = []
        for ratio in ratios {
            guard let p = parts(ratio), let w = Double(p[0]), let h = Double(p[1]), w > h else { continue }
            let portrait = "\(p[1]):\(p[0])"
            if ratios.contains(portrait) { pairs += [ratio, portrait] } else { tail.append(ratio) }
        }
        let used = Set(head + pairs + tail)
        tail += ratios.filter { !used.contains($0) }
        return head + pairs + tail
    }

    /// «1K · 1 MP» → «1K» para el chip; la lista muestra el texto entero.
    /// Explicación de cada modo; Nano Banana 3 lo entiende como cuánto razona antes de dibujar.
    static func qualityDetail(_ quality: QualityMode, model: ImageModel) -> String {
        guard model.isGoogle else { return quality.detail }
        return quality == .fast
            ? "Casi sin razonar: lo más rápido y barato, para probar ideas."
            : "El modelo planifica antes de dibujar: mejor para texto, varias referencias y composiciones difíciles."
    }

    static func shortResolution(_ value: String) -> String {
        let full = ImageModel.resolutionLabel(value)
        return full.components(separatedBy: " · ").first ?? full
    }

    private var placeholder: String {
        guard state.focusedImageForGenerate != nil else { return "Describe la imagen que quieres generar…" }
        switch state.focusedUse {
        case .ignore: return "Describe la imagen que quieres generar…"
        case .edit: return "Describe el cambio que quieres en la imagen seleccionada…"
        case .reference: return "Describe la imagen nueva (la seleccionada se usa como referencia)…"
        }
    }
}

/// «Más ajustes»: lo que no tiene chip propio (modo e internet sí lo tienen).
private struct ImageSettingsPopover: View {
    @EnvironmentObject private var state: AppState
    let model: ImageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.supportsSafetyTolerance {
                SafetyToleranceControl(
                    value: $state.imageParams.safety,
                    range: SafetyTolerance.range(for: model.endpoint)
                )
            }

            TransparentBackgroundControl(model: model, isOn: $state.imageParams.transparentBackground)

            SeedControl(model: model, seed: $state.imageParams.seed, steps: $state.imageParams.steps)

            if model.supportsExactSize {
                ExactSizeControl(model: model, width: $state.imageParams.width, height: $state.imageParams.height)
            }

            Text(model.isGoogle
                 ? "Nano Banana 3 no tiene semilla, tolerancia de seguridad ni tamaño exacto: cada petición da un resultado distinto y Google aplica sus propios filtros. Todas las imágenes llevan la marca invisible SynthID."
                 : model.seedNote)
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 300)
    }
}

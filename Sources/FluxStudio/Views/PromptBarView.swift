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
        VStack(alignment: .leading, spacing: 12) {
            if !state.references.isEmpty {
                ReferenceTray()
            }
            if state.focusedImageForGenerate != nil {
                // Con una imagen seleccionada: qué hacer con ella al generar (se recuerda; no se pregunta).
                HStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    Text("Con la imagen seleccionada:")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    SegmentedPills(options: FocusedImageUse.allCases, selection: $state.focusedUse,
                                   label: { $0.title }, help: { $0.help })
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
            }
            TextField(placeholder, text: $draft.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1...8)
                .focused($focused)
                .padding(.horizontal, 6)
                .padding(.top, 4)

            HStack(spacing: 8) {
                ImageModelChip()

                Button {
                    state.addReferences(chooseImages())
                } label: {
                    Chip(
                        icon: "square.on.square",
                        text: state.references.isEmpty ? "Referencias" : "Referencias · \(state.references.count)",
                        isActive: !state.references.isEmpty
                    )
                }
                .buttonStyle(.plain)
                .disabled(state.references.count >= settings.imageModel.maxReferences)
                .help("Añade hasta \(settings.imageModel.maxReferences) imágenes de referencia (o arrástralas desde el Finder a la zona «Usar como referencia»)")

                ChipPicker(
                    icon: "aspectratio",
                    title: "Proporción",
                    options: settings.imageModel.aspectRatios,
                    selection: $state.imageParams.aspectRatio,
                    label: { ImageModel.aspectRatioLabel($0) }
                )

                ChipPicker(
                    icon: "viewfinder",
                    title: "Resolución",
                    options: settings.imageModel.resolutions,
                    selection: $state.imageParams.resolution,
                    label: { ImageModel.resolutionLabel($0) }
                )

                ChipPicker(
                    icon: "square.grid.2x2",
                    title: "Número de imágenes",
                    options: [1, 2, 3, 4],
                    selection: $state.imageParams.count,
                    label: { $0 == 1 ? "1 imagen" : "\($0) imágenes" }
                )

                Button { showSettings.toggle() } label: {
                    Chip(icon: "slider.horizontal.3", text: "Ajustes", isActive: showSettings)
                }
                .buttonStyle(.plain)
                .help(settings.imageModel.isGoogle
                      ? "Modo rápido o calidad, consulta en internet y fondo transparente"
                      : settings.imageModel.supportsQualityMode
                      ? "Modo rápido o calidad, tolerancia de seguridad y consulta en internet"
                      : "Tolerancia de seguridad y consulta en internet")
                .popover(isPresented: $showSettings, arrowEdge: .bottom) {
                    ImageSettingsPopover(model: settings.imageModel)
                        .environmentObject(state)
                }

                PromptLibraryMenu(library: state.library)

                PromptEnhanceButton(text: $draft.text) {
                    PromptEnhancer.Context(
                        kind: .image,
                        referenceCount: state.references.count,
                        aspectRatio: state.imageParams.aspectRatio,
                        grounding: state.imageParams.grounding
                    )
                }

                Spacer(minLength: 8)

                if !state.isGenerating {
                    CostHint(count: state.imageParams.count,
                             known: state.imageModel.knownPrice(resolution: state.imageParams.resolution).map { $0 * 100 })
                }
                if state.isGenerating {
                    ProgressView().controlSize(.small)
                    Button("Cancelar") { state.cancelAllGenerations() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.danger)
                        .help("Deja de esperar los resultados. \(settings.imageModel.isGoogle ? "Google" : "BFL") puede cobrar igualmente si ya habían empezado.")
                }

                Button { state.requestGenerate() } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.onAction)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.action.opacity(state.canGenerate ? 1 : 0.3)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!state.canGenerate)
                .help("Generar (⌘↩)")
                .accessibilityLabel("Generar")
            }
        }
        .padding(14)
        .frame(maxWidth: Theme.barWidth)
        .surfaceStyle(cornerRadius: Theme.cornerPromptBar)
        .padding(.horizontal, 28)
        .onAppear { focused = true }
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

private struct ImageSettingsPopover: View {
    @EnvironmentObject private var state: AppState
    let model: ImageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            QualityModeControl(model: model, quality: $state.imageParams.quality)

            if model.supportsSafetyTolerance {
                SafetyToleranceControl(
                    value: $state.imageParams.safety,
                    range: SafetyTolerance.range(for: model.endpoint)
                )
            }

            GroundingControl(model: model, grounding: $state.imageParams.grounding)

            TransparentBackgroundControl(model: model, isOn: $state.imageParams.transparentBackground)

            SeedControl(model: model, seed: $state.imageParams.seed, steps: $state.imageParams.steps)

            if model.supportsExactSize {
                ExactSizeControl(model: model, width: $state.imageParams.width, height: $state.imageParams.height)
            }

            Text(model.isGoogle
                 ? "Nano Banana 3 no tiene semilla, tolerancia de seguridad ni tamaño exacto: cada petición da un resultado distinto y Google aplica sus propios filtros. Todas las imágenes llevan la marca invisible SynthID."
                 : model.seedNote)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 320)
    }
}

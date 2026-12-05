import FluxCore
import SwiftUI

/// Barra de prompt flotante, centrada abajo.
struct PromptBarView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: SettingsStore
    @FocusState private var focused: Bool
    @State private var showSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !state.references.isEmpty {
                ReferenceTray()
            }
            TextField("Describe la imagen que quieres generar…", text: $state.prompt, axis: .vertical)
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
                .disabled(state.references.count >= 10)
                .help("Añade hasta 10 imágenes de referencia (o arrástralas desde el Finder a la zona «Usar como referencia»)")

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
                .help(settings.imageModel.supportsQualityMode
                      ? "Modo rápido o calidad, tolerancia de seguridad y consulta en internet"
                      : "Tolerancia de seguridad y consulta en internet")
                .popover(isPresented: $showSettings, arrowEdge: .bottom) {
                    ImageSettingsPopover(model: settings.imageModel)
                        .environmentObject(state)
                }

                PromptLibraryMenu(library: state.library)

                PromptEnhanceButton(text: $state.prompt) {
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
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.danger)
                        .help("Deja de esperar los resultados. BFL puede cobrar igualmente si ya habían empezado.")
                }

                Button { state.requestGenerate() } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.action.opacity(state.canGenerate ? 1 : 0.3)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!state.canGenerate)
                .help("Generar (⌘↩)")
            }
        }
        .padding(14)
        .frame(maxWidth: 820)
        .surfaceStyle(cornerRadius: Theme.cornerPromptBar)
        .padding(.horizontal, 28)
        .onAppear { focused = true }
        .confirmationDialog("¿Qué hago con la imagen seleccionada?", isPresented: $state.askFocusedUse) {
            Button("Editar esta imagen") { state.generateImage(using: .edit) }
            Button("Usarla como referencia") { state.generateImage(using: .reference) }
            Button("Crear una imagen nueva") { state.generateImage(using: .ignore) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Editar: el prompt describe el cambio que quieres en ella. Referencia: se suma a las referencias para inspirar una imagen nueva. Nueva: se ignora y solo cuenta el prompt.")
        }
    }
}

private struct ImageSettingsPopover: View {
    @EnvironmentObject private var state: AppState
    let model: ImageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            QualityModeControl(model: model, quality: $state.imageParams.quality)

            SafetyToleranceControl(
                value: $state.imageParams.safety,
                range: SafetyTolerance.range(for: model.endpoint)
            )

            GroundingControl(model: model, grounding: $state.imageParams.grounding)

            SeedControl(model: model, seed: $state.imageParams.seed, steps: $state.imageParams.steps)

            ExactSizeControl(model: model, width: $state.imageParams.width, height: $state.imageParams.height)

            Text(model.seedNote)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 320)
    }
}

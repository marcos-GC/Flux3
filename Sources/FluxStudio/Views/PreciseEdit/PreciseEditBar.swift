import FluxCore
import SwiftUI

/// Barra inferior: chips de regiones, cambio global, referencias, ver prompt y generar.
struct PreciseEditBar: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var model: PreciseEditModel
    @Binding var showPrompt: Bool
    @State private var showSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isPainting {
                paintControls
            } else if !model.regions.isEmpty || !model.extraReferences.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(model.regions.enumerated()), id: \.element.id) { index, region in
                            Button { model.selectedRegionID = region.id; model.showRegions = true } label: {
                                HStack(spacing: 6) {
                                    Text("\(index + 1)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Theme.onRegion)
                                        .frame(width: 16, height: 16)
                                        .background(Circle().fill(Theme.regionColor(index, kind: region.kind)))
                                    Text(region.displayText)
                                        .font(.system(size: 12))
                                        .lineLimit(1)
                                        .frame(maxWidth: 180, alignment: .leading)
                                    if region.reference != nil {
                                        Image(systemName: "photo").font(.system(size: 10))
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(model.selectedRegionID == region.id ? Theme.regionColor(index, kind: region.kind).opacity(0.16) : Theme.control))
                                .overlay(Capsule().strokeBorder(Theme.border))
                                .foregroundStyle(Theme.textPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(model.extraReferences) { reference in
                            ExtraReferenceChip(reference: reference)
                        }
                    }
                }
            }

            HStack(alignment: .top, spacing: 8) {
                TextField(model.isPainting
                          ? "Qué quieres en la zona pintada (mejor en inglés, p. ej. «a green velvet armchair»)"
                          : "Cambio en toda la imagen (opcional)",
                          text: $model.globalInstruction, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .lineLimit(1...4)
                    .padding(.horizontal, 6)
                    .padding(.top, 5)

                PromptLibraryMenu(library: state.library)

                // ⌘E mejora la región abierta si la hay; si no, el cambio global.
                PromptEnhanceButton(text: $model.globalInstruction, usesShortcut: model.selectedRegionID == nil) {
                    if model.isPainting {
                        return PromptEnhancer.Context(kind: .edit,
                                                      editField: model.model.supportsMask ? .mask : .regionEdit,
                                                      regionHasReference: !model.extraReferences.isEmpty)
                    }
                    return PromptEnhancer.Context(kind: .edit, editField: .global, grounding: model.grounding)
                }
            }

            if model.isPainting || model.canRecoverPrevious {
                HStack(spacing: 8) {
                    if model.isPainting {
                        Text(paintHint)
                            .font(.system(size: 12))
                            .foregroundStyle(paintHintIsWarning ? Theme.danger : Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if model.canRecoverPrevious {
                        Button { model.recoverPrevious() } label: {
                            Chip(icon: "arrow.uturn.backward.circle", text: "Recuperar la edición anterior", compact: .textOnly)
                        }
                        .buttonStyle(.plain)
                        .help("Esta imagen empieza limpia. Pulsa para traer la instrucción, las regiones y la zona pintada con las que se hizo, y repetirlas o retocarlas")
                    }
                }
                .padding(.horizontal, 6)
            }

            HStack(spacing: 8) {
                Button {
                    model.addExtraReferences(chooseImages())
                } label: {
                    Chip(icon: "photo.badge.plus", text: "Añadir referencia")
                }
                .buttonStyle(.plain)
                .help("Imágenes extra que el modelo puede usar (se citan como ref_image_N). También puedes arrastrarlas aquí desde la tira")
                .dropDestination(for: URL.self) { urls, _ in
                    let images = urls.filter(ReferenceImage.isSupported)
                    guard !images.isEmpty else { return false }
                    model.addExtraReferences(images)
                    return true
                }

                ImageModelChip()
                ChipPicker(
                    icon: "viewfinder", title: "Resolución", options: model.model.editResolutions,
                    selection: $model.resolution, label: { ImageModel.resolutionLabel($0) }
                )
                ChipPicker(
                    icon: "square.grid.2x2", title: "Número de imágenes", options: [1, 2, 3, 4],
                    selection: $model.count, label: { $0 == 1 ? "1 imagen" : "\($0) imágenes" }
                )
                Button { showSettings.toggle() } label: {
                    Chip(icon: "slider.horizontal.3", text: "Ajustes", isActive: showSettings)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showSettings, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 14) {
                        QualityModeControl(model: model.model, quality: $model.quality)
                        if model.model.supportsSafetyTolerance {
                            SafetyToleranceControl(value: $model.safety, range: SafetyTolerance.range(for: model.model.endpoint))
                        }
                        GroundingControl(model: model.model, grounding: $model.grounding)
                        if model.isPainting {
                            Divider()
                            sliderRow("Ampliar zona", value: $model.grow, range: 0...30,
                                      help: "Agranda la zona pintada para dejar sitio a sombras y reflejos")
                            sliderRow("Suavizar borde", value: $model.feather, range: 0...(model.model.supportsMask ? 30 : 60),
                                      help: model.model.supportsMask
                                          ? "Franja gris del borde de la máscara. Mejor estrecha: una franja ancha deja «fantasmas»"
                                          : "Anchura de la transición entre el resultado y tu foto. Si se nota la costura, súbelo")
                            Text("Medidas para una foto de unos 2000 px; se ajustan al tamaño real.")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .padding(16)
                    .frame(width: 320)
                }

                Button { showPrompt.toggle() } label: {
                    Chip(icon: "text.alignleft", text: model.manualPrompt == nil ? "Ver prompt" : "Ver prompt (editado)",
                         isActive: showPrompt || model.manualPrompt != nil)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 8)

                if !model.isGenerating {
                    CostHint(tool: "Editar", count: model.count,
                             known: state.imageModel.knownPrice(resolution: model.resolution).map { $0 * 100 },
                             usesImageModel: true)
                }
                if model.isGenerating {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(model.runningCount > 1 ? "\(model.runningCount) ediciones en marcha" : model.statusText)
                            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    }
                    Button("Cancelar") { model.cancelGeneration() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.danger)
                }

                Button { model.generate(using: state) } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.onAction)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.action.opacity(canGenerate ? 1 : 0.3)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canGenerate)
                .help("Generar (⌘↩)")
                .accessibilityLabel("Generar")
            }
        }
        .padding(14)
        .frame(maxWidth: Theme.barWidth)
        .surfaceStyle(cornerRadius: Theme.cornerPromptBar)
        .padding(.horizontal, 28)
        .onChange(of: model.safety) {
            model.safety = SafetyTolerance.clamp(model.safety, for: model.model.endpoint)
        }
    }

    private var canGenerate: Bool {
        // Se puede lanzar otra edición aunque haya alguna en marcha.
        model.hasSomethingToDo && !model.referencesBusy
    }

    // MARK: Zona pintada

    /// Controles del pincel y del polígono: marcar o desmarcar, tamaño, invertir y limpiar.
    private var paintControls: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // «Marcar» pinta en violeta; «Desmarcar» solo corrige esa pintura.
                Picker("", selection: $model.isEraser) {
                    Label("Marcar", systemImage: "paintbrush.pointed").tag(false)
                    Label("Desmarcar", systemImage: "minus.circle").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
                .help("Marcar: pinta en violeta la zona que quieres cambiar · Desmarcar: quita pintura violeta si te has pasado")

                if model.markTool == .brush {
                    HStack(spacing: 6) {
                        Image(systemName: "circle.fill").font(.system(size: 6))
                        Slider(value: $model.brushRadius, in: 0.005...0.12)
                            .frame(width: 110)
                        Image(systemName: "circle.fill").font(.system(size: 13))
                    }
                    .foregroundStyle(Theme.textSecondary)
                    .help("Tamaño del pincel")
                } else if model.pendingPolygon.isEmpty {
                    Text("Haz clic en cada esquina")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    Button { model.closePolygon() } label: { Chip(icon: "checkmark", text: "Cerrar forma") }
                        .buttonStyle(.plain)
                        .disabled(!model.canClosePolygon)
                        .help("Cierra el polígono (también: clic en el primer punto o ↩)")
                    Button { model.cancelPolygon() } label: { Chip(icon: "xmark", text: "Cancelar") }
                        .buttonStyle(.plain)
                        .help("Descarta la forma a medias (Esc)")
                }

                Button { model.toggleInvertMask() } label: {
                    Chip(icon: "circle.lefthalf.filled", text: "Invertir", isActive: model.maskInverted)
                }
                .buttonStyle(.plain)
                .help("Invertir: cambia todo menos lo pintado")
                Button { model.clearMask() } label: { Chip(icon: "trash", text: "Limpiar") }
                    .buttonStyle(.plain)
                    .disabled(model.strokes.isEmpty && !model.maskInverted && model.pendingPolygon.isEmpty)
                    .help("Quita todo lo pintado (se puede deshacer con ⌘Z)")

                ForEach(model.extraReferences) { reference in
                    ExtraReferenceChip(reference: reference)
                }
            }
        }
    }

    private var instructionIsEmpty: Bool {
        model.manualPrompt == nil && model.globalInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var paintHintIsWarning: Bool {
        model.maskIsEmpty ? model.isEraser : model.maskIsThin
    }

    private var paintHint: String {
        // Se dice desde el primer momento: al pasar a «Pintar» las cajas dejan de verse.
        let count = model.regions.count
        let hidden = count == 0 ? "" : (count == 1
            ? " La región de «Caja» se conserva, pero no se envía mientras pintas: vuelve a «Caja» para usarla."
            : " Las \(count) regiones de «Caja» se conservan, pero no se envían mientras pintas: vuelve a «Caja» para usarlas.")
        if model.maskIsEmpty {
            return (model.isEraser
                ? "«Desmarcar» solo quita pintura violeta. Usa «Marcar» para señalar la zona."
                : "Pinta en violeta la zona que quieres cambiar y describe qué poner.") + hidden
        }
        if model.maskIsThin {
            return "Zona muy estrecha: lo nuevo, con su sombra y su reflejo, tiene que caber dentro de lo pintado. Píntala más holgada o usa «Caja»."
        }
        if instructionIsEmpty { return "Describe qué quieres en la zona pintada." + hidden }
        return (model.model.supportsMask
            ? "Solo cambia lo pintado: lo de fuera queda idéntico, píxel a píxel."
            : "Solo cambia lo pintado: el resultado se pega sobre tu foto y el resto queda igual.") + hidden
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, help: String) -> some View {
        HStack {
            SectionLabel(title)
            Spacer()
            Slider(value: value, in: range, step: 1).frame(width: 130)
            Text("\(Int(value.wrappedValue)) px")
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 40, alignment: .leading)
        }
        .help(help)
    }
}

private struct ExtraReferenceChip: View {
    @EnvironmentObject private var model: PreciseEditModel
    let reference: EditReference

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Theme.placeholder
                if let thumb = reference.thumbnail { Image(nsImage: thumb).resizable().scaledToFill() }
            }
            .frame(width: 20, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            Text("Ref. extra").font(.system(size: 11))
            Button {
                model.extraReferences.removeAll { $0.id == reference.id }
            } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Capsule().fill(Theme.control))
        .overlay(Capsule().strokeBorder(reference.error == nil ? Theme.border : Theme.danger))
        .help(reference.error ?? reference.url.lastPathComponent)
    }
}

/// Panel "Ver prompt" encima de la barra: Resumen y Prompt del modelo (editable).
struct PromptPanel: View {
    @EnvironmentObject private var model: PreciseEditModel
    @State private var tab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                tabButton("Resumen", 0)
                tabButton("Prompt del modelo", 1)
                Image(systemName: "info.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .help(model.isPainting && model.model.supportsMask
                      ? "El prompt del modelo es el texto exacto que se envía (puedes editarlo a mano). La zona pintada va aparte, como máscara."
                      : model.model.boxesInPrompt
                      ? "El prompt del modelo es el texto exacto que se envía. Puedes editarlo a mano."
                      : "El prompt del modelo es el texto exacto que se envía (puedes editarlo a mano). Las cajas van aparte, en «bounding_boxes».")
                Spacer()
                if tab == 1 {
                    if model.manualPrompt != nil {
                        Text("Editado a mano").font(.system(size: 11)).foregroundStyle(Theme.danger)
                        Button("Volver al automático") { model.manualPrompt = nil }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                    }
                    Button("Copiar") { copyText(model.effectivePrompt) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                }
            }

            Group {
                if tab == 0 { summary } else { editor }
            }
            .frame(height: 150)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.control))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
        }
        .padding(14)
        .frame(maxWidth: 820)
        .surfaceStyle(cornerRadius: 18)
        .padding(.horizontal, 40)
    }

    private func tabButton(_ title: String, _ index: Int) -> some View {
        Button { tab = index } label: {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .tracking(1)
                .foregroundStyle(tab == index ? Theme.textPrimary : Theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .overlay(Capsule().strokeBorder(tab == index ? Theme.textPrimary : Theme.border))
        }
        .buttonStyle(.plain)
    }

    private var summary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    pill(Text(model.isPainting ? "ZONA PINTADA" : "TODA LA IMAGEN"))
                    Text(model.globalInstruction.isEmpty
                         ? (model.isPainting ? "Falta describir qué poner en la zona pintada" : "Sin cambio para toda la imagen")
                         : model.globalInstruction)
                        .font(.system(size: 13))
                        .foregroundStyle(model.globalInstruction.isEmpty ? Theme.textSecondary : Theme.textPrimary)
                }
                let specs = model.specs
                // Pintando no se envían regiones: solo la zona pintada.
                ForEach(Array((model.isPainting ? [] : model.regions).enumerated()), id: \.element.id) { index, region in
                    HStack(spacing: 10) {
                        pill(HStack(spacing: 5) {
                            Text("\(index + 1)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.onRegion)
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(Theme.regionColor(index, kind: region.kind)))
                            Text(region.kind == .edit ? "REGIÓN" : region.kind.spanishName.uppercased())
                        })
                        Text(region.displayText).font(.system(size: 13))
                        if region.reference != nil {
                            Image(systemName: "photo").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }
                        if !specs[index].isUsable {
                            Text("no se enviará").font(.system(size: 11)).foregroundStyle(Theme.danger)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func pill<Content: View>(_ content: Content) -> some View {
        content
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .tracking(1)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .overlay(Capsule().strokeBorder(Theme.border))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: Binding(
                get: { model.effectivePrompt },
                set: { model.manualPrompt = $0 == model.automaticPrompt ? nil : $0 }
            ))
            .font(.system(size: 12, design: .monospaced))
            .scrollContentBackground(.hidden)
            // En FLUX 3.1 las cajas no van en el texto: se enseñan aparte (solo lectura).
            if !model.model.boxesInPrompt && !model.isPainting {
                let edit = model.flux31Edit
                if !edit.boxes.isEmpty {
                    Divider()
                    HStack {
                        SectionLabel("bounding_boxes · \(edit.boxes.count)")
                        if edit.droppedBoxes > 0 {
                            Text("sobran \(edit.droppedBoxes) (máximo \(ImageModel.maxBoundingBoxes))")
                                .font(.system(size: 11)).foregroundStyle(Theme.danger)
                        }
                        Spacer()
                        Button("Copiar cajas") { copyText(PreciseEdit.describe(edit.boxes)) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                    }
                    ScrollView {
                        Text(PreciseEdit.describe(edit.boxes))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 56)
                }
            }
        }
    }
}

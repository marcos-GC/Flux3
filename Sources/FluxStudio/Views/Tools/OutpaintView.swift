import FluxCore
import SwiftUI

/// Barra inferior de Ampliar.
struct OutpaintBar: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: OutpaintModel
    @ObservedObject private var runner: ToolRunner

    init(model: OutpaintModel) {
        self.model = model
        self._runner = ObservedObject(wrappedValue: model.runner)
    }

    var body: some View {
        ToolBarContainer {
            TextField("Qué debe aparecer en la zona nueva (opcional)", text: $model.prompt, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...3)
                .padding(.horizontal, 6)

            HStack(spacing: 8) {
                ChipPicker(icon: "aspectratio", title: "Proporción del lienzo", options: OutpaintModel.presets,
                           selection: $model.preset, label: { $0.label })
                ChipPicker(icon: "arrow.up.left.and.arrow.down.right", title: "Ampliar", options: OutpaintModel.expansions,
                           selection: $model.expand, label: { $0 == 1 ? "Solo cambiar proporción" : "×\($0.formatted(.number.precision(.fractionLength(0...2))))" })
                SizeField(label: "An", value: Int(model.canvasSize.width)) { model.setCanvas(width: $0) }
                Text("×").foregroundStyle(Theme.textSecondary)
                SizeField(label: "Al", value: Int(model.canvasSize.height)) { model.setCanvas(height: $0) }
                Button { model.offset = nil } label: { Chip(icon: "scope", text: "Centrar") }
                    .buttonStyle(.plain)
                    .disabled(model.offset == nil)
                ChipPicker(icon: "speedometer", title: "Modo", options: OutpaintRequest.Mode.allCases,
                           selection: $model.mode, label: { $0 == .high ? "Alta calidad" : "Rápido" })
                ToolSettingsChip(model: model, showsSeed: false) {
                    Toggle("Recortar bordes sobrantes", isOn: $model.autoCrop)
                        .toggleStyle(.switch).controlSize(.small)
                    Toggle("Usar mi texto tal cual (sin que BFL lo amplíe)", isOn: $model.disablePup)
                        .toggleStyle(.switch).controlSize(.small)
                }
                Spacer(minLength: 4)
                ToolGenerateControls(runner: runner, enabled: model.canGenerate, costTool: "Ampliar",
                                     knownCost: model.estimatedCredits) { model.generate(state: state) }
            }
        }
    }
}

/// Lienzo de Ampliar en el escenario.
struct OutpaintStage: View {
    @ObservedObject var model: OutpaintModel
    @ObservedObject var viewer: ViewerZoom

    var body: some View {
        if let input = model.input {
            OutpaintCanvas(model: model, viewer: viewer, input: input)
        } else {
            ToolLoadingView(isLoading: model.isLoading, error: model.loadError)
        }
    }
}

/// Campo numérico de píxeles que se aplica al pulsar ↩ o salir del campo.
private struct SizeField: View {
    let label: String
    let value: Int
    let onCommit: (Int) -> Void
    @State private var text = ""
    /// Cambia al confirmar: el campo vuelve a mostrar el valor que de verdad ha quedado.
    @State private var committed = 0
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.textSecondary)
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 46)
                .focused($focused)
                .onSubmit(commit)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Capsule().fill(Theme.control))
        .overlay(Capsule().strokeBorder(Theme.border))
        .onAppear { text = String(value) }
        // El campo siempre refleja el lienzo real: al cambiar por otro lado (proporción, ×1,5…) y
        // tras confirmar (el valor puede quedar ajustado: nunca menor que la imagen).
        .onChange(of: value) { text = String(value) }
        .onChange(of: committed) { text = String(value) }
        .onChange(of: focused) { if !focused { commit() } }
        .help("Píxeles (se envía la imagen reducida a 2560 px como máximo)")
    }

    private func commit() {
        if let v = Int(text.trimmingCharacters(in: .whitespaces)), v != value {
            onCommit(v)
        } else {
            text = String(value)
        }
        committed += 1
    }
}

/// Lienzo con la imagen colocada dentro; arrastrarla fija reference_offset_x/y.
struct OutpaintCanvas: View {
    @ObservedObject var model: OutpaintModel
    /// Zoom (⌘ + rueda, pellizco; dos dedos desplazan) y recorte de la imagen de partida.
    @ObservedObject var viewer: ViewerZoom
    let input: ToolImage
    @State private var dragStart: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let canvas = model.canvasSize
            let scale = min((geo.size.width - 20) / canvas.width, (geo.size.height - 40) / canvas.height) * viewer.zoom
            let cw = canvas.width * scale, ch = canvas.height * scale
            let origin = CGPoint(x: (geo.size.width - cw) / 2 + viewer.pan.width,
                                 y: (geo.size.height - ch - 20) / 2 + viewer.pan.height)
            let offset = model.effectiveOffset
            let imageFrame = CGRect(x: origin.x + offset.x * scale, y: origin.y + offset.y * scale,
                                    width: input.size.width * scale, height: input.size.height * scale)

            ZStack(alignment: .topLeading) {
                // Lienzo
                RoundedRectangle(cornerRadius: 4)
                    .fill(Theme.control)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.region, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                    .frame(width: cw, height: ch)
                    .offset(x: origin.x, y: origin.y)

                // Imagen arrastrable
                Image(nsImage: input.image)
                    .resizable()
                    .frame(width: input.size.width * scale, height: input.size.height * scale)
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                    .offset(x: origin.x + offset.x * scale, y: origin.y + offset.y * scale)
                    .gesture(
                        DragGesture()
                            .onChanged { v in
                                if dragStart == nil { dragStart = model.effectiveOffset }
                                guard let start = dragStart else { return }
                                let proposed = CGPoint(x: start.x + v.translation.width / scale,
                                                       y: start.y + v.translation.height / scale)
                                model.offset = OutpaintGeometry.clamp(proposed, source: input.size, canvas: canvas)
                            }
                            .onEnded { _ in dragStart = nil }
                    )
                    .help("Arrastra la imagen para colocarla dentro del lienzo")
                    .allowsHitTesting(!viewer.isCropping)

                if viewer.isCropping {
                    // Se recorta la imagen de partida (no el lienzo ampliado).
                    CropOverlay(viewer: viewer, frame: imageFrame, space: "outpaint",
                                imageAspect: input.size.height > 0 ? input.size.width / input.size.height : 1)
                }

                Text("Lienzo \(Int(canvas.width)) × \(Int(canvas.height)) px · imagen \(Int(input.size.width)) × \(Int(input.size.height)) px"
                     + (model.offset == nil ? " · centrada" : " · posición \(Int(offset.x)), \(Int(offset.y))"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: geo.size.width)
                    .offset(y: min(origin.y + ch + 8, geo.size.height - 16))
                    .allowsHitTesting(false)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .coordinateSpace(name: "outpaint")
            .clipped()
        }
        .zoomEvents(viewer)
    }
}

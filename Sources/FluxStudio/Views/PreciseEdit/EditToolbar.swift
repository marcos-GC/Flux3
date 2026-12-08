import AppKit
import FluxCore
import SwiftUI

/// Barra de regiones de Editar con precisión (estilo FLUX Tools), encima de la caja del prompt.
struct EditToolbar: View {
    @EnvironmentObject private var model: PreciseEditModel
    @EnvironmentObject private var state: AppState
    @ObservedObject var viewer: ViewerZoom
    @Binding var confirmReset: Bool
    @Environment(\.compactBars) private var compactBars

    /// Hay una imagen anterior a la que volver: la primera versión de esta sesión
    /// o, si la imagen abierta ya era un resultado, su original guardado.
    private var canGoToOriginal: Bool {
        model.currentIndex != 0 || state.original(of: model.current?.fileURL) != nil
    }

    private func goToOriginal() {
        if let first = model.versions.first?.fileURL, let original = state.original(of: first) {
            // La imagen abierta ya salía de otra edición: se abre su original.
            state.focus(original, tool: .edit)
        } else {
            model.goToVersion(0)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            if canGoToOriginal {
                ToolIconButton(icon: "backward.end", label: "Original",
                               help: "Original: volver a la imagen antes de editarla (⌘↑). Las ediciones siguen en la tira.") {
                    goToOriginal()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                divider
            }
            ToolIconButton(icon: "arrow.uturn.backward", help: "Deshacer el último cambio en las regiones o en lo pintado (⌘Z)") { model.undo() }
                .disabled(!model.canUndo && model.pendingPolygon.isEmpty)
            ToolIconButton(icon: "arrow.uturn.forward", help: "Rehacer (⇧⌘Z)") { model.redo() }
                .disabled(!model.canRedo)
            divider
            // Cómo se marca dónde va el cambio: al arrastrar sobre la imagen se dibuja una caja o se pinta.
            Group {
                ToolIconButton(icon: "rectangle.dashed", label: "Caja",
                               help: "Caja: arrastra sobre la imagen para marcar una región con su instrucción. Guía dónde va el cambio y deja que luz y sombras se adapten alrededor",
                               isActive: model.markTool == .box) { model.markTool = .box }
                ToolIconButton(icon: "paintbrush", label: "Pintar",
                               help: "Pintar: pinta con el pincel la zona que debe cambiar. Solo cambia lo pintado; el resto queda idéntico",
                               isActive: model.markTool == .brush) { model.markTool = .brush }
                ToolIconButton(icon: "pentagon",
                               help: "Polígono: marca la zona clic a clic con líneas rectas, para formas exactas (una mesa, una pared…). Clic en el primer punto o ↩ para cerrar",
                               isActive: model.markTool == .polygon) { model.markTool = .polygon }
            }
            .disabled(model.compareMode || viewer.isCropping)
            if !model.isPainting {
                divider
                ToolIconButton(icon: "plus.viewfinder", help: "Añadir una región en el centro (o arrastra sobre la imagen para dibujarla)") { model.addDefaultRegion() }
                    .disabled(model.compareMode || viewer.isCropping)
                ToolIconButton(icon: model.showRegions ? "square.dashed" : "eye.slash",
                               help: model.showRegions ? "Ocultar regiones" : "Mostrar regiones",
                               isActive: !model.showRegions) { model.showRegions.toggle() }
                ToolIconButton(icon: "xmark.square", help: "Quitar todas las regiones (se puede deshacer con ⌘Z)") { model.clearRegions() }
                    .disabled(model.regions.isEmpty)
            }
            divider
            ToolIconButton(icon: "arrow.down.to.line", help: "Descargar esta versión") { download() }
            upscaleMenu
            ToolIconButton(icon: "arrow.counterclockwise",
                           help: "Empezar de nuevo: quita regiones y versiones y vuelve a la imagen original") {
                confirmReset = true
            }
            divider
            ToolIconButton(icon: "rectangle.split.2x1", label: "Comparar",
                           help: model.parentOfCurrent == nil
                               ? "Antes / Después: esta versión no sale de otra todavía"
                               : "Antes / Después: comparar con la versión de la que sale",
                           isActive: model.compareMode) {
                viewer.cancelCrop()
                model.compareMode.toggle()
            }
            .disabled(model.parentOfCurrent == nil)

            if model.versions.count > 1 {
                divider
                ToolIconButton(icon: "chevron.left", help: "Versión anterior") {
                    model.goToVersion(model.currentIndex - 1)
                }
                .disabled(model.currentIndex == 0)
                Menu {
                    ForEach(Array(model.versions.enumerated()), id: \.element.id) { index, version in
                        Button(index == 0 ? "Original" : "Versión \(index + 1) (de la \((version.parentIndex ?? 0) + 1))") {
                            model.goToVersion(index)
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "square.stack")
                            .font(.system(size: 13))
                        Text("\(model.currentIndex + 1)/\(model.versions.count)")
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .frame(height: 32)
                    .padding(.horizontal, 4)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(model.currentIndex == 0 ? "Versiones: estás en la original" : "Versiones: estás en la \(model.currentIndex + 1) de \(model.versions.count)")
                ToolIconButton(icon: "chevron.right", help: "Versión siguiente") {
                    model.goToVersion(model.currentIndex + 1)
                }
                .disabled(model.currentIndex >= model.versions.count - 1)
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .surfaceStyle(cornerRadius: 14)
        // Mismo ancho que la caja de abajo.
        .frame(maxWidth: Theme.barWidth)
        .padding(.horizontal, 28)
    }

    /// «Escalar»: sube la imagen abierta a 2K, 4K u 8K con Nano Banana 3, sin cambiar su contenido.
    private var upscaleMenu: some View {
        let sizes = model.upscaleSizes
        let reason = model.upscaleDisabledReason
        return Menu {
            ForEach(sizes, id: \.self) { size in
                Button("\(size) · unos \(formatDollars(NanoBananaUpscale.estimatedCost(size: size)))") {
                    model.upscale(to: size, using: state)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "4k.tv")
                    .font(.system(size: 13))
                if !compactBars {
                    Text("Escalar")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(Theme.textPrimary.opacity(reason == nil ? 1 : 0.35))
            .frame(height: 32)
            .padding(.horizontal, compactBars ? 4 : 8)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(reason != nil || model.compareMode || viewer.isCropping)
        .help(reason ?? "Escalar: sube esta imagen a más resolución (2K, 4K u 8K) sin cambiar lo que se ve. El resultado queda como una versión más, con Antes / Después")
        .accessibilityLabel("Escalar")
    }

    private var divider: some View {
        Rectangle().fill(Theme.border).frame(width: 1, height: 18).padding(.horizontal, 4)
    }

    private func download() {
        guard let version = model.current else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = version.fileURL.lastPathComponent
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let dest = panel.url {
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: version.fileURL, to: dest)
        }
    }
}

/// Zoom y recorte de Editar, arriba a la derecha: en el mismo sitio que en las demás herramientas.
struct EditViewerControls: View {
    @EnvironmentObject private var model: PreciseEditModel
    @EnvironmentObject private var state: AppState
    @ObservedObject var viewer: ViewerZoom

    var body: some View {
        HStack(spacing: 0) {
            if viewer.isCropping, let version = model.current {
                CropActionButtons(viewer: viewer, imageAspect: aspect(version.pixelSize)) {
                    guard let rect = viewer.cropRect else { return }
                    viewer.cancelCrop()
                    state.saveCrop(of: version.fileURL, rect: rect)
                }
            } else {
                ZoomButtons(zoom: $model.zoom, pan: $model.pan)
                Rectangle().fill(Theme.border).frame(width: 1, height: 18).padding(.horizontal, 4)
                ToolIconButton(icon: "crop", help: model.compareMode
                    ? "Termina la comparación para recortar"
                    : "Recortar: el recorte se guarda como imagen nueva en la tira; la original no cambia") {
                    model.selectedRegionID = nil
                    viewer.startCrop()
                }
                .disabled(model.current == nil || model.compareMode)
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 6)
        .surfaceStyle(cornerRadius: 12)
    }

    private func aspect(_ size: CGSize) -> CGFloat {
        size.height > 0 ? size.width / size.height : 1
    }
}

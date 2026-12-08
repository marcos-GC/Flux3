import AppKit
import FluxCore
import QuartzCore
import SwiftUI

/// Herramienta Collage: foto base + capas que se transforman como en Photoshop,
/// y «Hacer realista» con FLUX 3 / 3.1 Image.
struct CollageWorkspace: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel
    @State private var monitor: Any?
    /// Zoom, desplazamiento y recorte del lienzo.
    @StateObject private var viewer = ViewerZoom(minZoom: 0.2)
    /// Collage aplanado mientras se compara con la foto base («Antes / Después»).
    @State private var compareImage: NSImage?

    var body: some View {
        ZStack {
            if model.base == nil {
                CollageEmptyState(model: model)
            } else {
                CollageCanvas(model: model, viewer: viewer, compareImage: compareImage)
                    .zoomEvents(viewer)
                // El panel va anclado arriba: no cambia de sitio al aparecer o quitarse controles,
                // y su lista aprovecha el alto de la ventana.
                GeometryReader { geo in
                    HStack(alignment: .top) {
                        Spacer()
                        CollageLayersPanel(model: model, maxHeight: max(220, geo.size.height - 24 - 250))
                            .frame(width: 240)
                            .padding(.top, 24)
                            .padding(.trailing, 16)
                    }
                }
                VStack(spacing: 8) {
                    Spacer()
                    CollageToolbar(model: model, viewer: viewer, compareImage: $compareImage)
                    if model.split != nil {
                        CollageSplitBar(model: model, mask: model.splitMask)
                            .padding(.bottom, 20)
                    } else if model.inpaint != nil {
                        CollageInpaintBar(model: model, mask: model.inpaintMask)
                            .padding(.bottom, 20)
                    } else if model.expand != nil {
                        CollageExpandBar(model: model)
                            .padding(.bottom, 20)
                    } else {
                        CollageBar(model: model)
                            .padding(.bottom, 20)
                    }
                }
            }
        }
        .onAppear(perform: installMonitor)
        .onDisappear(perform: removeMonitor)
        .onChange(of: model.base?.url) {
            viewer.reset()
            compareImage = nil
        }
        .onChange(of: model.split != nil) {
            // Separar en capas trabaja sobre la base: fuera la comparación y el recorte.
            if model.split != nil {
                compareImage = nil
                viewer.cancelCrop()
            }
        }
        .onChange(of: model.inpaint != nil) {
            if model.inpaint != nil {
                compareImage = nil
                viewer.cancelCrop()
            }
        }
        .onChange(of: model.expand != nil) {
            compareImage = nil
            viewer.cancelCrop()
            // Para tirar del marco hacia fuera hace falta sitio alrededor de la base.
            if model.expand != nil {
                viewer.pan = .zero
                viewer.setZoom(0.6)
            } else {
                viewer.fit()
            }
        }
    }

    // MARK: Teclado

    private func installMonitor() {
        guard monitor == nil else { return }
        let model = self.model
        let state = self.state
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed: Bool = MainActor.assumeIsolated { Self.handle(event, model: model, state: state) }
            return consumed ? nil : event
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    @MainActor
    private static func handle(_ event: NSEvent, model: CollageModel, state: AppState) -> Bool {
        guard state.tool == .collage, state.mode == .generate, state.compareURL == nil,
              NSApp.keyWindow?.attachedSheet == nil,
              !(NSApp.keyWindow?.firstResponder is NSText) else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if model.split != nil {
            // Separando en capas: ⌘Z es del pincel y Esc sale (o descarta el polígono a medias).
            if flags == .command, key == "z" { model.splitMask.undo(); return true }
            if flags == [.command, .shift], key == "z" { model.splitMask.redo(); return true }
            if event.keyCode == 53 {
                if model.splitMask.pendingPolygon.isEmpty { model.cancelSplit() } else { model.splitMask.cancelPolygon() }
                return true
            }
            return false
        }
        if model.inpaint != nil {
            // Rellenando: ⌘Z es del pincel y Esc sale (o descarta el polígono a medias).
            if flags == .command, key == "z" { model.inpaintMask.undo(); return true }
            if flags == [.command, .shift], key == "z" { model.inpaintMask.redo(); return true }
            if event.keyCode == 53 {
                if model.inpaintMask.pendingPolygon.isEmpty { model.cancelInpaint() } else { model.inpaintMask.cancelPolygon() }
                return true
            }
            return false
        }
        if model.expand != nil {
            if event.keyCode == 53 { model.cancelExpand(); return true }
            return false
        }
        if flags == .command, key == "z" { model.undo(); return true }
        if flags == [.command, .shift], key == "z" { model.redo(); return true }
        if flags.isEmpty, key == "s", model.canSplit { model.beginSplit(); return true }
        if flags.isEmpty, key == "i", model.canInpaint { model.beginInpaint(); return true }
        if flags.isEmpty, key == "a", model.canExpand { model.beginExpand(); return true }
        // Lazo a medias: ↩ lo cierra, ⌫ quita el último punto y Esc lo descarta.
        if model.brushMode != nil, !model.pendingLasso.isEmpty {
            switch event.keyCode {
            case 36, 76: model.closeLasso(); return true
            case 51, 117: model.removeLastLassoPoint(); return true
            case 53: model.cancelLasso(); return true
            default: break
            }
        }
        guard let id = model.selectedID else {
            // Goma, Recuperar, Lazo y duplicar trabajan sobre una capa: sin ninguna elegida, se dice.
            if (flags.isEmpty && ["e", "r", "l"].contains(key ?? "")) || (flags == .command && key == "d") {
                state.notice = model.layers.isEmpty ? "Añade antes un objeto al collage"
                                                    : "Selecciona antes una capa (clic en el lienzo o en el panel)"
                return true
            }
            return false
        }
        if flags == .command, key == "d" { model.duplicate(id); return true }
        if flags.isEmpty {
            switch key {
            case "e": model.brushMode = model.brushMode == .erase ? nil : .erase; return true
            case "r": model.brushMode = model.brushMode == .restore ? nil : .restore; return true
            case "v": model.brushMode = nil; return true
            case "l":
                // Lazo: activa la Goma si no había herramienta, o cambia entre pincel y lazo.
                if model.brushMode == nil { model.brushMode = .erase; model.brushShape = .lasso }
                else { model.brushShape = model.brushShape == .lasso ? .brush : .lasso }
                model.cancelLasso()
                return true
            case "[": model.brushSize = max(4, model.brushSize / 1.25); return true
            case "]": model.brushSize = min(400, model.brushSize * 1.25); return true
            default: break
            }
        }
        switch event.keyCode {
        case 51, 117: // ⌫ / Supr
            model.remove(id)
            return true
        case 53: // Esc: primero deja la goma; si no, quita la selección.
            if model.brushMode != nil { model.brushMode = nil } else { model.selectedID = nil }
            return true
        case 123, 124, 125, 126: // flechas: mover un poco (⇧ = más)
            let step: CGFloat = (flags.contains(.shift) ? 10 : 1) * max(1, model.canvasSize.width / 1000)
            let d: CGVector
            switch event.keyCode {
            case 123: d = CGVector(dx: -step, dy: 0)
            case 124: d = CGVector(dx: step, dy: 0)
            case 125: d = CGVector(dx: 0, dy: step)
            default: d = CGVector(dx: 0, dy: -step)
            }
            model.edit(id) { $0.quad = $0.quad.translated(by: d) }
            return true
        default:
            return false
        }
    }
}

// MARK: - Lienzo

/// Dónde se pinta el lienzo y cómo se pasa de pantalla a píxeles del collage.
struct CollageLayout {
    let scale: CGFloat
    let frame: CGRect

    /// `zoom` = 1 es el lienzo ajustado al espacio libre; `pan` lo desplaza en pantalla.
    init(container: CGSize, canvas: CGSize, zoom: CGFloat = 1, pan: CGSize = .zero) {
        let insets = EdgeInsets(top: 28, leading: 32, bottom: 250, trailing: 280)
        let availW = max(100, container.width - insets.leading - insets.trailing)
        let availH = max(100, container.height - insets.top - insets.bottom)
        scale = min(availW / max(canvas.width, 1), availH / max(canvas.height, 1)) * zoom
        let size = CGSize(width: canvas.width * scale, height: canvas.height * scale)
        frame = CGRect(x: insets.leading + (availW - size.width) / 2 + pan.width,
                       y: insets.top + (availH - size.height) / 2 + pan.height,
                       width: size.width, height: size.height)
    }

    func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: frame.minX + p.x * scale, y: frame.minY + p.y * scale) }
    func toCanvas(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - frame.minX) / scale, y: (p.y - frame.minY) / scale) }
    func viewQuad(_ q: CollageQuad) -> CollageQuad { CollageQuad(corners: q.corners.map(toView)) }
}

/// Qué se está arrastrando.
private enum CollageHandle: Equatable {
    case move, corner(Int), edge(Int), rotate
}

private struct CollageDrag {
    let layerID: UUID
    let handle: CollageHandle
    let startQuad: CollageQuad
    let startPoint: CGPoint
    var didChange = false
}

private struct CollageCanvas: View {
    @ObservedObject var model: CollageModel
    @ObservedObject var viewer: ViewerZoom
    let compareImage: NSImage?
    @State private var drag: CollageDrag?
    @State private var pressedNothing = false
    @State private var painting = false
    @State private var hoverPoint: CGPoint?
    @State private var compareFraction: CGFloat = 0.5

    var body: some View {
        GeometryReader { geo in
            let layout = CollageLayout(container: geo.size, canvas: model.canvasSize, zoom: viewer.zoom, pan: viewer.pan)
            let splitting = model.split != nil
            let busy = compareImage != nil || viewer.isCropping || splitting || model.inpaint != nil || model.expand != nil
            ZStack(alignment: .topLeading) {
                Theme.background

                if let base = model.base, let compareImage {
                    // Antes (foto base) / Después (collage).
                    CompareView(before: base.image, after: compareImage, fraction: $compareFraction,
                                beforeLabel: "FOTO BASE", afterLabel: "COLLAGE")
                        .frame(width: layout.frame.width, height: layout.frame.height)
                        .offset(x: layout.frame.minX, y: layout.frame.minY)
                } else if let base = model.base {
                    Image(nsImage: base.image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: layout.frame.width, height: layout.frame.height)
                        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                        .offset(x: layout.frame.minX, y: layout.frame.minY)
                }

                // Rejilla del suelo: sobre la foto base y por debajo de las capas.
                if compareImage == nil, model.showRoomGrid, let camera = model.roomCamera {
                    RoomGridOverlay(camera: camera, floorMask: model.roomFloorMask, layout: layout)
                }

                // Capas (lo que sale del lienzo no cuenta: se recorta igual que al aplanar).
                if compareImage == nil {
                    ZStack(alignment: .topLeading) {
                        ForEach(model.layers) { layer in
                            if layer.isVisible {
                                CollageLayerImage(layer: layer, quad: layout.viewQuad(layer.quad))
                            }
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .mask(alignment: .topLeading) {
                        Rectangle()
                            .frame(width: layout.frame.width, height: layout.frame.height)
                            .offset(x: layout.frame.minX, y: layout.frame.minY)
                    }
                    // Al separar se trabaja sobre la base: las capas quedan atenuadas.
                    .opacity(splitting ? 0.25 : 1)
                    .allowsHitTesting(false)
                }

                if splitting, compareImage == nil {
                    CollageSplitOverlay(model: model, mask: model.splitMask, frame: layout.frame)
                }

                if compareImage == nil, let target = model.inpaintTarget {
                    CollageInpaintOverlay(mask: model.inpaintMask, quad: layout.viewQuad(target.quad))
                }

                if compareImage == nil, let session = model.expand {
                    CollageExpandOverlay(model: model, insets: session.insets, layout: layout)
                }

                if !busy, let layer = model.selected, layer.isVisible {
                    if model.brushMode != nil {
                        // Con la goma, solo el contorno de la capa (sin tiradores).
                        Path { path in
                            let q = layout.viewQuad(layer.quad)
                            path.move(to: q.corners[0])
                            for i in 1..<4 { path.addLine(to: q.corners[i]) }
                            path.closeSubpath()
                        }
                        .stroke(Theme.region.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .allowsHitTesting(false)
                    } else {
                        CollageSelection(quad: layout.viewQuad(layer.quad), busy: model.cuttingOut.contains(layer.id) || model.rotatingView.contains(layer.id))
                    }
                }

                if viewer.isCropping, compareImage == nil {
                    CropOverlay(viewer: viewer, frame: layout.frame, space: "collage",
                                imageAspect: model.canvasSize.height > 0 ? model.canvasSize.width / model.canvasSize.height : 1)
                }

                // Lazo a medias sobre la capa seleccionada.
                if !busy, model.brushMode != nil, model.brushShape == .lasso, let layer = model.selected {
                    let w = CGFloat(layer.original.width), h = CGFloat(layer.original.height)
                    let points = model.pendingLasso.map {
                        layout.toView(layer.quad.homography.apply(u: $0.x / max(w, 1), v: $0.y / max(h, 1)))
                    }
                    let hover = hoverPoint.map { p in
                        NSEvent.modifierFlags.contains(.shift) && !points.isEmpty ? LayerLasso.snapped(p, from: points[points.count - 1]) : p
                    }
                    PolygonOverlay(points: points, hover: points.isEmpty ? nil : hover, closeRadius: Self.lassoCloseRadius)
                        .allowsHitTesting(false)
                }

                // Cursor del pincel.
                if !busy, model.brushMode != nil, model.brushShape == .brush, model.selected != nil, let p = hoverPoint {
                    Circle()
                        .strokeBorder(model.brushMode == .erase ? Color.white : Theme.region, lineWidth: 1.5)
                        .background(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 0.5).padding(-1))
                        .frame(width: model.brushSize, height: model.brushSize)
                        .offset(x: p.x - model.brushSize / 2, y: p.y - model.brushSize / 2)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(layout), including: busy ? .subviews : .all)
            .coordinateSpace(name: "collage")
            .clipped()
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hoverPoint = p
                case .ended: hoverPoint = nil
                }
            }
        }
    }

    // MARK: Gestos

    private func dragGesture(_ layout: CollageLayout) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("collage"))
            .onChanged { value in
                hoverPoint = value.location
                // Lazo: los puntos se ponen al soltar (cada clic, un vértice).
                if model.brushMode != nil, model.brushShape == .lasso, model.selected != nil { return }
                // Goma / recuperar: se pinta sobre la capa seleccionada.
                if model.brushMode != nil, let layer = model.selected {
                    if !painting {
                        painting = true
                        model.beginStroke()
                    }
                    paint(at: value.location, layer: layer, layout: layout)
                    return
                }
                if drag == nil && !pressedNothing { begin(at: value.startLocation, layout: layout) }
                guard var current = drag else { return }
                let moved = value.translation.width != 0 || value.translation.height != 0
                guard moved else { return }
                if !current.didChange {
                    model.pushUndo()
                    current.didChange = true
                    drag = current
                }
                apply(current, location: value.location, layout: layout)
            }
            .onEnded { value in
                if model.brushMode != nil, model.brushShape == .lasso, let layer = model.selected {
                    lassoClick(at: value.location, layer: layer, layout: layout)
                    return
                }
                if painting {
                    painting = false
                    model.endStroke()
                    return
                }
                if pressedNothing { model.selectedID = nil }
                drag = nil
                pressedNothing = false
            }
    }

    static let lassoCloseRadius: CGFloat = 10

    /// Un clic con el lazo: sobre el primer punto lo cierra; si no, añade un vértice (⇧ = lado recto).
    private func lassoClick(at location: CGPoint, layer: CollageLayer, layout: CollageLayout) {
        let w = CGFloat(layer.original.width), h = CGFloat(layer.original.height)
        let toView = { (p: CGPoint) in layout.toView(layer.quad.homography.apply(u: p.x / max(w, 1), v: p.y / max(h, 1))) }
        let pending = model.pendingLasso
        if model.canCloseLasso, let first = pending.first, toView(first).distance(to: location) <= Self.lassoCloseRadius {
            model.closeLasso()
            return
        }
        var point = location
        if NSEvent.modifierFlags.contains(.shift), let last = pending.last { point = LayerLasso.snapped(location, from: toView(last)) }
        guard let uv = layer.quad.homography.invert(layout.toCanvas(point)) else { return }
        model.addLassoPoint(CGPoint(x: uv.x * w, y: uv.y * h))
    }

    /// Lleva un punto de pantalla a píxeles de la imagen de la capa (aunque esté girada o en perspectiva).
    private func paint(at location: CGPoint, layer: CollageLayer, layout: CollageLayout) {
        guard let uv = layer.quad.homography.invert(layout.toCanvas(location)) else { return }
        let w = CGFloat(layer.original.width), h = CGFloat(layer.original.height)
        let imagePoint = CGPoint(x: uv.x * w, y: uv.y * h)
        // Píxeles de pantalla por píxel de imagen (aproximado si hay perspectiva).
        let screenPerPixel = layout.scale * layer.quad.approximateSize.width / max(w, 1)
        let radius = model.brushSize / 2 / max(screenPerPixel, 0.0001)
        model.continueStroke(to: imagePoint, radius: radius)
    }

    private func begin(at point: CGPoint, layout: CollageLayout) {
        // 1) Tiradores de la capa seleccionada.
        if let layer = model.selected, layer.isVisible,
           let handle = CollageSelection.handle(at: point, quad: layout.viewQuad(layer.quad)) {
            drag = CollageDrag(layerID: layer.id, handle: handle, startQuad: layer.quad, startPoint: point)
            return
        }
        // 2) La capa más alta bajo el puntero: se selecciona y se mueve.
        if let layer = model.layer(at: layout.toCanvas(point)) {
            model.selectedID = layer.id
            drag = CollageDrag(layerID: layer.id, handle: .move, startQuad: layer.quad, startPoint: point)
            return
        }
        // 3) Nada: al soltar se quita la selección.
        pressedNothing = true
    }

    private func apply(_ d: CollageDrag, location: CGPoint, layout: CollageLayout) {
        let flags = NSEvent.modifierFlags
        let delta = CGVector(dx: (location.x - d.startPoint.x) / layout.scale,
                             dy: (location.y - d.startPoint.y) / layout.scale)
        let pointer = layout.toCanvas(location)
        let quad: CollageQuad
        switch d.handle {
        case .move:
            var m = delta
            // ⇧: solo en horizontal o en vertical.
            if flags.contains(.shift) {
                if abs(m.dx) > abs(m.dy) { m.dy = 0 } else { m.dx = 0 }
            }
            quad = d.startQuad.translated(by: m)
        case .corner(let i):
            if flags.contains(.command) {
                // ⌘: perspectiva / distorsión, mueve solo esa esquina.
                quad = d.startQuad.movingCorner(i, to: d.startQuad.corners[i] + delta)
            } else {
                quad = d.startQuad.scaledFromCorner(i, to: pointer)
            }
        case .edge(let e):
            quad = d.startQuad.stretchedEdge(e, by: delta)
        case .rotate:
            let c = d.startQuad.center
            let start = layout.toCanvas(d.startPoint)
            var angle = atan2(pointer.y - c.y, pointer.x - c.x) - atan2(start.y - c.y, start.x - c.x)
            // ⇧: de 15 en 15 grados.
            if flags.contains(.shift) {
                let step = CGFloat.pi / 12
                angle = (angle / step).rounded() * step
            }
            quad = d.startQuad.rotated(by: angle, around: c)
        }
        model.update(d.layerID) { $0.quad = quad }
    }
}

/// Una capa pintada en su cuadrilátero con una transformación proyectiva (como Photoshop).
private struct CollageLayerImage: View {
    let layer: CollageLayer
    /// Cuadrilátero en coordenadas de pantalla.
    let quad: CollageQuad

    var body: some View {
        let size = quad.approximateSize
        let w = max(size.width, 1), h = max(size.height, 1)
        return Image(nsImage: layer.image)
            .resizable()
            .interpolation(.high)
            .frame(width: w, height: h)
            .opacity(layer.opacity)
            .projectionEffect(Self.projection(quad, width: w, height: h))
            .allowsHitTesting(false)
    }

    /// Lleva un rectángulo de `width × height` puntos al cuadrilátero (también en perspectiva).
    static func projection(_ quad: CollageQuad, width w: CGFloat, height h: CGFloat) -> ProjectionTransform {
        let hm = quad.homography
        var t = CATransform3DIdentity
        t.m11 = hm.a / w; t.m12 = hm.d / w; t.m14 = hm.g / w
        t.m21 = hm.b / h; t.m22 = hm.e / h; t.m24 = hm.h / h
        t.m41 = hm.c; t.m42 = hm.f; t.m44 = 1
        return ProjectionTransform(t)
    }
}

/// Marco de transformación: esquinas, lados y tirador de giro.
private struct CollageSelection: View {
    let quad: CollageQuad
    var busy = false

    static let handleRadius: CGFloat = 9
    static let rotateDistance: CGFloat = 28

    static func rotatePoint(_ q: CollageQuad) -> CGPoint {
        let top = q.edgeMidpoint(0)
        let dir = top - q.center
        let len = max(dir.length, 1)
        return top + dir * (rotateDistance / len)
    }

    /// Tirador bajo el puntero (en coordenadas de pantalla), si lo hay.
    static func handle(at p: CGPoint, quad q: CollageQuad) -> CollageHandle? {
        let r = handleRadius + 3
        if p.distance(to: rotatePoint(q)) <= r { return .rotate }
        for i in 0..<4 where p.distance(to: q.corners[i]) <= r { return .corner(i) }
        for e in 0..<4 where p.distance(to: q.edgeMidpoint(e)) <= r { return .edge(e) }
        return nil
    }

    var body: some View {
        let rotate = Self.rotatePoint(quad)
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: quad.corners[0])
                for i in 1..<4 { path.addLine(to: quad.corners[i]) }
                path.closeSubpath()
                path.move(to: quad.edgeMidpoint(0))
                path.addLine(to: rotate)
            }
            .stroke(Theme.region, lineWidth: 1.5)

            ForEach(0..<4, id: \.self) { i in
                handle(at: quad.corners[i], size: 11, square: true)
                handle(at: quad.edgeMidpoint(i), size: 8, square: true)
            }
            Circle()
                .fill(Color.white)
                .overlay(Circle().strokeBorder(Theme.region, lineWidth: 1.5))
                .overlay(Image(systemName: "arrow.clockwise").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.region))
                .frame(width: 18, height: 18)
                .offset(x: rotate.x - 9, y: rotate.y - 9)

            if busy {
                ProgressView()
                    .controlSize(.small)
                    .padding(8)
                    .background(Circle().fill(Color.white.opacity(0.9)))
                    .offset(x: quad.center.x - 16, y: quad.center.y - 16)
            }
        }
        .allowsHitTesting(false)
    }

    private func handle(at p: CGPoint, size: CGFloat, square: Bool) -> some View {
        Rectangle()
            .fill(Color.white)
            .overlay(Rectangle().strokeBorder(Theme.region, lineWidth: 1.5))
            .frame(width: size, height: size)
            .offset(x: p.x - size / 2, y: p.y - size / 2)
    }
}

// MARK: - Panel de capas

private struct CollageLayersPanel: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel
    /// Alto disponible para todo el panel.
    var maxHeight: CGFloat = 520
    /// Capa cuyo nombre se está editando (doble clic).
    @State private var renamingID: UUID?
    @State private var renameText = ""
    @FocusState private var renameFocused: Bool

    /// Alto de la lista: el de sus filas, hasta lo que queda libre tras los controles de la capa
    /// seleccionada (a partir de ahí, se desplaza).
    private var listHeight: CGFloat {
        let controls: CGFloat = model.selected == nil ? 0 : (model.brushMode == nil ? 190 : 290)
        let available = max(110, maxHeight - 70 - controls)
        var rows = model.layers.count + 1 + model.baseHistory.count
        if model.layers.isEmpty { rows += 1 }
        if model.cleaningBase || model.canRetryClean { rows += 1 }
        if model.inpaintRunning > 0 { rows += 1 }
        if model.expanding { rows += 1 }
        return min(available, CGFloat(rows) * 44 + 4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Capas")
                Spacer()
                Button { model.add(chooseImages()) } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Añadir objetos (PNG recortados o fotos)")
                .accessibilityLabel("Añadir objetos")
            }

            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 4) {
                    // Arriba = delante.
                    ForEach(Array(model.layers.reversed())) { layer in
                        row(layer).id(layer.id)
                    }
                    if model.layers.isEmpty {
                        Text("Añade objetos con + , arrastrándolos aquí o con ⌘V.")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                    }
                    baseRow
                    // Versiones anteriores del fondo (ocultas), la más reciente arriba.
                    ForEach(Array(model.baseHistory.reversed())) { version in
                        baseVersionRow(version)
                    }
                    cleanBaseRow
                    jobRows
                }
            }
            .scrollIndicators(.visible)
            .frame(height: listHeight)
            // La capa que se selecciona en el lienzo queda a la vista en la lista.
            .onChange(of: model.selectedID) {
                if let id = model.selectedID { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) } }
                if renamingID != model.selectedID { renamingID = nil }
            }
            }

            if model.base != nil {
                RoomCameraControls(model: model)
            }

            if let layer = model.selected {
                Divider()
                selectedControls(layer)
            }
        }
        .padding(12)
        .surfaceStyle(cornerRadius: 14)
    }

    private func row(_ layer: CollageLayer) -> some View {
        let selected = model.selectedID == layer.id
        return HStack(spacing: 8) {
            thumb(layer.image)
            if renamingID == layer.id {
                TextField("Nombre de la capa", text: $renameText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .focused($renameFocused)
                    .onSubmit { commitRename(layer.id) }
                    .onExitCommand { renamingID = nil }
                    .onChange(of: renameFocused) { if !renameFocused, renamingID == layer.id { commitRename(layer.id) } }
            } else {
                Text(layer.name)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if model.cuttingOut.contains(layer.id) || model.rotatingView.contains(layer.id) {
                ProgressView().controlSize(.mini)
            }
            Button { model.edit(layer.id) { $0.isVisible.toggle() } } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .font(.system(size: 11))
                    .foregroundStyle(layer.isVisible ? Theme.textPrimary : Theme.textSecondary)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(layer.isVisible ? "Ocultar capa" : "Mostrar capa")
            .accessibilityLabel(layer.isVisible ? "Ocultar «\(layer.name)»" : "Mostrar «\(layer.name)»")
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.region.opacity(0.14) : Color.clear))
        .contentShape(Rectangle())
        // El clic selecciona al momento (sin esperar a ver si llega un segundo clic) y el doble
        // clic, además, abre el nombre para cambiarlo.
        .onTapGesture { model.selectedID = layer.id }
        .simultaneousGesture(TapGesture(count: 2).onEnded { beginRename(layer) })
        .help("Clic: seleccionar · Doble clic: cambiar el nombre")
        .contextMenu {
            Button("Cambiar el nombre…") { beginRename(layer) }
            Button("Duplicar") { model.duplicate(layer.id) }
            Button(layer.isVisible ? "Ocultar" : "Mostrar") { model.edit(layer.id) { $0.isVisible.toggle() } }
            Divider()
            Button("Traer al frente") { model.moveToEdge(layer.id, front: true) }
            Button("Enviar al fondo") { model.moveToEdge(layer.id, front: false) }
            Divider()
            Button("Borrar capa", role: .destructive) { model.remove(layer.id) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Capa «\(layer.name)»\(layer.isVisible ? "" : ", oculta")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.selectedID = layer.id }
        .accessibilityAction(named: layer.isVisible ? "Ocultar" : "Mostrar") { model.edit(layer.id) { $0.isVisible.toggle() } }
        .accessibilityAction(named: "Cambiar el nombre") { beginRename(layer) }
    }

    private func beginRename(_ layer: CollageLayer) {
        model.selectedID = layer.id
        renameText = layer.name
        renamingID = layer.id
        renameFocused = true
    }

    private func commitRename(_ id: UUID) {
        guard renamingID == id else { return }
        renamingID = nil
        model.renameLayer(id, to: renameText)
    }

    private var baseRow: some View {
        HStack(spacing: 8) {
            if let base = model.base { thumb(base.image) }
            Text(model.base?.name ?? "Fondo").font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .truncationMode(.tail)
                .help(model.base?.name ?? "Fondo")
            Spacer(minLength: 4)
            Menu {
                Button("Elegir otra foto…") {
                    if let url = chooseImages(allowsMultiple: false).first { model.setBase(url) }
                }
                if let url = state.focusedURL, !VideoModel.isVideo(url) {
                    Button("Usar la imagen seleccionada") { model.setBase(url) }
                }
                Divider()
                Button("Empezar un collage nuevo", role: .destructive) { model.reset() }
            } label: {
                Text("Cambiar").font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.placeholder.opacity(0.5)))
    }

    /// Una versión anterior del fondo: oculta, con el ojo para volver a ella.
    private func baseVersionRow(_ version: CollageBaseVersion) -> some View {
        HStack(spacing: 8) {
            thumb(version.base.image).opacity(0.6)
            Text(version.base.name)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Button { model.showBaseVersion(version.id) } label: {
                Image(systemName: "arrow.uturn.backward.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!model.canSwitchBase)
            .help("Versión anterior del fondo. Pulsa para usarla como fondo: la actual pasa a esta lista (⌘Z lo deshace).")
            .accessibilityLabel("Usar «\(version.base.name)» como fondo")
        }
        .padding(5)
        .contextMenu {
            Button("Usar esta versión como fondo") { model.showBaseVersion(version.id) }
                .disabled(!model.canSwitchBase)
            Button("Eliminar esta versión", role: .destructive) { model.removeBaseVersion(version.id) }
        }
    }

    /// Inpaint o ampliación en marcha (se puede seguir trabajando mientras tanto).
    @ViewBuilder
    private var jobRows: some View {
        if model.inpaintRunning > 0 {
            jobRow(model.inpaintRunning > 1 ? "\(model.inpaintRunning) inpaints en marcha…" : "Inpaint en marcha…",
                   help: "Al terminar, el resultado entra como capa nueva y la de origen queda oculta.")
        }
        if model.expanding {
            jobRow("Ampliando el lienzo…",
                   help: "Se está pidiendo a BFL el lienzo nuevo. Al terminar, el fondo crece y las capas siguen en su sitio.")
        }
    }

    private func jobRow(_ text: String, help: String) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 5)
        .help(help)
    }

    /// Estado de la base tras «Separar en capas»: limpiándose, o pendiente de limpiar si falló.
    @ViewBuilder
    private var cleanBaseRow: some View {
        if model.cleaningBase {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Limpiando la base (Borrar)…")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 5)
            .help("Se está pidiendo a BFL la base sin los objetos separados. Mientras tanto puedes seguir moviendo las capas.")
        } else if model.canRetryClean {
            Button { model.retryCleanBase(state: state) } label: {
                Label("Limpiar la base", systemImage: "eraser")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 5)
            .help("La base todavía contiene los objetos separados (la petición a Borrar falló o se canceló). Vuelve a pedirla sin ellos.")
        }
    }

    private func thumb(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: 30, height: 30)
            .background(
                // Cuadros para ver la transparencia.
                Image(systemName: "checkerboard.rectangle").resizable().opacity(0.08)
            )
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    @ViewBuilder
    private func selectedControls(_ layer: CollageLayer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            brushControls(layer)

            CutoutControls(model: model, layer: layer)
                .id(layer.id)

            RotateViewControls(model: model, layer: layer)
                .id(layer.id)

            if model.roomCamera != nil {
                RealSizeControls(model: model, layer: layer)
                    .id(layer.id)
            }

            HStack(spacing: 6) {
                Text("Opacidad").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                Slider(value: Binding(
                    get: { layer.opacity },
                    set: { value in model.update(layer.id) { $0.opacity = value } }
                ), in: 0.1...1, onEditingChanged: { editing in
                    if editing { model.pushUndo() }
                })
                .controlSize(.mini)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                iconButton("arrow.left.and.right.righttriangle.left.righttriangle.right", "Voltear en horizontal") {
                    model.edit(layer.id) { $0.quad = $0.quad.flippedHorizontally }
                }
                iconButton("arrow.up.and.down.righttriangle.up.righttriangle.down", "Voltear en vertical") {
                    model.edit(layer.id) { $0.quad = $0.quad.flippedVertically }
                }
                iconButton("square.2.layers.3d.top.filled", "Traer hacia delante") { model.move(layer.id, by: 1) }
                iconButton("square.2.layers.3d.bottom.filled", "Enviar hacia atrás") { model.move(layer.id, by: -1) }
                iconButton("plus.square.on.square", "Duplicar (⌘D)") { model.duplicate(layer.id) }
                iconButton("arrow.counterclockwise", "Quitar giro, estiramiento y perspectiva") { model.resetTransform(layer.id) }
                iconButton("trash", "Borrar capa (⌫)", color: Theme.danger) { model.remove(layer.id) }
            }
        }
    }

    @ViewBuilder
    private func brushControls(_ layer: CollageLayer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Herramienta", selection: $model.brushMode) {
                Text("Mover").tag(CollageModel.BrushMode?.none)
                Text("Goma").tag(CollageModel.BrushMode?.some(.erase))
                Text("Recuperar").tag(CollageModel.BrushMode?.some(.restore))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("Mover/transformar (V) · Goma: borra partes de la capa (E) · Recuperar: vuelve a pintar lo borrado (R)")

            if model.brushMode != nil {
                Picker("Forma", selection: $model.brushShape) {
                    Text("Pincel").tag(CollageModel.BrushShape.brush)
                    Text("Lazo").tag(CollageModel.BrushShape.lasso)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help("Pincel: pinta a mano · Lazo (L): clic en cada esquina para hacer un polígono de lados rectos; clic en el primer punto o ↩ para cerrarlo. ⇧ = lado horizontal, vertical o a 45°; ⌫ quita el último punto; Esc lo descarta.")
                .onChange(of: model.brushShape) { model.cancelLasso() }
                .onChange(of: model.brushMode) { model.cancelLasso() }
            }
            if model.brushMode != nil, model.brushShape == .lasso {
                Picker("Zona", selection: $model.lassoArea) {
                    Text(model.brushMode == .restore ? "Recuperar dentro" : "Borrar dentro").tag(LayerLasso.Area.inside)
                    Text(model.brushMode == .restore ? "Recuperar fuera" : "Borrar fuera").tag(LayerLasso.Area.outside)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help("Dentro: solo lo que rodea el lazo · Fuera: todo lo demás (para quedarte solo con un objeto, rodéalo y «Borrar fuera»).")
                Text(model.pendingLasso.isEmpty ? "Clic en cada esquina; clic en el primer punto o ↩ para cerrar."
                                                : "\(model.pendingLasso.count) puntos · ↩ cierra · ⌫ quita el último · Esc descarta")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
            }
            if model.brushMode != nil, model.brushShape == .brush {
                HStack(spacing: 6) {
                    Text("Tamaño").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    Slider(value: $model.brushSize, in: 4...400)
                        .controlSize(.mini)
                    Text("\(Int(model.brushSize))").font(.system(size: 10)).monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 26, alignment: .trailing)
                }
                .help("Tamaño del pincel ([ y ] para cambiarlo)")
            }
            if layer.mask != nil {
                Button("Recuperar todo lo borrado") { model.clearMask(layer.id) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.region)
            }
        }
    }

    private func iconButton(_ icon: String, _ help: String, color: Color = Theme.textPrimary,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.control))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Barras

private struct CollageToolbar: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel
    @ObservedObject var viewer: ViewerZoom
    @Binding var compareImage: NSImage?

    var body: some View {
        HStack(spacing: 0) {
            Menu {
                Button("Renombrar…") { renameProject() }
                Button("Mostrar en Finder") { model.revealProjectInFinder() }
                Divider()
                Button("Nuevo collage") { model.reset() }
                if !model.recentProjects.isEmpty {
                    Menu("Abrir") {
                        ForEach(model.recentProjects) { project in
                            Button("\(project.url == model.projectURL ? "✓ " : "")\(project.name) · \(project.modified.formatted(date: .abbreviated, time: .shortened))") {
                                model.open(project, state: state)
                            }
                            .disabled(project.url == model.projectURL)
                        }
                    }
                }
                if let current = model.recentProjects.first(where: { $0.url == model.projectURL }) {
                    Divider()
                    Button("Mover este collage a la Papelera…", role: .destructive) { confirmDelete(current) }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.3.layers.3d")
                        .font(.system(size: 13))
                    // El nombre del collage, a la vista (se guarda solo).
                    Text(model.projectName.isEmpty ? "Sin guardar" : model.projectName)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 150, alignment: .leading)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 6)
                .frame(height: 28)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Proyecto: \(model.projectName.isEmpty ? "collage sin guardar" : model.projectName)")
            .help("Proyecto: \(model.projectName.isEmpty ? "collage sin guardar" : "«\(model.projectName)»"). Se guarda solo en «Collages/Proyectos», dentro de la carpeta de salida. Desde aquí puedes renombrarlo, abrir otro o empezar uno nuevo.")
            divider
            ToolIconButton(icon: "photo.badge.plus", help: "Añadir objetos") { model.add(chooseImages()) }
            if state.imageModel.isGoogle {
                // Con Nano Banana elegido, la separación automática tiene su propio botón.
                ToolIconButton(icon: AppIcon.nanoBanana, label: "Capas",
                               help: model.cleaningBase
                                   ? "Capas con Nano Banana: espera a que termine de limpiarse la base"
                                   : "Capas con Nano Banana 3: separa la foto base en un fondo reconstruido y una capa por objeto, cada una en su sitio, para moverlas y retocarlas por separado. Se abre la barra con el coste antes de enviar nada.",
                               isActive: model.split != nil && model.splitEngine.isGoogle) {
                    if model.split != nil {
                        model.cancelSplit()
                    } else {
                        compareImage = nil
                        viewer.cancelCrop()
                        model.beginSplit(nanoBanana: true)
                    }
                }
                .disabled(!model.canSplit && model.split == nil)
            }
            ToolIconButton(icon: "square.on.square.dashed",
                           help: model.cleaningBase
                               ? "Separar en capas: espera a que termine de limpiarse la base"
                               : "Separar en capas (S): elige objetos de la foto base y pasan a ser capas que puedes mover; la base queda limpia, sin hueco",
                           isActive: model.split != nil) {
                if model.split != nil {
                    model.cancelSplit()
                } else {
                    compareImage = nil
                    viewer.cancelCrop()
                    model.beginSplit()
                }
            }
            .disabled(!model.canSplit && model.split == nil)
            ToolIconButton(icon: "paintbrush.pointed",
                           help: "Inpaint (I): pinta una zona de la capa seleccionada (o del fondo, si no hay ninguna) y escribe qué poner. El resultado entra como capa nueva y la anterior queda oculta",
                           isActive: model.inpaint != nil) {
                if model.inpaint != nil {
                    model.cancelInpaint()
                } else {
                    compareImage = nil
                    viewer.cancelCrop()
                    model.beginInpaint()
                }
            }
            .disabled(!model.canInpaint && model.inpaint == nil)
            ToolIconButton(icon: "arrow.up.left.and.arrow.down.right",
                           help: model.canExpand || model.expand != nil
                               ? "Ampliar el lienzo (A): arrastra el marco fuera del fondo y FLUX rellena lo nuevo. Las capas se quedan exactamente en su sitio"
                               : "Ampliar el lienzo: espera a que terminen las peticiones en marcha sobre el fondo",
                           isActive: model.expand != nil) {
                if model.expand != nil {
                    model.cancelExpand()
                } else {
                    compareImage = nil
                    viewer.cancelCrop()
                    model.beginExpand()
                }
            }
            .disabled(!model.canExpand && model.expand == nil)
            divider
            ToolIconButton(icon: "arrow.uturn.backward", help: "Deshacer (⌘Z)") { model.undo() }
                .disabled(!model.canUndo)
            ToolIconButton(icon: "arrow.uturn.forward", help: "Rehacer (⇧⌘Z)") { model.redo() }
                .disabled(!model.canRedo)
            divider
            ToolIconButton(icon: "rectangle.split.2x1",
                           help: "Antes / Después: comparar la foto base con el collage",
                           isActive: compareImage != nil) {
                toggleCompare()
            }
            .disabled(model.split != nil || model.inpaint != nil || model.expand != nil)
            ToolIconButton(icon: "crop",
                           help: "Recortar: el collage recortado se guarda como imagen nueva en la tira",
                           isActive: viewer.isCropping) {
                if viewer.isCropping {
                    viewer.cancelCrop()
                } else {
                    compareImage = nil
                    model.brushMode = nil
                    viewer.startCrop()
                }
            }
            .disabled(model.split != nil || model.inpaint != nil || model.expand != nil)
            if viewer.isCropping {
                CropActionButtons(viewer: viewer, imageAspect: canvasAspect) { applyCrop() }
            }
            Spacer(minLength: 8)
            ZoomButtons(zoom: $viewer.zoom, pan: $viewer.pan, minZoom: viewer.minZoom, maxZoom: viewer.maxZoom)
            divider
            Image(systemName: "questionmark.circle")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 8)
                .help("""
                Arrastra un objeto para moverlo (⇧ = recto).
                Esquinas: escalar sin deformar. ⌘ + esquina: perspectiva.
                Lados: más ancho, estrecho, alto o bajo.
                Círculo de arriba: girar (⇧ = de 15 en 15°).
                Flechas: mover un poco · ⌘D duplicar · ⌫ borrar · ⌘Z deshacer.
                Goma (E) y Recuperar (R) pintan sobre la capa seleccionada; [ y ] cambian el tamaño; V o Esc vuelven a mover.
                Lazo (L): clic en cada esquina y en el primer punto (o ↩) para borrar o recuperar dentro o fuera, con lados rectos (⇧ = horizontal, vertical o 45°).
                Separar en capas (S): clic en los objetos de la base, o píntalos a mano, y «Separar» (⌘↩).
                Inpaint (I): pinta una zona de la capa seleccionada o del fondo y escribe qué poner.
                Ampliar el lienzo (A): arrastra el marco fuera del fondo.
                Las versiones anteriores quedan ocultas en el panel de capas: el ojo las recupera.
                Zoom: ⌘ + rueda o pellizco; con zoom, dos dedos desplazan el lienzo.
                """)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .surfaceStyle(cornerRadius: 14)
        // Mismo ancho que la caja de abajo.
        .frame(maxWidth: Theme.barWidth)
        .padding(.horizontal, 28)
    }

    private var divider: some View {
        Rectangle().fill(Theme.border).frame(width: 1, height: 18).padding(.horizontal, 4)
    }

    private var canvasAspect: CGFloat {
        let size = model.canvasSize
        return size.height > 0 ? size.width / size.height : 1
    }

    private func toggleCompare() {
        if compareImage != nil {
            compareImage = nil
            return
        }
        viewer.cancelCrop()
        guard let flat = model.flatten() else { return }
        compareImage = NSImage(cgImage: flat, size: NSSize(width: flat.width, height: flat.height))
    }

    /// Guarda el collage aplanado y su recorte como imagen nueva (en la tira, con aviso «Listo · Ver»).
    private func applyCrop() {
        guard let rect = viewer.cropRect else { return }
        viewer.cancelCrop()
        do {
            let flattened = try model.saveFlattened()
            let state = state
            state.saveCrop(of: flattened, rect: rect, label: "Recorte del collage") { url in
                if state.focusedURL != url {
                    state.readyNotice = ReadyNotice(url: url, label: "Recorte del collage")
                }
            }
        } catch {
            state.alert = AppAlert(title: "No se ha podido recortar", message: error.localizedDescription)
        }
    }

    /// El collage va a la Papelera de macOS (se puede recuperar) y se empieza uno nuevo.
    private func confirmDelete(_ project: CollageProjectSummary) {
        let alert = NSAlert()
        alert.messageText = "¿Mover «\(project.name)» a la Papelera?"
        alert.informativeText = "Se quita de los collages guardados. Las imágenes que hayas generado con él siguen en la tira y en el Historial."
        alert.addButton(withTitle: "Mover a la Papelera")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.deleteProject(project)
        model.reset()
    }

    private func renameProject() {
        let alert = NSAlert()
        alert.messageText = "Nombre del collage"
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = model.projectName.isEmpty ? CollageModel.defaultName() : model.projectName
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn {
            model.rename(field.stringValue)
        }
    }
}

private struct CollageBar: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel
    @ObservedObject private var runner: ToolRunner

    init(model: CollageModel) {
        _model = ObservedObject(wrappedValue: model)
        _runner = ObservedObject(wrappedValue: model.runner)
    }

    var body: some View {
        ToolBarContainer {
            HStack(alignment: .top, spacing: 8) {
                TextField("Indicaciones extra (opcional): luz de tarde, más ordenado, estilo nórdico…",
                          text: $model.extraPrompt, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .lineLimit(1...3)
                    .padding(.horizontal, 6)
                    .padding(.top, 5)
                PromptLibraryMenu(library: state.library)
                PromptEnhanceButton(text: $model.extraPrompt) {
                    PromptEnhancer.Context(kind: .edit, editField: .global)
                }
            }

            HStack(spacing: 8) {
                ImageModelChip()
                ChipPicker(icon: "viewfinder", title: "Resolución", options: model.model.editResolutions,
                           selection: $model.resolution, label: { ImageModel.resolutionLabel($0) })
                ChipPicker(icon: "square.grid.2x2", title: "Número de imágenes", options: [1, 2, 3, 4],
                           selection: $model.count, label: { $0 == 1 ? "1 imagen" : "\($0) imágenes" })
                Button { model.sendOriginals.toggle() } label: {
                    Chip(icon: model.sendOriginals ? "checkmark.square" : "square",
                         text: "Enviar fotos originales", isActive: model.sendOriginals)
                }
                .buttonStyle(.plain)
                .help("Envía también las fotos de cada objeto como referencia, para que FLUX respete mejor cómo son (texturas, etiquetas). Máximo 9.")
                Button { model.keepBackground.toggle() } label: {
                    Chip(icon: model.keepBackground ? "checkmark.square" : "square",
                         text: "Mantener el fondo", isActive: model.keepBackground)
                }
                .buttonStyle(.plain)
                .help("Solo cambian los objetos y un margen a su alrededor (sombras, reflejos, bordes); el resto de la foto queda igual, así que el punto de vista no se mueve. Desactívalo para que el modelo pueda cambiar la luz de toda la escena o proyectar sombras largas.")

                Spacer(minLength: 8)

                if !runner.isRunning {
                    CostHint(tool: "Collage", count: model.count,
                             known: model.model.knownPrice(resolution: model.resolution).map { $0 * 100 },
                             usesImageModel: true)
                }
                if runner.isRunning {
                    ProgressView().controlSize(.small)
                    Text(runner.runningCount > 1 ? "\(runner.runningCount) en marcha" : runner.status)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                    Button("Cancelar") { runner.cancel() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.danger)
                }

                Button { model.generate(state: state) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold))
                        Text("Hacer realista").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Theme.onAction)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Capsule().fill(Theme.action.opacity(model.canGenerate ? 1 : 0.3)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canGenerate)
                .help(model.layers.isEmpty
                      ? "Añade al menos un objeto encima de la base"
                      : "Junta el collage y \(model.model.displayName) lo convierte en una foto realista (⌘↩)")
            }
        }
    }
}

// MARK: - Separar en capas

/// Sobre la base, mientras se separa: los objetos detectados resaltados (clic = elegir) y el
/// pincel o el polígono para marcar a mano lo que no se detecta.
private struct CollageSplitOverlay: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel
    @ObservedObject var mask: MaskToolModel
    /// Dónde está la base en pantalla (coordenadas del lienzo «collage»).
    let frame: CGRect
    @State private var current: MaskStroke?
    @State private var hover: CGPoint?
    @State private var hoverID: UUID?

    static let closeRadius: CGFloat = 9

    var body: some View {
        let session = model.split
        let paints = session?.paints == true
        ZStack(alignment: .topLeading) {
            ForEach(session?.candidates ?? []) { candidate in
                Image(nsImage: candidate.overlay)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: frame.width, height: frame.height)
                    .opacity(candidate.isSelected ? 0.62 : (hoverID == candidate.id ? 0.38 : 0.16))
                    .offset(x: frame.minX, y: frame.minY)
                    .allowsHitTesting(false)
            }

            if paints {
                Canvas { ctx, size in
                    MaskPaint.draw(in: &ctx, size: size, strokes: mask.strokes + (current.map { [$0] } ?? []),
                                   inverted: mask.inverted)
                }
                .frame(width: frame.width, height: frame.height)
                .opacity(0.55)
                .offset(x: frame.minX, y: frame.minY)
                .allowsHitTesting(false)

                if mask.shape == .polygon {
                    PolygonOverlay(points: mask.pendingPolygon.map(denormalized), hover: hover,
                                   closeRadius: Self.closeRadius)
                        .allowsHitTesting(false)
                } else if let hover {
                    let r = mask.brushRadius * frame.width
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 1.5)
                        .background(Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: 3))
                        .frame(width: r * 2, height: r * 2)
                        .offset(x: hover.x - r, y: hover.y - r)
                        .allowsHitTesting(false)
                }
            }

            if session?.isDetecting == true {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Buscando objetos…").font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(.regularMaterial))
                .offset(x: frame.midX - 75, y: frame.midY - 16)
                .allowsHitTesting(false)
            }

            Color.clear
                .frame(width: frame.width, height: frame.height)
                .contentShape(Rectangle())
                .offset(x: frame.minX, y: frame.minY)
                .gesture(activeGesture(paints: paints))
                .onContinuousHover(coordinateSpace: .named("collage")) { phase in
                    switch phase {
                    case .active(let p):
                        hover = p
                        hoverID = paints ? nil : candidate(at: p)
                    case .ended:
                        hover = nil
                        hoverID = nil
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func normalized(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max((p.x - frame.minX) / max(frame.width, 1), 0), 1),
                y: min(max((p.y - frame.minY) / max(frame.height, 1), 0), 1))
    }

    private func denormalized(_ p: CGPoint) -> CGPoint {
        CGPoint(x: frame.minX + p.x * frame.width, y: frame.minY + p.y * frame.height)
    }

    private func candidate(at location: CGPoint) -> UUID? {
        let p = normalized(location)
        return model.splitCandidate(u: Double(p.x), v: Double(p.y))
    }

    private func activeGesture(paints: Bool) -> AnyGesture<DragGesture.Value> {
        if !paints { return pickGesture() }
        return mask.shape == .polygon ? polygonGesture() : paintGesture()
    }

    /// Elegir: un clic sobre un objeto resaltado lo marca o lo desmarca; fuera de ellos, SAM 3
    /// recorta lo que hay debajo (con la clave de fal.ai). ⇧ suma una zona, ⌥ la quita.
    private func pickGesture() -> AnyGesture<DragGesture.Value> {
        let gesture = DragGesture(minimumDistance: 0, coordinateSpace: .named("collage"))
            .onEnded { value in
                let moved: CGFloat = abs(value.translation.width) + abs(value.translation.height)
                guard moved < 6 else { return }
                let p = normalized(value.location)
                let flags = NSEvent.modifierFlags
                model.pick(u: Double(p.x), v: Double(p.y), adding: flags.contains(.shift),
                           removing: flags.contains(.option), state: state)
                hoverID = candidate(at: value.location)
            }
        return AnyGesture(gesture)
    }

    /// Polígono: cada clic añade un vértice; un clic sobre el primero lo cierra.
    private func polygonGesture() -> AnyGesture<DragGesture.Value> {
        let gesture = DragGesture(minimumDistance: 0, coordinateSpace: .named("collage"))
            .onEnded { value in
                hover = value.location
                if mask.canClosePolygon, let first = mask.pendingPolygon.first {
                    let p = denormalized(first)
                    let dx: CGFloat = p.x - value.location.x
                    let dy: CGFloat = p.y - value.location.y
                    if (dx * dx + dy * dy).squareRoot() <= Self.closeRadius {
                        mask.closePolygon()
                        return
                    }
                }
                mask.addPolygonPoint(normalized(value.location))
            }
        return AnyGesture(gesture)
    }

    private func paintGesture() -> AnyGesture<DragGesture.Value> {
        let gesture = DragGesture(minimumDistance: 0, coordinateSpace: .named("collage"))
            .onChanged { value in
                hover = value.location
                let point = normalized(value.location)
                if current == nil {
                    // Sin nada marcado no hay nada que desmarcar: se pinta directamente.
                    if mask.isEraser && mask.maskIsEmpty { mask.isEraser = false }
                    current = MaskStroke(points: [point], radius: mask.brushRadius, erases: mask.isEraser)
                } else {
                    current?.points.append(point)
                }
            }
            .onEnded { _ in
                if let stroke = current { mask.add(stroke) }
                current = nil
            }
        return AnyGesture(gesture)
    }
}

/// Barra inferior mientras se separa en capas: elegir, pintar o describir con texto, y confirmar.
private struct CollageSplitBar: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject var model: CollageModel
    @ObservedObject var mask: MaskToolModel

    var body: some View {
        let session = model.split ?? SplitSession()
        let ready = session.selectedCount + (model.hasPaintedObject ? 1 : 0)
        let busy = model.splitStatus != nil
        // Seedream no pasa por elegir objetos: devuelve la base y las capas ya hechas.
        let layerize = session.mode == .text && model.splitEngine.regenerates
        ToolBarContainer {
            HStack(spacing: 8) {
                switch session.mode {
                case .paint:
                    MaskBrushControls(model: mask, paintHelp: "el objeto que quieres separar (pintar sobre uno ya elegido lo completa)")
                case .text:
                    textControls(busy: busy)
                case .pick:
                    Image(systemName: "hand.point.up.left")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                    Text(pickHint(session, clicks: settings.hasFalKey))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            // Alto fijo suficiente para los controles del pincel: la barra no salta al aparecer.
            .frame(minHeight: 34)

            if layerize, model.hasSplitEngineKey {
                if model.splitEngine.isGoogle {
                    Label("Nano Banana 3 devuelve el fondo ya reconstruido y cada objeto en su capa, colocado en su sitio y con lo que quedaba tapado redibujado. Como lo vuelve a dibujar, texturas, textos pequeños o caras pueden variar un poco; tu foto original queda guardada como fondo oculto.",
                          systemImage: "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label("\(model.splitEngine.displayName) regenera las capas y el fondo: pueden no coincidir con tu foto original (texturas, textos, caras). SAM 3 conserva los píxeles originales.",
                          systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Picker("", selection: Binding(
                    get: { model.split?.mode ?? .pick },
                    set: { model.split?.mode = $0 }
                )) {
                    Label("Elegir", systemImage: "hand.point.up.left").tag(SplitSession.Mode.pick)
                    Label("Pintar", systemImage: "paintbrush").tag(SplitSession.Mode.paint)
                    Label("Texto", systemImage: "text.cursor").tag(SplitSession.Mode.text)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 270)
                .disabled(busy)
                .help("Elegir: clic en los objetos que la app ha detectado o, con la API key de fal.ai, en cualquier mueble para que SAM 3 lo recorte · Pintar: marca a mano, con pincel o polígono, un objeto que no se detecta (p. ej. un mueble dentro de una estancia) · Texto: separación automática con Nano Banana 3 (clave de Google) o con un modelo de fal.ai (su clave); puedes escribir qué separar")

                if session.mode == .paint {
                    Button { model.addPaintedObject() } label: {
                        Chip(icon: "plus", text: "Añadir")
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.hasPaintedObject)
                    .help("Lo pintado pasa a contar como un objeto y el pincel queda libre para marcar otro. Si toca un objeto ya elegido (en violeta), se funde con él: sirve para completar lo que la detección dejó fuera, como las patas o el armazón de un mueble. Si no lo pulsas, lo pintado se añade al separar.")
                }

                if !layerize {
                    // Lo pintado aún sin añadir puede fundirse con un objeto elegido: no se cuenta aparte.
                    Text(model.hasPaintedObject && session.selectedCount > 0
                         ? (session.selectedCount == 1 ? "1 objeto elegido + lo pintado" : "\(session.selectedCount) objetos elegidos + lo pintado")
                         : (ready == 0 ? "Ningún objeto elegido" : (ready == 1 ? "1 objeto elegido" : "\(ready) objetos elegidos")))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }

                Spacer(minLength: 8)

                if let status = model.splitStatus {
                    ProgressView().controlSize(.small)
                    Text(status)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    // Con una petición en marcha solo se ofrece pararla (dos botones rojos juntos confunden).
                    Button(model.splitEngine.isGoogle ? "Parar" : "Parar la búsqueda") { model.cancelTextSplit() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.danger)
                        .help("Cancela la petición y sigue en «Separar en capas». Si \(model.splitEngine.isGoogle ? "Google" : "fal.ai") ya la había empezado, puede cobrarla.")
                } else {
                    costText(session: session, layerize: layerize)
                    Button("Salir") { model.cancelSplit() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.danger)
                        .help("Salir sin separar nada (Esc)")
                }

                if layerize {
                    actionButton(model.splitEngine.isGoogle ? "Separar en capas" : "Separar con Seedream", enabled: model.canRunTextSplit,
                                 help: "Envía la foto base a \(model.splitEngine.displayName) y aplica lo que devuelve: un fondo reconstruido y una capa por elemento (⌘↩). Se deshace con ⌘Z.") {
                        model.runTextSplit(state: state)
                    }
                } else {
                    actionButton(ready > 1 && !model.hasPaintedObject ? "Separar \(ready) objetos" : "Separar", enabled: ready > 0 && !busy,
                                 help: "Cada objeto elegido pasa a ser una capa en su mismo sitio y la base se limpia (⌘↩). Se deshace con ⌘Z.") {
                        model.confirmSplit(state: state)
                    }
                }
            }
        }
    }

    /// Campo de texto, motor y «Buscar» (o la explicación si falta la clave de fal.ai).
    @ViewBuilder
    private func textControls(busy: Bool) -> some View {
        if !model.hasSplitEngineKey {
            Image(systemName: "key")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
            Text(model.splitEngine.isGoogle
                 ? "Separar con Nano Banana 3 necesita la API key de Google (Gemini). Mientras tanto puedes separar con «Elegir» y «Pintar»."
                 : "\(model.splitEngine.displayName) es de fal.ai y necesita su API key. Mientras tanto puedes separar con «Elegir» y «Pintar»\(settings.hasGoogleKey ? ", o cambiar el motor a Nano Banana 3" : "").")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Abrir Ajustes") { state.mode = .settings }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .underline()
            if settings.hasFalKey || settings.hasGoogleKey {
                // Hay clave para otro motor: que se pueda cambiar sin salir.
                enginePicker(busy: busy)
            }
        } else {
            TextField(textPlaceholder, text: $model.splitPrompt)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 6)
                .disabled(busy)
                .onSubmit { model.runTextSplit(state: state) }
                .help(model.splitEngine.isGoogle
                      ? "Opcional: escribe los objetos que quieres como capas, separados por comas («sofá, alfombra, mesa de centro»). Sin texto, Nano Banana 3 elige los principales (hasta 8)."
                      : model.splitEngine == .qwenLayered
                      ? "Con Qwen el texto es opcional: describe la foto si quieres orientar qué separa («living room with sofa, coffee table and armchair»). Sin texto, separa los elementos principales él solo."
                      : "Con SAM 3, separa los objetos con comas o «y»: se hace una búsqueda por cada uno. Los nombres cortos y en inglés («lamp», «wooden table») suelen funcionar mejor.")
            enginePicker(busy: busy)
            if model.splitEngine == .qwenLayered {
                ChipPicker(icon: "square.3.layers.3d", title: "Capas", options: Array(LayerSeparation.qwenLayerRange),
                           selection: $model.qwenLayers, label: { "\($0 - 1) objetos" })
                    .disabled(busy)
                    .help("Cuántas capas pide a Qwen: el fondo más este número de objetos. Cada imagen devuelta, el fondo incluido, cuesta unos 0,05 $. Si junta dos muebles en una capa o se deja alguno, pide más.")
            }
            if !model.splitEngine.regenerates {
                Button { model.runTextSplit(state: state) } label: {
                    Chip(icon: "magnifyingglass", text: "Buscar", isActive: true)
                }
                .buttonStyle(.plain)
                .disabled(!model.canRunTextSplit)
                .help(model.splitEngine == .qwenLayered
                      ? "Envía la foto a Qwen Image Layered (tarda unos 30 s) y deja cada objeto que separe elegido en violeta (↩). Quita con un clic en «Elegir» los que no quieras, y después «Separar»."
                      : "Busca lo escrito con SAM 3 y lo deja elegido en violeta (↩). Después, «Separar».")
            }
        }
    }

    /// Motor de la separación automática: Nano Banana 3 (Google) o los de fal.ai.
    private func enginePicker(busy: Bool) -> some View {
        ChipPicker(icon: model.splitEngine.isGoogle ? AppIcon.nanoBanana : "cpu", title: "Motor",
                   options: SeparationEngine.allCases, selection: $model.splitEngine, label: { $0.displayName })
            .disabled(busy)
            .help("Nano Banana 3 (Google): separa él solo, devuelve el fondo reconstruido y cada objeto en su capa, redibujando lo tapado. SAM 3: busca los objetos que escribas y conserva sus píxeles originales; la base se limpia con Borrar. Qwen Layered: separa él solo los objetos principales en capas, también con tus píxeles originales (usa su contorno, no su dibujo, que sale a baja resolución). Seedream Layerize: el modelo devuelve el fondo reconstruido y las capas, todo regenerado.")
    }

    private var textPlaceholder: String {
        switch model.splitEngine {
        case .nanoBanana: return "Qué separar (opcional): sofá, alfombra, mesa de centro…"
        case .sam3: return "Nombres cortos, separados por comas: mesa, lámpara, butaca…"
        case .qwenLayered: return "Descripción de la foto (opcional): salón con sofá, mesa y butaca…"
        case .seedreamPro, .seedream55: return "Qué separar (opcional): la mesa y la lámpara…"
        }
    }

    /// Coste aproximado de lo que se va a lanzar.
    @ViewBuilder
    private func costText(session: SplitSession, layerize: Bool) -> some View {
        let fal = model.hasSplitEngineKey ? model.splitCost : nil
        if layerize, let fal, model.splitEngine.isGoogle {
            Text("Google: \(fal.text), según las capas · 1–2 min")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .help("Nano Banana 3 cobra cada capa como una imagen (unos 0,03 $ a 1K y 0,05 $ a 2K) más su razonamiento. No se sabe de antemano cuántas capas saldrán: el intervalo va de 2 a 8 objetos. El importe exacto aparece al terminar. No hace falta Borrar: el fondo limpio lo devuelve el modelo.")
        } else if layerize, let fal {
            Text("fal.ai: \(fal.text), según las capas")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .help("\(model.splitEngine.displayName) cobra por cada capa que genera y no se sabe de antemano cuántas saldrán: el intervalo va de la base con una capa al máximo de 16 capas. No hace falta Borrar: la base limpia la devuelve el modelo.")
        } else if session.mode == .text, let fal {
            Text("Buscar: \(fal.text) (fal.ai) · Limpiar: ≈ 3 créditos")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .help(model.splitEngine == .qwenLayered
                      ? "Qwen Image Layered cuesta unos 0,05 $ por imagen devuelta (\(model.qwenLayers), el fondo incluido). Al separar, rellenar el hueco de la base usa «Borrar» de BFL: una sola petición, unos 0,03 $."
                      : "SAM 3 cuesta unos 0,005 $ por objeto escrito (una petición cada uno). Al separar, rellenar el hueco de la base usa «Borrar» de BFL: una sola petición, unos 0,03 $.")
        } else if session.mode == .pick, settings.hasFalKey {
            Text("Clic con SAM 3: \(LayerSeparation.estimatedCost(engine: .sam3, objectCount: 1, basePixels: 0).text) (fal.ai) · Limpiar: ≈ 3 créditos")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .help("Elegir un objeto ya resaltado es gratis. Un clic fuera de ellos (o con ⇧/⌥ para afinar) es una petición a SAM 3 de fal.ai, unos 0,005 $. Al separar, rellenar el hueco de la base usa «Borrar» de BFL: una sola petición, unos 0,03 $.")
        } else {
            Text("Limpiar la base: ≈ 3 créditos")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .help("Separar los objetos es gratis (se hace en el Mac). Rellenar el hueco que dejan en la base usa «Borrar» de BFL: una sola petición para todos los objetos, unos 0,03 $ por megapíxel.")
        }
    }

    private func actionButton(_ title: String, enabled: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "square.on.square.dashed").font(.system(size: 13, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(Theme.onAction)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Capsule().fill(Theme.action.opacity(enabled ? 1 : 0.3)))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!enabled)
        .help(help)
    }

    /// `clicks`: hay clave de fal.ai, así que un clic fuera de lo detectado lo recorta SAM 3.
    private func pickHint(_ session: SplitSession, clicks: Bool) -> String {
        if session.isDetecting { return "Buscando objetos en la foto base…" }
        if clicks {
            let refine = "⇧-clic suma una zona al último objeto y ⌥-clic sobre un objeto le quita esa zona."
            if session.candidates.isEmpty {
                return "Haz clic en un mueble y SAM 3 lo recorta (en violeta). \(refine)"
            }
            return "Clic en un objeto violeta: elegirlo o quitarlo. Clic en otro mueble: SAM 3 lo recorta. \(refine) Si un bloque violeta tapa varios muebles, ⌥-clic lo descarta."
        }
        if session.detectedCount == 0 {
            return "No se ha detectado ningún objeto. Pasa a «Pintar» y márcalo a mano, o descríbelo en «Texto». Con una API key de fal.ai (Ajustes), un clic aquí recorta el mueble."
        }
        let found = session.detectedCount == 1 ? "1 objeto detectado" : "\(session.detectedCount) objetos detectados"
        return "\(found) (en violeta). Haz clic en los que quieras separar. Si a uno le falta un trozo, elígelo y píntalo encima en «Pintar»; si falta entero, márcalo en «Pintar» o descríbelo en «Texto»."
    }
}

// MARK: - Inpaint

/// Pincel y polígono sobre la capa (o el fondo) que se va a rellenar. Se pinta en coordenadas de
/// la imagen de la capa, así que vale aunque esté girada o en perspectiva.
private struct CollageInpaintOverlay: View {
    @ObservedObject var mask: MaskToolModel
    /// Cuadrilátero de la capa en pantalla (coordenadas del lienzo «collage»).
    let quad: CollageQuad
    @State private var current: MaskStroke?
    @State private var hover: CGPoint?

    static let closeRadius: CGFloat = 9

    var body: some View {
        let size = quad.approximateSize
        let w = max(size.width, 1), h = max(size.height, 1)
        ZStack(alignment: .topLeading) {
            Canvas { ctx, canvasSize in
                MaskPaint.draw(in: &ctx, size: canvasSize, strokes: mask.strokes + (current.map { [$0] } ?? []),
                               inverted: mask.inverted)
            }
            .frame(width: w, height: h)
            .opacity(0.55)
            .projectionEffect(CollageLayerImage.projection(quad, width: w, height: h))
            .allowsHitTesting(false)

            // Contorno de lo que se rellena.
            Path { path in
                path.move(to: quad.corners[0])
                for i in 1..<4 { path.addLine(to: quad.corners[i]) }
                path.closeSubpath()
            }
            .stroke(Theme.region.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .allowsHitTesting(false)

            if mask.shape == .polygon {
                PolygonOverlay(points: mask.pendingPolygon.map(toView), hover: hover, closeRadius: Self.closeRadius)
                    .allowsHitTesting(false)
            } else if let hover {
                let r = CGFloat(mask.brushRadius) * w
                Circle()
                    .strokeBorder(Color.white, lineWidth: 1.5)
                    .background(Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: 3))
                    .frame(width: r * 2, height: r * 2)
                    .offset(x: hover.x - r, y: hover.y - r)
                    .allowsHitTesting(false)
            }

            Color.clear
                .contentShape(Rectangle())
                .gesture(mask.shape == .polygon ? polygonGesture() : paintGesture())
                .onContinuousHover(coordinateSpace: .named("collage")) { phase in
                    switch phase {
                    case .active(let p): hover = p
                    case .ended: hover = nil
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// De pantalla a la imagen de la capa (0–1).
    private func normalized(_ p: CGPoint) -> CGPoint? {
        quad.homography.invert(p)
    }

    private func toView(_ p: CGPoint) -> CGPoint {
        quad.homography.apply(u: p.x, v: p.y)
    }

    private func polygonGesture() -> AnyGesture<DragGesture.Value> {
        let gesture = DragGesture(minimumDistance: 0, coordinateSpace: .named("collage"))
            .onEnded { value in
                hover = value.location
                if mask.canClosePolygon, let first = mask.pendingPolygon.first {
                    let p = toView(first)
                    let dx: CGFloat = p.x - value.location.x
                    let dy: CGFloat = p.y - value.location.y
                    if (dx * dx + dy * dy).squareRoot() <= Self.closeRadius {
                        mask.closePolygon()
                        return
                    }
                }
                guard let point = normalized(value.location) else { return }
                mask.addPolygonPoint(CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1)))
            }
        return AnyGesture(gesture)
    }

    private func paintGesture() -> AnyGesture<DragGesture.Value> {
        let gesture = DragGesture(minimumDistance: 0, coordinateSpace: .named("collage"))
            .onChanged { value in
                hover = value.location
                guard let point = normalized(value.location) else { return }
                if current == nil {
                    // Sin nada marcado no hay nada que desmarcar: se pinta directamente.
                    if mask.isEraser && mask.maskIsEmpty { mask.isEraser = false }
                    current = MaskStroke(points: [point], radius: mask.brushRadius, erases: mask.isEraser)
                } else {
                    current?.points.append(point)
                }
            }
            .onEnded { _ in
                if let stroke = current { mask.add(stroke) }
                current = nil
            }
        return AnyGesture(gesture)
    }
}

/// Barra inferior del inpaint: pincel, qué poner y «Rellenar».
private struct CollageInpaintBar: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel
    @ObservedObject var mask: MaskToolModel

    var body: some View {
        let name = model.inpaintTarget?.name ?? "Fondo"
        ToolBarContainer {
            HStack(spacing: 8) {
                MaskBrushControls(model: mask, paintHelp: "la zona que quieres cambiar")
                Spacer(minLength: 0)
            }
            // Alto fijo suficiente para los controles del pincel: la barra no salta al aparecer.
            .frame(minHeight: 34)

            HStack(alignment: .top, spacing: 8) {
                TextField("Qué poner en la zona pintada de «\(name)»: una planta, quitar la mancha, madera clara…",
                          text: $model.inpaintPrompt, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .lineLimit(1...3)
                    .padding(.horizontal, 6)
                    .padding(.top, 5)
                PromptEnhanceButton(text: $model.inpaintPrompt) {
                    PromptEnhancer.Context(kind: .edit, editField: .global)
                }
            }

            HStack(spacing: 8) {
                ImageModelChip()
                Text(model.model.supportsMask
                     ? "Solo se envía «\(name)», con la zona pintada como máscara."
                     : "Solo se envía «\(name)»; del resultado se pega únicamente la zona pintada.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .help("Las demás capas no se envían ni se tocan. Con FLUX 3.1 y Nano Banana 3 la zona va como máscara; con FLUX 3 y Klein se señala su caja en el prompt. En todos los casos, lo de fuera de la zona pintada queda idéntico.")

                Spacer(minLength: 8)

                CostHint(tool: "Inpaint", known: model.model.knownPrice(resolution: "1k").map { $0 * 100 },
                         usesImageModel: true)

                Button("Cancelar") { model.cancelInpaint() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.danger)
                    .help("Salir sin rellenar nada (Esc)")

                Button { model.runInpaint(state: state) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "paintbrush.pointed").font(.system(size: 13, weight: .semibold))
                        Text("Rellenar").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Theme.onAction)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Capsule().fill(Theme.action.opacity(model.canRunInpaint ? 1 : 0.3)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canRunInpaint)
                .help(model.canRunInpaint
                      ? "\(model.model.displayName) rellena la zona pintada (⌘↩). El resultado entra como capa nueva «Inpaint – \(name)» y «\(name)» queda oculta; ⌘Z lo deshace."
                      : "Pinta la zona que debe cambiar y escribe qué quieres en ella")
            }
        }
    }
}

// MARK: - Ampliar el lienzo

/// El marco del lienzo nuevo alrededor del fondo: se tira de sus lados y esquinas hacia fuera.
private struct CollageExpandOverlay: View {
    @ObservedObject var model: CollageModel
    let insets: CollageExpand.Insets
    let layout: CollageLayout
    @State private var drag: (horizontal: Int, vertical: Int, start: CollageExpand.Insets)?

    static let grabRadius: CGFloat = 16

    /// El marco en pantalla.
    private var rect: CGRect {
        let s = layout.scale, f = layout.frame
        let left = CGFloat(insets.left) * s, top = CGFloat(insets.top) * s
        let right = CGFloat(insets.right) * s, bottom = CGFloat(insets.bottom) * s
        return CGRect(x: f.minX - left, y: f.minY - top, width: f.width + left + right, height: f.height + top + bottom)
    }

    /// Tiradores: (horizontal, vertical) con -1 = izquierda/arriba, 1 = derecha/abajo, 0 = centro.
    private static let handles: [(Int, Int)] = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]

    private func point(_ handle: (Int, Int), in r: CGRect) -> CGPoint {
        CGPoint(x: handle.0 < 0 ? r.minX : (handle.0 > 0 ? r.maxX : r.midX),
                y: handle.1 < 0 ? r.minY : (handle.1 > 0 ? r.maxY : r.midY))
    }

    var body: some View {
        let r = rect
        ZStack(alignment: .topLeading) {
            // Lo nuevo, sombreado; el fondo actual queda a la vista.
            Path { path in
                path.addRect(r)
                path.addRect(layout.frame)
            }
            .fill(Theme.region.opacity(0.14), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            Path { $0.addRect(r) }
                .stroke(Theme.region, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .allowsHitTesting(false)

            ForEach(0..<Self.handles.count, id: \.self) { i in
                let p = point(Self.handles[i], in: r)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.region, lineWidth: 1.5))
                    .frame(width: 10, height: 10)
                    .offset(x: p.x - 5, y: p.y - 5)
                    .allowsHitTesting(false)
            }

            Color.clear
                .contentShape(Rectangle())
                .gesture(dragGesture(r))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func dragGesture(_ r: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("collage"))
            .onChanged { value in
                if drag == nil {
                    // El tirador más cercano a donde se ha pulsado.
                    var best: (Int, Int)?
                    var bestDistance = Self.grabRadius
                    for handle in Self.handles {
                        let p = point(handle, in: r)
                        let dx: CGFloat = p.x - value.startLocation.x
                        let dy: CGFloat = p.y - value.startLocation.y
                        let distance = (dx * dx + dy * dy).squareRoot()
                        if distance <= bestDistance {
                            best = handle
                            bestDistance = distance
                        }
                    }
                    // Fuera de los tiradores, vale cualquier punto de un lado.
                    if best == nil {
                        let grab = Self.grabRadius
                        let insideX = value.startLocation.x > r.minX - grab && value.startLocation.x < r.maxX + grab
                        let insideY = value.startLocation.y > r.minY - grab && value.startLocation.y < r.maxY + grab
                        if insideY, abs(value.startLocation.x - r.minX) <= grab { best = (-1, 0) }
                        else if insideY, abs(value.startLocation.x - r.maxX) <= grab { best = (1, 0) }
                        else if insideX, abs(value.startLocation.y - r.minY) <= grab { best = (0, -1) }
                        else if insideX, abs(value.startLocation.y - r.maxY) <= grab { best = (0, 1) }
                    }
                    guard let best else { return }
                    drag = (best.0, best.1, insets)
                }
                guard let drag else { return }
                let delta = CGVector(dx: value.translation.width / max(layout.scale, 0.0001),
                                     dy: value.translation.height / max(layout.scale, 0.0001))
                let limit = CollageExpand.maxInset(baseSize: model.canvasSize)
                model.expand?.insets = drag.start.dragged(horizontal: drag.horizontal, vertical: drag.vertical,
                                                          by: delta, limit: limit)
            }
            .onEnded { _ in drag = nil }
    }
}

/// Barra inferior de ampliar el lienzo: tamaño nuevo, coste, indicaciones y «Ampliar».
private struct CollageExpandBar: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel

    var body: some View {
        let plan = model.expandPlan
        ToolBarContainer {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                Text("Arrastra los lados o las esquinas del marco hacia fuera del fondo. Lo sombreado es lo que rellenará FLUX.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            // Alto fijo suficiente para los controles del pincel: la barra no salta al aparecer.
            .frame(minHeight: 34)

            TextField("Qué debe aparecer en lo nuevo (opcional): más pared, suelo de madera, cielo…",
                      text: $model.expandPrompt)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 6)

            HStack(spacing: 8) {
                Button { model.growExpand(by: 0.25) } label: { Chip(icon: "plus.magnifyingglass", text: "+25 % por lado") }
                    .buttonStyle(.plain)
                    .help("Agranda el marco un 25 % del fondo por los cuatro lados")
                Button { model.expand?.insets = CollageExpand.Insets() } label: {
                    Chip(icon: "arrow.counterclockwise", text: "Restablecer")
                }
                .buttonStyle(.plain)
                .disabled(plan == nil)

                if let plan {
                    Text("Lienzo nuevo: \(plan.canvasWidth) × \(plan.canvasHeight) px · ≈ \(Int((plan.cost * 100).rounded())) créditos (\(Self.money(plan.cost)) $)")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .help("Ampliar de BFL cuesta unos 10 créditos (0,10 $) por megapíxel del lienzo pedido, con un mínimo de 20 créditos por petición. El lienzo no puede pasar de 4 MP: si el nuevo es mayor, se pide más pequeño y se lleva a su tamaño. El fondo actual se conserva píxel a píxel a su resolución.")
                } else {
                    Text("Tamaño actual: \(Int(model.canvasSize.width)) × \(Int(model.canvasSize.height)) px")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }

                Spacer(minLength: 8)

                Button("Cancelar") { model.cancelExpand() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.danger)
                    .help("Salir sin ampliar (Esc)")

                Button { model.runExpand(state: state) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 13, weight: .semibold))
                        Text("Ampliar lienzo").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Theme.onAction)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Capsule().fill(Theme.action.opacity(plan != nil ? 1 : 0.3)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(plan == nil)
                .help(plan != nil
                      ? "Pide a Ampliar el lienzo nuevo (⌘↩). El fondo crece y todas las capas siguen en su sitio; el fondo anterior queda como versión oculta y ⌘Z lo deshace."
                      : "Arrastra antes el marco fuera del fondo")
            }
        }
    }

    private static func money(_ value: Double) -> String {
        String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
    }
}

// MARK: - Vacío

private struct CollageEmptyState: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.textSecondary)
            Text("Collage")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Elige una foto base (por ejemplo, la librería del salón) y coloca encima objetos: libros, cuencos, lámparas… Muévelos, escálalos y ajusta su perspectiva. Después, «Hacer realista» lo convierte en una foto.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            HStack(spacing: 10) {
                Button {
                    if let url = chooseImages(allowsMultiple: false).first { model.setBase(url) }
                } label: {
                    Chip(icon: "photo", text: "Elegir foto base…", isActive: true)
                }
                .buttonStyle(.plain)
                if let url = state.focusedURL, !VideoModel.isVideo(url) {
                    Button { model.setBase(url) } label: {
                        Chip(icon: "photo.on.rectangle", text: "Usar la imagen seleccionada")
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("También puedes arrastrar una foto aquí o pegarla con ⌘V.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)

            if !model.recentProjects.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Seguir con un collage guardado")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(model.recentProjects.prefix(12)) { project in
                                RecentCollageCard(project: project) { model.open(project, state: state) }
                                    .contextMenu {
                                        Button("Abrir") { model.open(project, state: state) }
                                        Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([project.url]) }
                                        Button("Mover a la Papelera", role: .destructive) { model.deleteProject(project) }
                                    }
                            }
                        }
                    }
                }
                .frame(maxWidth: 720)
                .padding(.top, 18)
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { model.reloadRecentProjects() }
    }
}

private struct RecentCollageCard: View {
    let project: CollageProjectSummary
    let action: () -> Void
    @State private var thumbnail: NSImage?

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.placeholder)
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().scaledToFill()
                    } else {
                        Image(systemName: "square.3.layers.3d").foregroundStyle(Theme.textSecondary)
                    }
                }
                .frame(width: 150, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                Text(project.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(project.layerCount) objetos · \(project.modified.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 150)
        }
        .buttonStyle(.plain)
        .task(id: project.modified) {
            // Sin caché: la miniatura cambia cada vez que se guarda el collage.
            let url = project.preview
            thumbnail = await Task.detached { NSImage(contentsOf: url) }.value
        }
    }
}

/// «Quitar fondo» y su control: borde, suavizado, quitar el recorte y ajustar la caja.
private struct CutoutControls: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel
    let layer: CollageLayer
    @State private var edge: Double = 0
    @State private var feather: Double = 1

    private var busy: Bool { model.cuttingOut.contains(layer.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if layer.autoMask == nil {
                Button { model.removeBackground(layer.id, state: state) } label: {
                    Label(busy ? "Quitando fondo…" : "Quitar fondo", systemImage: "wand.and.rays")
                        .font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.region.opacity(0.14)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.region.opacity(0.5)))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .help("Detecta el objeto con el recorte de sujetos de macOS (gratis, sin internet). No borra nada: después puedes ajustar el borde, recuperar partes con el pincel o quitar el recorte.")
                if layer.isCutOut {
                    // Capas recortadas con la versión anterior (la foto se sustituyó por el recorte).
                    Button("Volver a la foto original") { model.restoreOriginalPhoto(layer.id, state: state) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.region)
                }
            } else {
                HStack {
                    SectionLabel("Recorte")
                    Spacer()
                    Button("Quitar recorte") { model.removeCutout(layer.id) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.danger)
                        .help("Vuelve a verse la foto entera (también lo borrado con la goma). ⌘Z lo deshace.")
                }
                slider("Borde", value: $edge, range: -20...20, hint: "Encoger (−) o agrandar (+) el recorte: + recupera lo que se ha comido, − quita restos de fondo.")
                slider("Suavizar", value: $feather, range: 0...10, hint: "Difumina el borde para que se integre mejor.")
                HStack(spacing: 10) {
                    Button("Ajustar caja al objeto") { model.fitBoxToContent(layer.id) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.region)
                        .help("Recorta la caja de la capa a lo que se ve, para moverla y escalarla más cómodamente.")
                }
                Text("Para retocar zonas concretas, usa Goma (E) o Recuperar (R). Si después mueves Borde o Suavizar, esos retoques se pierden.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { edge = layer.maskEdge; feather = layer.maskFeather }
        .onChange(of: layer.maskEdge) { edge = layer.maskEdge }
        .onChange(of: layer.maskFeather) { feather = layer.maskFeather }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, hint: String) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                .frame(width: 52, alignment: .leading)
            // Se aplica al soltar, para que vaya fluido.
            Slider(value: value, in: range, onEditingChanged: { editing in
                if !editing { model.adjustCutout(layer.id, edge: edge, feather: feather) }
            })
            .controlSize(.mini)
            Text(String(format: "%+.0f", value.wrappedValue))
                .font(.system(size: 10)).monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 24, alignment: .trailing)
        }
        .help(hint)
    }
}


/// «Girar vista»: pide a fal.ai la pieza de la capa vista desde otro ángulo (para que un mueble
/// descargado coincida con la perspectiva de la habitación).
private struct RotateViewControls: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel
    let layer: CollageLayer
    @State private var open = false
    @State private var side: ViewRotation.Side = .frontRight
    /// Altura de la cámara en grados: la exacta de la cámara leída o una de las fijas.
    @State private var degrees: Double = 0

    private var busy: Bool { model.rotatingView.contains(layer.id) }
    /// Grados con los que se ve la pieza donde está (redondeados), si hay cámara leída y apoya en el suelo.
    private var cameraDegrees: Double? {
        model.roomPlacement(layer.id).map { min(ViewRotation.maxVertical, max(ViewRotation.minVertical, $0.elevation.rounded())) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "rotate.3d").font(.system(size: 11))
                    Text("Girar vista").font(.system(size: 11, weight: .medium))
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 9))
                }
                .foregroundStyle(Theme.textPrimary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Vuelve a dibujar la pieza vista desde otro ángulo (fal.ai), para que coincida con la perspectiva de la habitación.")
            .onChange(of: open) {
                // Con la cámara leída, se propone la altura que corresponde a donde está la capa.
                if open { model.measureContent(layer.id) }
                if open, let exact = cameraDegrees { degrees = exact }
            }

            if open {
                Picker("Vista", selection: $side) {
                    ForEach(ViewRotation.Side.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .controlSize(.small)
                .help("Desde dónde se ve la pieza, respecto a su frente.")
                Picker("Altura", selection: $degrees) {
                    if let exact = cameraDegrees, !ViewRotation.Height.allCases.contains(where: { $0.degrees == exact }) {
                        Text("Según la cámara (\(Int(exact))°)").tag(exact)
                    }
                    ForEach(ViewRotation.Height.allCases) { height in
                        Text(cameraDegrees == height.degrees ? "\(height.title) (según la cámara)" : height.title).tag(height.degrees)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .help("Altura de la cámara. Con la cámara leída se propone la exacta para donde está la pieza.")
                if let exact = cameraDegrees {
                    HStack(spacing: 4) {
                        Text("Aquí se ve a \(Int(exact))° desde arriba.")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if exact != degrees {
                            Button("Usar") { degrees = exact }
                                .buttonStyle(.link)
                                .font(.system(size: 10))
                        }
                    }
                } else if model.roomCamera != nil {
                    Text("Apoya la pieza en el suelo para que se proponga su altura.")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }
                HStack(spacing: 6) {
                    if busy {
                        ProgressView().controlSize(.mini)
                        Text("Girando…").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    } else if let cost = model.rotateViewCost(layer.id) {
                        Text("≈ " + cost.formatted(.number.precision(.fractionLength(2))) + " $ (fal.ai)")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Button("Girar") { model.rotateView(layer.id, side: side, verticalDegrees: degrees, state: state) }
                        .controlSize(.small)
                        .disabled(busy)
                        .help("Sustituye la foto de la capa por la vista elegida. Se deshace con ⌘Z.")
                }
                Text("Inventa las caras que no se ven en la foto: revisa los detalles. Si la capa estaba recortada, se vuelve a quitar el fondo.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}


/// Rejilla del suelo (cuadros de medio metro) y línea del horizonte de la cámara leída. La
/// rejilla solo se ve donde la foto es suelo (no cruza paredes ni muebles).
private struct RoomGridOverlay: View {
    let camera: RoomCamera
    let floorMask: CGImage?
    let layout: CollageLayout

    var body: some View {
        ZStack(alignment: .topLeading) {
            grid
                .mask(alignment: .topLeading) {
                    if let floorMask {
                        Image(decorative: floorMask, scale: 1)
                            .resizable()
                            .interpolation(.medium)
                            .frame(width: layout.frame.width, height: layout.frame.height)
                            .offset(x: layout.frame.minX, y: layout.frame.minY)
                    } else {
                        Rectangle()
                            .frame(width: layout.frame.width, height: layout.frame.height)
                            .offset(x: layout.frame.minX, y: layout.frame.minY)
                    }
                }
            if let left = camera.horizonY(atX: 0), let right = camera.horizonY(atX: camera.imageWidth) {
                Path { path in
                    path.move(to: layout.toView(CGPoint(x: 0, y: left)))
                    path.addLine(to: layout.toView(CGPoint(x: camera.imageWidth, y: right)))
                }
                .stroke(Color.red.opacity(0.75), style: StrokeStyle(lineWidth: 1.2, dash: [6, 4]))
            }
        }
        .allowsHitTesting(false)
    }

    private var grid: some View {
        Path { path in
            for line in camera.floorGrid() {
                path.addLines(line.map(layout.toView))
            }
        }
        .stroke(Color.cyan.opacity(0.7), lineWidth: 0.9)
    }
}

/// «Leer la cámara» de la foto base: altura, campo de visión, rejilla del suelo.
private struct RoomCameraControls: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: CollageModel

    var body: some View {
        if let camera = model.roomCamera {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "camera.viewfinder").font(.system(size: 11))
                    Text("Cámara a").font(.system(size: 11))
                    CameraHeightField(model: model, meters: camera.cameraHeight)
                    Text("m · campo \(Int(camera.fieldOfView.rounded()))°")
                        .font(.system(size: 11))
                    Spacer()
                    Button { model.forgetRoomCamera() } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textSecondary)
                    .help("Olvidar la cámara leída")
                    .accessibilityLabel("Olvidar la cámara leída")
                }
                Toggle("Rejilla del suelo (0,5 m) y horizonte", isOn: $model.showRoomGrid)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.system(size: 11))
            }
            .help("Cámara y suelo leídos de la foto base. Las alturas y tamaños son estimados: compruébalos con la rejilla.")
        } else {
            HStack(spacing: 6) {
                if model.readingRoom {
                    ProgressView().controlSize(.mini)
                    Text("Leyendo la cámara…").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                } else {
                    Button { model.readRoomCamera(state: state) } label: {
                        Label("Leer la cámara", systemImage: "camera.viewfinder").font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .help("Calcula con fal.ai (MoGe-3) el suelo y la cámara de la foto base: rejilla en metros, horizonte, ángulo con el que se ve cada mueble y su tamaño real.")
                    Spacer()
                    if let cost = model.readRoomCost {
                        Text("≈ " + cost.formatted(.number.precision(.fractionLength(2))) + " $ (fal.ai)")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
    }
}

/// Tamaño real de la capa según dónde apoya en el suelo de la habitación.
private struct RealSizeControls: View {
    @ObservedObject var model: CollageModel
    let layer: CollageLayer
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        if let width = model.realWidth(layer.id), let placement = model.roomPlacement(layer.id) {
            HStack(spacing: 6) {
                Text("Ancho real").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                TextField("cm", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 56)
                    .focused($focused)
                    .onSubmit(apply)
                Text("cm").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("a \(placement.distance.formatted(.number.precision(.fractionLength(1)))) m")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
            }
            .help("Lo que mide de ancho la pieza donde está apoyada, según la cámara leída. Escribe su ancho real (p. ej. 220) y pulsa Intro para ponerla a escala.")
            .onAppear {
                model.measureContent(layer.id)
                text = String(Int(width.rounded()))
            }
            .onChange(of: Int(width.rounded())) { if !focused { text = String(Int(width.rounded())) } }
        } else {
            Text("Apoya la pieza en el suelo para ver su tamaño real. Las piezas de pared (cuadros, manillas…) o encima de un mueble de la foto no se miden.")
                .fixedSize(horizontal: false, vertical: true)
                .font(.system(size: 10))
                .foregroundStyle(Theme.textSecondary)
                .onAppear { model.measureContent(layer.id) }
        }
    }

    private func apply() {
        let clean = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let value = Double(clean), value > 0 { model.setRealWidth(layer.id, centimeters: value) }
        focused = false
    }
}


/// Altura de la cámara editable: si se sabe (o para cuadrar una medida conocida), todos los
/// tamaños reales se ajustan; los ángulos no cambian.
private struct CameraHeightField: View {
    @ObservedObject var model: CollageModel
    let meters: Double
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("m", text: $text)
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .font(.system(size: 11))
            .frame(width: 46)
            .focused($focused)
            .onSubmit(apply)
            .onAppear { text = format(meters) }
            .onChange(of: meters) { if !focused { text = format(meters) } }
            .help("Altura de la cámara sobre el suelo, estimada. Si la sabes, corrígela y pulsa Intro: todos los tamaños reales se ajustan.")
    }

    private func format(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }

    private func apply() {
        let clean = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let value = Double(clean), value > 0 { model.calibrateCameraHeight(value) }
        text = format(model.roomCamera?.cameraHeight ?? meters)
        focused = false
    }
}

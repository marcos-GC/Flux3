import AppKit
import FluxCore
import SwiftUI

/// Historial: todo lo guardado, por días y con las variantes apiladas, con búsqueda y filtro por modo.
struct HistoryView: View {
    @EnvironmentObject private var history: HistoryStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var state: AppState
    @State private var search = ""
    @State private var model = HistoryView.allModels
    @State private var selected: StoredResult?
    @State private var onlyFavorites = false
    /// Pilas desplegadas (por el id de la pila).
    @State private var expanded: Set<String> = []

    static let allModels = "Todos los modos"

    private var filtered: [StoredResult] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return history.items.filter { item in
            (model == Self.allModels || ToolNames.display(item.record.model) == model)
                && (!onlyFavorites || item.record.isFavorite)
                && (query.isEmpty
                    || item.record.prompt.lowercased().contains(query)
                    || (item.record.expandedPrompt?.lowercased().contains(query) ?? false))
        }
    }

    /// Una celda de la rejilla: la imagen y, si encabeza una pila, cuántas versiones tiene.
    private struct Entry: Identifiable {
        let item: StoredResult
        /// Pila que encabeza (nil si no es la primera de una pila de varias).
        var stack: ResultStack?
        var isOpen = false
        var id: String { item.id }
    }

    private struct Day: Identifiable {
        let day: Date
        let count: Int
        let entries: [Entry]
        var id: Date { day }
    }

    /// Lo filtrado, por días; dentro de cada día, las variantes de lo mismo van apiladas.
    private var days: [Day] {
        HistoryStore.groupByDay(filtered).map { group in
            let entries = ResultGrouping.stacks(group.items).flatMap { stack -> [Entry] in
                guard stack.items.count > 1 else { return [Entry(item: stack.top)] }
                guard expanded.contains(stack.id) else { return [Entry(item: stack.top, stack: stack)] }
                return stack.items.enumerated().map { index, item in
                    Entry(item: item, stack: index == 0 ? stack : nil, isOpen: true)
                }
            }
            return Day(day: group.day, count: group.items.count, entries: entries)
        }
    }

    private func toggle(_ stack: ResultStack) {
        if expanded.contains(stack.id) { expanded.remove(stack.id) } else { expanded.insert(stack.id) }
    }

    static func dayTitle(_ day: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: now) { return "Hoy" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "Ayer"
        }
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: now)
        let style = Date.FormatStyle(locale: Locale(identifier: "es_ES")).weekday(.wide).day().month(.wide)
        let text = day.formatted(sameYear ? style : style.year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    var body: some View {
        VStack(spacing: 0) {
            // Por encima de la rejilla, para que el menú del filtro no quede tapado.
            header.zIndex(1)
            if history.items.isEmpty && !history.isLoading {
                empty(icon: "clock", title: "Todavía no hay nada guardado",
                      detail: "Los resultados aparecerán aquí. Se guardan en \(settings.outputFolder.path).")
            } else if filtered.isEmpty && !history.isLoading {
                empty(icon: "magnifyingglass", title: "Sin resultados", detail: "Prueba con otra búsqueda o filtro.")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        ForEach(days) { day in
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(Self.dayTitle(day.day))
                                        .font(.ui(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text("\(day.count)")
                                        .font(.ui(size: 12))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isHeader)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 280), spacing: 16)],
                                          alignment: .leading, spacing: 18) {
                                    ForEach(day.entries) { entry in
                                        cell(entry)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.bottom, 32)
                }
            }
        }
        .onAppear { history.reload() }
        .sheet(item: $selected) { item in
            HistoryDetailView(item: item) { selected = nil }
                .environmentObject(state)
                .environmentObject(history)
        }
    }

    private func cell(_ entry: Entry) -> some View {
        let item = entry.item
        let versions = entry.stack?.items.count
        return HistoryCell(item: item, versions: versions, isOpen: entry.isOpen) {
            if let stack = entry.stack { toggle(stack) }
        }
        // Doble clic: abrir en el Estudio. Un clic: ficha con los detalles.
        .onTapGesture(count: 2) { state.focus(item.fileURL) }
        .onTapGesture { selected = item }
        .help("Clic: ver detalles · Doble clic: abrir en el Estudio")
        // VoiceOver, Control por Voz y teclado: mismas acciones.
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(ToolNames.display(item.record.model)): \(item.record.prompt)")
        .accessibilityValue(versions.map { entry.isOpen ? "\($0) versiones, desplegadas" : "\($0) versiones apiladas" } ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { selected = item }
        .accessibilityAction(named: "Abrir en el Estudio") { state.focus(item.fileURL) }
        .accessibilityAction(named: entry.isOpen ? "Plegar las versiones" : "Mostrar todas las versiones") {
            if let stack = entry.stack { toggle(stack) }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Historial")
                .font(.ui(size: 24, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            if history.isLoading {
                ProgressView().controlSize(.small)
            } else {
                Text("\(filtered.count)")
                    .font(.ui(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            HStack(spacing: 6) {
                Icon("magnifyingglass").foregroundStyle(Theme.textSecondary)
                TextField("Buscar en los prompts", text: $search)
                    .textFieldStyle(.plain)
                    .frame(width: 220)
                if !search.isEmpty {
                    Button { search = "" } label: { Icon("xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .surfaceStyle(cornerRadius: 18)

            ChipPicker(
                icon: "line.3.horizontal.decrease",
                title: "Filtrar por modo",
                options: [Self.allModels] + history.models,
                selection: $model,
                label: { $0 },
                menuEdge: .bottom,
                labeled: true
            )

            Button { onlyFavorites.toggle() } label: {
                Chip(icon: onlyFavorites ? "star.fill" : "star", text: "Favoritas", isActive: onlyFavorites, labeled: true)
            }
            .buttonStyle(.plain)
            .help("Ver solo las imágenes marcadas con la estrella")

            Button { history.reload(force: true) } label: {
                Chip(icon: "arrow.clockwise", text: "Actualizar", labeled: true)
            }
            .buttonStyle(.plain)
            .help("Volver a leer la carpeta de salida")
        }
        .padding(.horizontal, 32)
        .padding(.top, 40)
        .padding(.bottom, 18)
    }

    private func empty(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Icon(icon, size: 30, weight: .light)
            Text(title).font(.ui(size: 15, weight: .medium)).foregroundStyle(Theme.textPrimary)
            Text(detail).font(.ui(size: 12)).multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.textSecondary)
        .frame(maxWidth: 420, maxHeight: .infinity)
    }
}

private struct HistoryCell: View {
    let item: StoredResult
    /// Cuántas versiones tiene la pila que encabeza (nil = no encabeza ninguna).
    var versions: Int?
    var isOpen = false
    var toggleStack: () -> Void = {}
    @State private var thumbnail: NSImage?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().scaledToFill()
                    } else {
                        ShimmerView()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerResult, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cornerResult, style: .continuous)
                        .strokeBorder(hovering ? Theme.textSecondary.opacity(0.5) : Theme.border)
                )
                .overlay(alignment: .topLeading) {
                    if item.isVideo {
                        Icon("play.fill", size: 10)
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(Circle().fill(Color.black.opacity(0.6)))
                            .padding(8)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    FavoriteButton(fileURL: item.fileURL, visibleWhenOff: hovering, size: 13)
                        .padding(8)
                }
                .overlay(alignment: .bottomTrailing) {
                    if let versions {
                        Button(action: toggleStack) {
                            HStack(spacing: 4) {
                                Icon(isOpen ? "chevron.up" : "square.stack", size: 10, weight: .medium)
                                Text(isOpen ? "Plegar" : "\(versions)")
                                    .font(.ui(size: 11, weight: .medium))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Capsule().fill(Color.black.opacity(0.62)))
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                        .help(isOpen ? "Volver a apilar las \(versions) versiones" : "\(versions) versiones de lo mismo: pulsa para verlas todas")
                    }
                }
                .onDrag { fileDragProvider(item.fileURL) }

            Text(item.record.prompt)
                .font(.ui(size: 12))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
            // El día ya está en el encabezado: aquí basta la hora.
            Text("\(ToolNames.display(item.record.model)) · \(item.record.createdAt.formatted(date: .omitted, time: .shortened))"
                 + (versions.map { isOpen ? "" : " · \($0) versiones" } ?? ""))
                .font(.ui(size: 10))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { ResultActions(fileURL: item.fileURL, record: item.record) }
        .task(id: item.fileURL) {
            thumbnail = await ThumbnailLoader.load(item.fileURL, maxPixelSize: 560)
        }
    }
}

/// Vista ampliada de un resultado, con su información y acciones.
private struct HistoryDetailView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var history: HistoryStore
    let item: StoredResult
    let close: () -> Void
    @State private var image: NSImage?

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Theme.background
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerResult, style: .continuous))
                        .padding(24)
                        .onDrag { fileDragProvider(item.fileURL) }
                } else {
                    ProgressView()
                }
            }
            .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(Theme.border).frame(width: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel("Prompt")
                    Text(item.record.prompt)
                        .font(.ui(size: 13))
                        .textSelection(.enabled)
                    if let expanded = item.record.expandedPrompt, !expanded.isEmpty, expanded != item.record.prompt {
                        DisclosureGroup {
                            Text(expanded)
                                .font(.ui(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } label: {
                            SectionLabel("Prompt expandido por el modelo")
                        }
                    }

                    SectionLabel("Detalles").padding(.top, 6)
                    VStack(alignment: .leading, spacing: 5) {
                        info("Herramienta", ToolNames.display(item.record.model))
                        info("Fecha", item.record.createdAt.formatted(date: .long, time: .shortened))
                        if let cost = item.record.cost { info("Coste", formatCost(cost, endpoint: item.record.endpoint)) }
                        if let ar = item.record.parameters["aspect_ratio"]?.stringValue { info("Proporción", ar) }
                        if let res = item.record.parameters["resolution"]?.stringValue { info("Resolución", res) }
                        if let st = item.record.parameters["safety_tolerance"]?.numberValue { info("Tolerancia", String(Int(st))) }
                        if let refs = item.record.referenceCount, refs > 0 { info("Referencias", String(refs)) }
                        info("Región", item.record.region.uppercased())
                        info("ID", item.record.taskID)
                        info("Archivo", item.fileURL.lastPathComponent)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Button("Abrir en el Estudio") { close(); state.focus(item.fileURL) }
                            .keyboardShortcut(.defaultAction)
                        if !VideoModel.isVideo(item.fileURL) {
                            Button("Reutilizar prompt y parámetros") { close(); state.reuse(item.record) }
                            Button("Usar como referencia") { close(); state.useAsReference(item.fileURL) }
                        }
                        Menu("Enviar a…") {
                            SendToButtons(fileURL: item.fileURL) { close() }
                        }
                        .fixedSize()
                        HStack {
                            Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.fileURL]) }
                            Button("Copiar") { copyImage(item.fileURL) }
                        }
                        Button("Mover a la Papelera", role: .destructive) {
                            close()
                            state.moveToTrash(item.fileURL)
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 320)
            .background(Theme.surface)
        }
        .frame(minWidth: 900, minHeight: 600)
        .overlay(alignment: .topTrailing) {
            Button { close() } label: {
                Icon("xmark", size: 11, weight: .bold)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Theme.surface))
                    .overlay(Circle().strokeBorder(Theme.border))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .padding(12)
        }
        // Se decodifica en segundo plano (y de un vídeo se muestra un fotograma).
        .task { image = await ThumbnailLoader.load(item.fileURL, maxPixelSize: 3000) }
    }

    private func info(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 80, alignment: .leading)
            Text(value)
                .font(.ui(size: 12))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }
}

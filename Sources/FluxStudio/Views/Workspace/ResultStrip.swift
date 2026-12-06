import AppKit
import FluxCore
import SwiftUI

/// Tira vertical con todo lo generado (también en sesiones anteriores), lo más reciente arriba
/// y separado por días. Siempre visible, aunque se empiece de cero con «Nuevo».
struct ResultStrip: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var history: HistoryStore
    /// Miniatura que se acaba de pulsar (para no recolocar la tira bajo el cursor).
    @State private var clickedURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            Button {
                if let url = chooseImages(allowsMultiple: false).first { state.focus(url) }
            } label: {
                Label("Abrir", systemImage: "folder.badge.plus")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.control))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textPrimary)
            .help("Abrir una imagen del Mac para trabajar con ella")
            .padding(.horizontal, 10)
            .padding(.top, 34)
            .padding(.bottom, 6)

            // Qué se ve en la tira: todo, solo favoritas o solo esta sesión.
            HStack(spacing: 2) {
                ForEach(StripFilter.allCases) { filter in
                    let selected = state.stripFilter == filter
                    Button { state.stripFilter = filter } label: {
                        Image(systemName: selected && filter == .favorites ? "star.fill" : filter.icon)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(selected ? Theme.onAction : Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Theme.action : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(filter.help)
                    .accessibilityLabel(filter.help)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.control))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(state.activeJobs) { job in
                            JobTile(job: job)
                        }
                        if state.isGenerating && state.activeJobs.isEmpty {
                            ShimmerView(cornerRadius: 8).frame(height: 96)
                        }
                        ForEach(dayGroups) { group in
                            DayHeader(day: group.day)
                            ForEach(group.items) { item in
                                StripThumb(item: item, selected: item.fileURL == state.focusedURL,
                                           isNew: state.isUnseen(item.fileURL))
                                    .id(item.id)
                                    .onTapGesture {
                                        // ⌘-clic: comparar con la imagen en grande.
                                        if NSEvent.modifierFlags.contains(.command) {
                                            state.compare(with: item.fileURL)
                                        } else {
                                            // Ya está a la vista (se acaba de pulsar): la tira no se mueve.
                                            clickedURL = item.fileURL
                                            state.focusedURL = item.fileURL
                                        }
                                    }
                                    // VoiceOver, Control por Voz y Acceso Total por Teclado: abrir la imagen.
                                    .accessibilityAction { state.focusedURL = item.fileURL }
                                    .accessibilityAction(named: "Comparar con la imagen en grande") {
                                        state.compare(with: item.fileURL)
                                    }
                            }
                        }
                        if dayGroups.isEmpty && state.activeJobs.isEmpty && !state.isGenerating {
                            VStack(spacing: 6) {
                                Image(systemName: state.stripFilter.icon)
                                    .font(.system(size: 18, weight: .light))
                                Text(history.isLoading ? "Cargando…" : state.stripFilter.emptyText)
                            }
                            .font(.system(size: 11))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.top, 24)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 16)
                }
                .onChange(of: state.focusedURL) {
                    // Si la selección viene de un clic en la propia tira, no se recoloca (el siguiente
                    // clic caería en otra miniatura). Sí cuando cambia por otro lado: ↑ ↓, un resultado
                    // nuevo, «Original»…
                    if state.focusedURL == clickedURL {
                        clickedURL = nil
                        return
                    }
                    clickedURL = nil
                    if let id = history.item(for: state.focusedURL)?.id {
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
        }
        .background(Theme.surface)
    }
}

extension ResultStrip {
    /// Lo que se ve según el filtro, por días («Todo» usa la agrupación ya calculada).
    fileprivate var dayGroups: [HistoryStore.DayGroup] {
        state.stripFilter == .all ? history.itemsByDay : HistoryStore.groupByDay(state.stripItems)
    }
}

/// Separador de día en la tira: «Hoy», «Ayer» o la fecha.
private struct DayHeader: View {
    let day: Date

    private var title: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Hoy" }
        if calendar.isDateInYesterday(day) { return "Ayer" }
        let sameYear = calendar.isDate(day, equalTo: Date(), toGranularity: .year)
        return day.formatted(sameYear ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year())
    }

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
    }
}

private struct StripThumb: View {
    let item: StoredResult
    let selected: Bool
    var isNew = false
    @State private var thumbnail: NSImage?
    @State private var hovering = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Theme.placeholder)
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().scaledToFit()
            } else if item.isVideo {
                Image(systemName: "film").foregroundStyle(Theme.textSecondary)
            }
            if item.isVideo {
                Image(systemName: item.record.draftCaches?.isEmpty == false ? "hare.fill" : "play.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(4)
            }
            if isNew {
                Text("Nuevo")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.onAction)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.action))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(4)
                    .help("Resultado nuevo que aún no has abierto")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            FavoriteButton(fileURL: item.fileURL, visibleWhenOff: hovering)
                .padding(4)
        }
        .overlay {
            if item.record.isFavorite {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.favorite, lineWidth: 2)
                    .padding(selected ? 2.5 : 0)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovering = $0 }
        .frame(maxWidth: .infinity)
        .aspectRatio(thumbnail.map { $0.size.width / max($0.size.height, 1) } ?? 1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? Theme.textPrimary : Theme.border, lineWidth: selected ? 2.5 : 1)
        )
        .contentShape(Rectangle())
        .help("\(ToolNames.display(item.record.model)): \(item.record.prompt)\n⌘-clic: comparar con la imagen en grande · ↑ ↓: anterior y siguiente · ⌘⌫: a la Papelera")
        .accessibilityLabel("\(ToolNames.display(item.record.model)): \(item.record.prompt)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .contextMenu { ResultActions(fileURL: item.fileURL, record: item.record) }
        .onDrag { fileDragProvider(item.fileURL) }
        .task(id: item.fileURL) {
            thumbnail = await ThumbnailLoader.load(item.fileURL, maxPixelSize: 240)
        }
    }
}

/// Hueco de un trabajo en la tira: en marcha (con ✕ para cancelarlo) o fallido
/// (con el motivo, «Reintentar» y ✕ para descartarlo).
private struct JobTile: View {
    @EnvironmentObject private var state: AppState
    let job: ActiveJob
    @State private var showError = false

    var body: some View {
        Group {
            if job.isFailed { failed } else { running }
        }
        .frame(height: 96)
        .overlay(alignment: .topTrailing) {
            Button { state.cancelJob(job.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.black.opacity(0.6)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(4)
            .help(job.isFailed ? "Descartar" : "Cancelar este trabajo. BFL puede cobrarlo igualmente si ya había empezado.")
            .accessibilityLabel(job.isFailed ? "Descartar" : "Cancelar este trabajo")
        }
    }

    private var running: some View {
        ShimmerView(cornerRadius: 8)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(ToolNames.display(job.label)).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                    Text(job.status).font(.system(size: 10)).lineLimit(1)
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(5)
            }
    }

    private var failed: some View {
        Button { showError = true } label: {
            VStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.danger)
                Text(ToolNames.display(job.label))
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                Text("Ha fallado · ver")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.danger.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.danger.opacity(0.6)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(job.error ?? "")
        .popover(isPresented: $showError, arrowEdge: .leading) {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("No se ha podido completar")
                Text(job.error ?? "")
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack {
                    if state.canRetryJob(job.id) {
                        Button("Reintentar") {
                            showError = false
                            state.retryJob(job.id)
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                    Button("Descartar") {
                        showError = false
                        state.dismissJob(job.id)
                    }
                }
            }
            .padding(16)
            .frame(width: 320)
        }
    }
}

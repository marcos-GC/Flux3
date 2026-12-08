import AppKit
import FluxCore
import SwiftUI

/// Tarjeta "REGIÓN N" junto a la región seleccionada.
struct RegionInspector: View {
    @EnvironmentObject private var model: PreciseEditModel
    let region: RegionDraft
    @FocusState private var focused: Bool
    /// Hay una imagen arrastrada encima de la tarjeta.
    @State private var isDropTarget = false

    private var number: Int { model.number(of: region.id) }

    private var instruction: Binding<String> {
        let id = region.id
        return Binding(
            get: { model.regions.first { $0.id == id }?.instruction ?? "" },
            set: { text in model.update(id) { $0.instruction = text } }
        )
    }

    private var editField: PromptEnhancer.EditField {
        switch region.kind {
        case .new: return .regionNew
        case .move: return .regionMove
        case .remove: return .regionRemove
        default: return .regionEdit
        }
    }

    private var placeholder: String {
        switch region.kind {
        case .edit: return "¿Qué debe cambiar aquí?"
        case .new: return "¿Qué debe aparecer aquí?"
        case .move: return "Detalle opcional (p. ej. «gírala hacia la ventana»)"
        case .remove: return "Qué hay que quitar (p. ej. «la lámpara de pie y su sombra»)"
        case .anchor: return "Nota opcional"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Theme.regionColor(number - 1, kind: region.kind))
                    .frame(width: 10, height: 10)
                SectionLabel("Región \(number)")
                Spacer()
                Button { model.selectedRegionID = nil } label: {
                    Icon("checkmark", size: 12, weight: .bold)
                }
                .buttonStyle(.plain)
                .help("Hecho")
                .accessibilityLabel("Hecho")
                Button { model.removeRegion(region.id) } label: {
                    Icon("trash", size: 12)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.danger)
                .help("Borrar región (⌫)")
                .accessibilityLabel("Borrar región")
            }

            Picker("Tipo", selection: Binding(
                get: { region.kind },
                set: { model.setKind($0, for: region.id) }
            )) {
                ForEach(RegionKind.allCases, id: \.self) { Text($0.spanishName).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("Editar: cambia lo de dentro · Nuevo: crea algo · Mover: lleva un elemento a otra caja · Quitar: lo elimina y rellena con lo que hay detrás · Proteger: que no cambie")

            if region.kind == .anchor {
                Text("Esta zona se mantendrá exactamente igual.")
                    .font(.ui(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                HStack(alignment: .top, spacing: 6) {
                    TextField(placeholder, text: instruction, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.ui(size: 13))
                        .lineLimit(1...6)
                        .focused($focused)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.field))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
                        .onSubmit { model.selectedRegionID = nil }

                    PromptEnhanceButton(text: instruction, compact: true) {
                        PromptEnhancer.Context(
                            kind: .edit,
                            editField: editField,
                            regionHasReference: region.reference != nil
                        )
                    }
                    .padding(.top, 3)
                }
            }

            if region.kind == .move {
                Text("Arrastra la caja de puntos finos («\(number)→») hasta donde debe ir el elemento.")
                    .font(.ui(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if region.kind != .anchor && region.kind != .remove {
                referenceRow
            }

            if region.kind != .move {
                duplicateRow
            }

            if model.isTooSmall(region) {
                Label { Text("Caja muy pequeña: los elementos de unos 40×25 px suelen fallar.") } icon: { Icon.image("exclamationmark.triangle", size: 11) }
                    .font(.ui(size: 11))
                    .foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .surfaceStyle(cornerRadius: 14)
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Theme.region, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .allowsHitTesting(false)
            }
        }
        // Arrastrar una imagen (de la tira, del Historial o del Finder) a la tarjeta la pone
        // como referencia de esta región, igual que el botón.
        .dropDestination(for: URL.self) { urls, _ in
            guard region.kind != .anchor, region.kind != .remove,
                  let url = urls.first(where: ReferenceImage.isSupported) else { return false }
            model.setRegionReference(url, for: region.id)
            return true
        } isTargeted: { isDropTarget = $0 && region.kind != .anchor && region.kind != .remove }
        .onAppear { if region.instruction.isEmpty && region.kind != .anchor { focused = true } }
    }

    /// Duplicar la caja: la misma instrucción y la misma referencia en varios sitios.
    private var duplicateRow: some View {
        HStack(spacing: 8) {
            Button { model.duplicateBox(of: region.id) } label: {
                Label { Text("Duplicar caja") } icon: { Icon.image("plus.square.on.square", size: 12, weight: .medium) }
                    .font(.ui(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textPrimary)
            .help("Añade otra caja con la misma instrucción y la misma referencia; arrástrala a su sitio (⌘D)")
            Spacer()
            if !region.copies.isEmpty {
                Text("\(region.copies.count + 1) cajas")
                    .font(.ui(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Button("Quitar copias") {
                    model.registerUndo()
                    model.update(region.id) { $0.copies = [] }
                }
                    .buttonStyle(.plain)
                    .font(.ui(size: 11, weight: .medium))
            }
        }
    }

    @ViewBuilder
    private var referenceRow: some View {
        if let reference = region.reference {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.placeholder)
                    if let thumb = reference.thumbnail {
                        Image(nsImage: thumb).resizable().scaledToFill()
                    }
                    if reference.isProcessing { ProgressView().controlSize(.mini) }
                }
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Referencia de esta región").font(.ui(size: 11, weight: .medium))
                    Text(reference.error ?? reference.url.lastPathComponent)
                        .font(.ui(size: 10))
                        .foregroundStyle(reference.error == nil ? Theme.textSecondary : Theme.danger)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button("Quitar") {
                    model.registerUndo()
                    model.update(region.id) { $0.reference = nil }
                }
                    .buttonStyle(.plain)
                    .font(.ui(size: 11, weight: .medium))
            }
        } else {
            Button {
                if let url = chooseImages(allowsMultiple: false).first {
                    model.setRegionReference(url, for: region.id)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Label { Text("Añadir imagen de referencia") } icon: { Icon.image("photo.badge.plus", size: 12, weight: .medium) }
                        .font(.ui(size: 12, weight: .medium))
                    Text("o arrástrala aquí desde la tira, o pégala con ⌘V")
                        .font(.ui(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.leading, 20)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textPrimary)
        }
    }
}

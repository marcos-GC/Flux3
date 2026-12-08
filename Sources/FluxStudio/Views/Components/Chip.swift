import SwiftUI

/// Con poco ancho (ventana estrecha o Asistente abierto), los chips y las barras se compactan.
private struct CompactBarsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var compactBars: Bool {
        get { self[CompactBarsKey.self] }
        set { self[CompactBarsKey.self] = newValue }
    }
}

/// Chip de la barra de prompt (icono + texto), en píldora fina como en FLUX Studio de BFL.
struct Chip: View {
    enum Compact { case iconOnly, textOnly }

    let icon: String?
    let text: String
    var isActive = false
    /// Qué se conserva cuando falta sitio: el icono (acciones) o el texto (valores elegidos).
    var compact: Compact = .iconOnly
    /// Dibujo propio en vez del icono (rejilla de cantidad, forma de la proporción…).
    var glyph: MenuGlyph?
    /// Solo el icono (el texto queda para la accesibilidad y la ayuda).
    var iconOnly = false
    /// Flecha hacia abajo tras el texto (el selector de modelo).
    var showsChevron = false
    @Environment(\.compactBars) private var compactBars

    var body: some View {
        let hasIcon = icon != nil || glyph != nil
        let showIcon = hasIcon && !(compactBars && compact == .textOnly && !iconOnly)
        let showText = !iconOnly && !(compactBars && compact == .iconOnly && hasIcon)
        HStack(spacing: 5) {
            if showIcon {
                if let glyph {
                    GlyphView(glyph: glyph, size: 12)
                } else if let icon {
                    Icon(icon, size: 12)
                }
            }
            if showText {
                Text(text).font(.ui(size: 12)).lineLimit(1)
                if showsChevron {
                    Icon("chevron.down", size: 9)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .frame(minWidth: showText ? nil : 14, minHeight: 16)
        .padding(.horizontal, showText ? 9 : 6)
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .background(Capsule().fill(isActive ? Theme.selection : Theme.control))
        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
        .foregroundStyle(Theme.textPrimary)
        .contentShape(Capsule())
    }
}

/// Selector de una opción entre pocas, en una fila de píldoras (la elegida, en negro).
struct SegmentedPills<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    var icon: (Value) -> String? = { _ in nil }
    var help: (Value) -> String = { _ in "" }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button { selection = option } label: {
                    HStack(spacing: 4) {
                        if let icon = icon(option) {
                            Icon(icon, size: 11)
                        }
                        Text(label(option)).font(.ui(size: 12, weight: .medium)).lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(selected ? Theme.onAction : Theme.textPrimary)
                    .background(Capsule().fill(selected ? Theme.action : .clear))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(help(option))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Theme.control))
        .overlay(Capsule().strokeBorder(Theme.border))
    }
}

/// Chip que abre, encima, una lista de opciones en un menú flotante (estilo FLUX Studio):
/// la elegida resaltada y, al pasar el ratón, una nube negra con la explicación (`detail`).
struct ChipPicker<Value: Hashable>: View {
    let icon: String?
    let title: String
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    var chipLabel: ((Value) -> String)?
    var glyph: ((Value) -> MenuGlyph?)?
    var subtitle: ((Value) -> String?)?
    var detail: ((Value) -> String?)?
    var note: String?
    var columns: Int
    var iconOnly: Bool
    var showsChevron: Bool
    var menuEdge: VerticalEdge
    @State private var isOpen = false

    init(
        icon: String?,
        title: String,
        options: [Value],
        selection: Binding<Value>,
        label: @escaping (Value) -> String,
        chipLabel: ((Value) -> String)? = nil,
        glyph: ((Value) -> MenuGlyph?)? = nil,
        subtitle: ((Value) -> String?)? = nil,
        detail: ((Value) -> String?)? = nil,
        note: String? = nil,
        columns: Int = 1,
        iconOnly: Bool = false,
        showsChevron: Bool = false,
        menuEdge: VerticalEdge = .top
    ) {
        self.icon = icon
        self.title = title
        self.options = options
        _selection = selection
        self.label = label
        self.chipLabel = chipLabel
        self.glyph = glyph
        self.subtitle = subtitle
        self.detail = detail
        self.note = note
        self.columns = columns
        self.iconOnly = iconOnly
        self.showsChevron = showsChevron
        self.menuEdge = menuEdge
    }

    var body: some View {
        Button { isOpen.toggle() } label: {
            Chip(icon: icon, text: (chipLabel ?? label)(selection), isActive: isOpen, compact: .textOnly,
                 glyph: glyph?(selection), iconOnly: iconOnly, showsChevron: showsChevron)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel("\(title): \(label(selection))")
        .floatingMenu(isPresented: $isOpen, edge: menuEdge) {
            MenuOptionList(
                title: note == nil ? nil : title,
                note: note,
                options: options,
                columns: columns,
                selection: selection,
                label: label,
                glyph: glyph,
                subtitle: subtitle,
                detail: detail
            ) { option in
                selection = option
                isOpen = false
            }
        }
    }
}

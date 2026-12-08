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

/// Chip de la barra de prompt, como en FLUX Studio de BFL: un botón redondo con solo el icono.
/// Su nombre sale en una nube oscura al pasar el ratón. Con `value`, el chip enseña además el
/// valor elegido («2K», «16:9»…) mientras haya sitio, para no tener que abrirlo para saberlo.
/// Sin icono ni dibujo propio, queda como píldora con el texto; con `labeled`, icono y texto.
struct Chip: View {
    enum Compact { case iconOnly, textOnly }

    let icon: String?
    let text: String
    var isActive = false
    /// Se conserva para el código que lo indica; todos los chips con icono van ya sin texto.
    var compact: Compact = .iconOnly
    /// Dibujo propio en vez del icono (rejilla de cantidad, forma de la proporción…).
    var glyph: MenuGlyph?
    /// Se conserva para el código que lo indica (ver `compact`).
    var iconOnly = false
    /// Flecha hacia abajo tras el texto (solo en chips sin icono).
    var showsChevron = false
    /// Texto de la nube; por defecto, `text`.
    var tip: String?
    /// Sin nube (p. ej. mientras su menú está abierto, que lo taparía).
    var hidesTip = false
    /// Icono y texto juntos: para botones fuera de las barras (Historial, Prompts, pantallas vacías),
    /// donde no hay que ahorrar sitio.
    var labeled = false
    /// Valor elegido, que se enseña junto al icono (salvo con poco ancho: `compactBars`).
    var value: String?
    @Environment(\.compactBars) private var compactBars

    var body: some View {
        let hasIcon = (icon != nil || glyph != nil) && !labeled
        let shownValue = hasIcon && !compactBars ? value : nil
        Group {
            if labeled, let icon {
                HStack(spacing: 6) {
                    Icon(icon, size: 12)
                    Text(text).font(.ui(size: 12)).lineLimit(1)
                }
                .padding(.horizontal, 11)
                .frame(height: 30)
            } else if hasIcon, let shownValue {
                // Si no cabe el valor entero, el chip vuelve a ser solo el icono (nunca texto cortado).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        mark
                        Text(shownValue).font(.ui(size: 12)).lineLimit(1).fixedSize()
                    }
                    .padding(.leading, 9)
                    .padding(.trailing, 11)
                    .frame(height: 30)
                    mark.frame(width: 30, height: 30)
                }
            } else if hasIcon {
                mark.frame(width: 30, height: 30)
            } else {
                HStack(spacing: 5) {
                    Text(text).font(.ui(size: 12)).lineLimit(1)
                    if showsChevron {
                        Icon("chevron.down", size: 9)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tip ?? text)
        // Activo en oscuro: sin texto, el estado (sí/no) tiene que verse de un vistazo, también en modo oscuro.
        .background(Capsule().fill(isActive ? Theme.action : Theme.control))
        .overlay(Capsule().strokeBorder(isActive ? Color.clear : Theme.border, lineWidth: 1))
        .foregroundStyle(isActive ? Theme.onAction : Theme.textPrimary)
        .contentShape(Capsule())
        .hoverTip(hasIcon && !hidesTip ? (tip ?? text) : "")
    }

    /// El icono o el dibujo propio del chip.
    @ViewBuilder
    private var mark: some View {
        if let glyph {
            GlyphView(glyph: glyph, size: 13)
        } else if let icon {
            Icon(icon, size: 13)
        }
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
    /// Sin el valor junto al icono (cuando el propio dibujo ya lo dice o el texto sería largo).
    var iconOnly: Bool
    var showsChevron: Bool
    var menuEdge: VerticalEdge
    /// El chip se marca (oscuro) cuando el valor elegido «está encendido» (p. ej. internet activado).
    var isOn: ((Value) -> Bool)?
    /// Icono y valor elegido a la vista (fuera de las barras).
    var labeled: Bool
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
        menuEdge: VerticalEdge = .top,
        isOn: ((Value) -> Bool)? = nil,
        labeled: Bool = false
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
        self.isOn = isOn
        self.labeled = labeled
    }

    var body: some View {
        Button { isOpen.toggle() } label: {
            Chip(icon: icon, text: (chipLabel ?? label)(selection), isActive: isOpen || (isOn?(selection) ?? false),
                 compact: .textOnly, glyph: glyph?(selection), iconOnly: iconOnly, showsChevron: showsChevron,
                 tip: "\(title): \(label(selection))", hidesTip: isOpen, labeled: labeled,
                 value: iconOnly ? nil : (chipLabel ?? label)(selection))
        }
        .buttonStyle(.plain)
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

import SwiftUI

// Menús flotantes de las barras, al estilo de FLUX Studio de BFL: una tarjeta crema que se abre
// encima del chip (sin flecha), con la opción elegida sobre un crema más oscuro y, al pasar el
// ratón por una opción, una nube negra al lado que explica qué es.

extension View {
    /// Muestra `content` en una tarjeta flotante encima de esta vista. Se cierra al hacer clic
    /// fuera, con Esc o al elegir una opción (lo hace quien la muestra).
    /// `edge`: `.top` (encima, lo normal en las barras de abajo) o `.bottom` (debajo).
    func floatingMenu<Menu: View>(isPresented: Binding<Bool>, edge: VerticalEdge = .top,
                                  @ViewBuilder content: @escaping () -> Menu) -> some View {
        modifier(FloatingMenuModifier(isPresented: isPresented, edge: edge, menu: content))
    }
}

/// Cuál es el menú flotante abierto: al abrir uno se cierran los demás (nunca dos a la vez).
final class FloatingMenuCoordinator: ObservableObject {
    static let shared = FloatingMenuCoordinator()
    @Published var openID: UUID?
}

private struct FloatingMenuModifier<Menu: View>: ViewModifier {
    @Binding var isPresented: Bool
    let edge: VerticalEdge
    let menu: () -> Menu
    @State private var id = UUID()
    @ObservedObject private var coordinator = FloatingMenuCoordinator.shared

    func body(content: Content) -> some View {
        content
            // Capa invisible que recoge el clic fuera del menú para cerrarlo.
            .background {
                if isPresented {
                    Color.white.opacity(0.001)
                        .frame(width: 6000, height: 6000)
                        .contentShape(Rectangle())
                        .onTapGesture { isPresented = false }
                }
            }
            .overlay(alignment: edge == .top ? .topLeading : .bottomLeading) {
                if isPresented {
                    // Punto de anclaje sin tamaño en la esquina del chip: la tarjeta cuelga de él
                    // hacia arriba (o hacia abajo), a 6 pt. Así no depende de guías de alineación,
                    // que se perdían y dejaban el menú encima del chip, cortado por la ventana.
                    Color.clear
                        .frame(width: 0, height: 0)
                        .overlay(alignment: edge == .top ? .bottomLeading : .topLeading) {
                            menu()
                                .fixedSize()
                                .padding(4)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Theme.surface)
                                        .shadow(color: Color(hex: 0x07130E).opacity(0.08), radius: 14, x: 0, y: 6)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Theme.border, lineWidth: 1)
                                )
                                .offset(y: edge == .top ? -6 : 6)
                                .onExitCommand { isPresented = false }
                        }
                        // Esc cierra el menú aunque el foco siga en la caja del prompt.
                        .background {
                            Button("Cerrar el menú") { isPresented = false }
                                .keyboardShortcut(.cancelAction)
                                .opacity(0)
                                .frame(width: 0, height: 0)
                                .accessibilityHidden(true)
                        }
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.12), value: isPresented)
            .zIndex(isPresented ? 100 : 0)
            .onChange(of: isPresented) { _, open in
                if open {
                    coordinator.openID = id
                } else if coordinator.openID == id {
                    coordinator.openID = nil
                }
            }
            .onChange(of: coordinator.openID) { _, openID in
                if isPresented && openID != id { isPresented = false }
            }
    }
}

/// Nube negra con la explicación de una opción (aparece al pasar el ratón).
struct DetailCloud: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.ui(size: 12, weight: .medium))
                .foregroundStyle(Color.white)
            Text(text)
                .font(.ui(size: 11))
                .foregroundStyle(Color.white.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 220, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(light: 0x07130E, dark: 0x2B2B2B)))
        .allowsHitTesting(false)
    }
}

/// Lo que se dibuja a la izquierda de una opción o de un chip.
enum MenuGlyph: Hashable {
    /// Un icono (nombre de SF Symbol; se dibuja con Lucide).
    case symbol(String)
    /// Rejilla 2 × 2 con tantas casillas llenas como imágenes (1…4).
    case count(Int)
    /// Rectángulo con la forma de una proporción («16:9»); «Auto» y similares, icono genérico.
    case aspect(String)
}

struct GlyphView: View {
    let glyph: MenuGlyph
    var size: CGFloat = 12

    var body: some View {
        let side = (size * 1.2).rounded()
        switch glyph {
        case .symbol(let name):
            Icon(name, size: size)
        case .count(let count):
            let cell = (side - 2) / 2
            VStack(spacing: 2) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<2, id: \.self) { column in
                            RoundedRectangle(cornerRadius: 1.2)
                                .fill(row * 2 + column < count ? AnyShapeStyle(HierarchicalShapeStyle.primary) : AnyShapeStyle(HierarchicalShapeStyle.tertiary))
                                .frame(width: cell, height: cell)
                        }
                    }
                }
            }
            .frame(width: side, height: side)
        case .aspect(let ratio):
            if let size = Self.aspectSize(ratio, side: side - 3) {
                RoundedRectangle(cornerRadius: 1.5)
                    .strokeBorder(lineWidth: 1.1)
                    .frame(width: size.width, height: size.height)
                    .frame(width: side, height: side)
            } else {
                Icon("aspectratio", size: size)
            }
        }
    }

    /// Tamaño de un rectángulo con la proporción «ancho:alto» que cabe en un cuadrado de `side`.
    static func aspectSize(_ ratio: String, side: CGFloat) -> CGSize? {
        let parts = ratio.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return nil }
        let r = parts[0] / parts[1]
        return r >= 1
            ? CGSize(width: side, height: max(4, side / r))
            : CGSize(width: max(4, side * r), height: side)
    }
}

/// Lista de opciones de un menú flotante (una o varias columnas).
struct MenuOptionList<Value: Hashable>: View {
    var title: String?
    var note: String?
    let options: [Value]
    var columns = 1
    let selection: Value
    let label: (Value) -> String
    var glyph: ((Value) -> MenuGlyph?)?
    var subtitle: ((Value) -> String?)?
    var detail: ((Value) -> String?)?
    let choose: (Value) -> Void

    @State private var hovered: Value?

    private static var rowHeight: CGFloat { 28 }
    private var hasSubtitles: Bool { subtitle != nil }
    private var rowCount: Int { (options.count + columns - 1) / max(1, columns) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if title != nil || note != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if let title {
                        Text(title).font(.ui(size: 12, weight: .medium)).foregroundStyle(Theme.textPrimary)
                    }
                    if let note {
                        Text(note)
                            .font(.ui(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .padding(.bottom, 4)
                .frame(width: 230, alignment: .leading)
            }
            if columns > 1 {
                Grid(horizontalSpacing: 2, verticalSpacing: 0) {
                    ForEach(0..<rowCount, id: \.self) { row in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { column in
                                let index = row * columns + column
                                if index < options.count {
                                    optionRow(options[index], cloudOnLeading: column == 0)
                                        .frame(width: 120)
                                } else {
                                    Color.clear.frame(width: 120, height: 1)
                                }
                            }
                        }
                    }
                }
            } else if !hasSubtitles && options.count > 12 {
                // Listas largas (resoluciones): con desplazamiento.
                ScrollView {
                    list
                }
                .frame(height: 12 * Self.rowHeight)
            } else {
                list
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: hasSubtitles ? 2 : 0) {
            ForEach(options, id: \.self) { option in
                optionRow(option, cloudOnLeading: false)
            }
        }
        .frame(width: hasSubtitles ? 250 : nil)
        .frame(minWidth: 150)
    }

    private func optionRow(_ option: Value, cloudOnLeading: Bool) -> some View {
        let isSelected = option == selection
        let text = subtitle?(option)
        return Button { choose(option) } label: {
            HStack(alignment: text == nil ? .center : .top, spacing: 8) {
                if let glyph = glyph?(option) {
                    GlyphView(glyph: glyph, size: 12)
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 16, height: text == nil ? nil : 16)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(label(option))
                        .font(.ui(size: 13, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let text {
                        Text(text)
                            .font(.ui(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 10)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, text == nil ? 0 : 7)
            .frame(minHeight: Self.rowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Theme.selection : (hovered == option ? Theme.hover : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = option } else if hovered == option { hovered = nil }
        }
        .overlay(alignment: cloudOnLeading ? .leading : .trailing) {
            if hovered == option, let explanation = detail?(option) {
                // Anclada al borde de la opción, hacia fuera (ver `floatingMenu`).
                Color.clear
                    .frame(width: 0, height: 0)
                    .overlay(alignment: cloudOnLeading ? .trailing : .leading) {
                        DetailCloud(title: label(option), text: explanation)
                            .offset(x: cloudOnLeading ? -12 : 12)
                    }
                    .transition(.opacity)
            }
        }
        .zIndex(hovered == option ? 1 : 0)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(detail?(option) ?? "")
    }
}

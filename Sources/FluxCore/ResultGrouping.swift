import Foundation

/// Varias versiones de lo mismo, apiladas en el Historial: las ediciones de una misma imagen de
/// origen, o lo generado con el mismo prompt y la misma herramienta.
public struct ResultStack: Identifiable, Equatable, Sendable {
    /// De la más reciente a la más antigua; nunca vacía.
    public var items: [StoredResult]
    public var id: String { items[0].id }
    public var top: StoredResult { items[0] }

    public init(items: [StoredResult]) {
        precondition(!items.isEmpty)
        self.items = items
    }
}

public enum ResultGrouping {
    /// Agrupa una lista (ya ordenada de más reciente a más antigua) en pilas. Cada pila queda en
    /// el sitio de su elemento más reciente.
    public static func stacks(_ items: [StoredResult]) -> [ResultStack] {
        var stacks: [ResultStack] = []
        var index: [String: Int] = [:]
        for item in items {
            let key = key(item.record)
            if let position = index[key] {
                stacks[position].items.append(item)
            } else {
                index[key] = stacks.count
                stacks.append(ResultStack(items: [item]))
            }
        }
        return stacks
    }

    /// Lo que comparten las variantes: la imagen de origen si la hay; si no, herramienta y prompt.
    static func key(_ record: GenerationRecord) -> String {
        if let source = record.sourceFile, !source.isEmpty { return "origen\u{1F}" + source }
        return "prompt\u{1F}" + record.model + "\u{1F}" + record.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

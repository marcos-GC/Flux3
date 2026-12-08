import CoreGraphics
import Foundation

/// Convierte los trazados de `LucideData` (rejilla de 24 × 24) en un `CGPath`.
/// Solo entiende lo que emite el generador: M, L, C, Q y Z con coordenadas absolutas.
public enum LucidePath {
    /// Lado de la rejilla de los iconos de Lucide.
    public static let gridSize: CGFloat = 24

    /// Trazado del icono de Lucide equivalente a un SF Symbol, o `nil` si no hay equivalente.
    public static func path(forSymbol symbol: String) -> CGPath? {
        guard let lucide = LucideData.symbols[symbol] else { return nil }
        return path(named: lucide.name)
    }

    /// Trazado de un icono de Lucide por su nombre («image-plus», «sparkles»…).
    public static func path(named name: String) -> CGPath? {
        guard let parts = LucideData.paths[name] else { return nil }
        let path = CGMutablePath()
        for d in parts { add(d, to: path) }
        return path.isEmpty ? nil : path
    }

    static func add(_ d: String, to path: CGMutablePath) {
        var command: Character = "M"
        var numbers: [CGFloat] = []
        var current = ""

        func flushNumber() {
            if let value = Double(current) { numbers.append(CGFloat(value)) }
            current = ""
        }
        func emit() {
            switch command {
            case "M" where numbers.count >= 2:
                path.move(to: CGPoint(x: numbers[0], y: numbers[1]))
            case "L" where numbers.count >= 2:
                if path.isEmpty { path.move(to: CGPoint(x: numbers[0], y: numbers[1])) }
                else { path.addLine(to: CGPoint(x: numbers[0], y: numbers[1])) }
            case "C" where numbers.count >= 6:
                path.addCurve(to: CGPoint(x: numbers[4], y: numbers[5]),
                              control1: CGPoint(x: numbers[0], y: numbers[1]),
                              control2: CGPoint(x: numbers[2], y: numbers[3]))
            case "Q" where numbers.count >= 4:
                path.addQuadCurve(to: CGPoint(x: numbers[2], y: numbers[3]),
                                  control: CGPoint(x: numbers[0], y: numbers[1]))
            case "Z":
                if !path.isEmpty { path.closeSubpath() }
            default:
                break
            }
            numbers = []
        }

        for char in d {
            if "MLCQZ".contains(char) {
                flushNumber()
                emit()
                command = char
            } else if char == " " || char == "," {
                flushNumber()
            } else if char == "-", !current.isEmpty, current.last != "e" {
                flushNumber()
                current.append(char)
            } else {
                current.append(char)
            }
        }
        flushNumber()
        emit()
    }
}

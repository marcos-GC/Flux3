import Foundation

/// Cómo se junta lo dictado con lo que ya había escrito en el campo.
public enum DictationText {
    /// `base` es lo que había al empezar a dictar; `spoken`, la transcripción hasta ahora (crece y
    /// se corrige mientras se habla, por eso se recompone entera cada vez en vez de ir añadiendo).
    public static func merge(base: String, spoken: String) -> String {
        let said = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return base }
        guard let last = base.last else { return said }
        return last.isWhitespace ? base + said : base + " " + said
    }
}

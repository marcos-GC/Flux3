import FluxCore
import SwiftUI

/// Botón «Mejorar»: reescribe el prompt con Claude Haiku según las guías del modelo elegido
/// (FLUX 3 o FLUX 3.1; los vídeos, según las de FLUX 3 Video).
/// Muestra qué ha cambiado y permite deshacer.
struct PromptEnhanceButton: View {
    @EnvironmentObject private var state: AppState
    @Binding var text: String
    /// Versión pequeña (solo icono) para tarjetas estrechas como la de una región.
    var compact = false
    /// Si responde a ⌘E. Solo debe tenerlo un botón visible a la vez.
    var usesShortcut = true
    let context: () -> PromptEnhancer.Context

    @State private var isWorking = false
    @State private var previous: String?
    @State private var notes: String?
    @State private var showNotes = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 6) {
            Button(action: enhance) {
                HStack(spacing: 5) {
                    if isWorking {
                        ProgressView().controlSize(.mini)
                    } else {
                        Icon("wand.and.stars", size: 11, weight: .medium)
                    }
                    if !compact {
                        Text(isWorking ? "Mejorando…" : "Mejorar").font(.ui(size: 12, weight: .medium))
                    }
                }
                .frame(minWidth: compact ? 14 : nil, minHeight: 16)
                .padding(.horizontal, compact ? 6 : 10)
                .padding(.vertical, 5)
                // Compacto (caja del prompt): un chip más, con la varita en el violeta de la marca.
                .background(Capsule().fill(compact ? Theme.control : Theme.region.opacity(0.12)))
                .overlay(Capsule().strokeBorder(compact ? Theme.border : Theme.region.opacity(0.5)))
                .foregroundStyle(compact ? Theme.brand : Theme.textPrimary)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isWorking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .keyboardShortcut(usesShortcut ? KeyboardShortcut("e", modifiers: .command) : nil)
            .help("Mejorar el texto con Claude Haiku siguiendo las guías de \(state.imageModel.shortName)" + (usesShortcut ? " (⌘E)" : ""))
            .accessibilityLabel(isWorking ? "Mejorando el prompt" : "Mejorar el prompt")
            .popover(isPresented: $showNotes, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Qué ha cambiado Claude")
                    Text(notes ?? "")
                        .font(.ui(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                    if previous != nil {
                        Button("Deshacer y volver a mi texto") { undo() }
                            .font(.ui(size: 12, weight: .medium))
                    }
                }
                .padding(14)
                .frame(width: 300)
            }

            if previous != nil && !isWorking {
                Button { undo() } label: {
                    Icon("arrow.uturn.backward", size: 11, weight: .medium)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Theme.control))
                        .overlay(Circle().strokeBorder(Theme.border))
                }
                .buttonStyle(.plain)
                .help("Deshacer la mejora y volver a tu texto")
                .accessibilityLabel("Deshacer la mejora y volver a tu texto")
                if notes != nil {
                    Button { showNotes.toggle() } label: {
                        Icon("info.circle", size: 12)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Ver qué ha cambiado")
                    .accessibilityLabel("Ver qué ha cambiado")
                }
            }
        }
        .onChange(of: text) {
            // Si el usuario escribe otra cosa, ya no tiene sentido deshacer la mejora.
            if !isWorking, let previous, text.isEmpty || text == previous {
                self.previous = nil
                notes = nil
            }
        }
        .onDisappear { task?.cancel() }
    }

    private func enhance() {
        // La clave se lee del Llavero fuera del hilo principal (la primera vez macOS pregunta).
        guard state.settings.keyLoaded(.anthropic) else {
            state.settings.loadKey(.anthropic) { enhance() }
            return
        }
        let original = text
        var ctx = context()
        // Imagen y edición siguen siempre al modelo elegido en ese momento.
        if ctx.kind != .video { ctx.model = state.imageModel }
        let key: String
        do {
            key = try state.settings.anthropicKey()
        } catch {
            state.alert = AppAlert(title: "Falta la API key de Anthropic", message: error.localizedDescription, opensSettings: true)
            return
        }
        isWorking = true
        task = Task {
            do {
                let result = try await PromptEnhancer.enhance(userPrompt: original, context: ctx, apiKey: key)
                // Si el usuario ha cambiado el texto mientras tanto, no lo pisamos.
                if text == original {
                    previous = original
                    notes = result.notes
                    text = result.prompt
                    showNotes = result.notes != nil
                }
            } catch is CancellationError {
            } catch {
                state.alert = AppAlert(title: "No se ha podido mejorar el prompt", message: error.localizedDescription)
            }
            isWorking = false
        }
    }

    private func undo() {
        guard let previous else { return }
        text = previous
        self.previous = nil
        notes = nil
        showNotes = false
    }
}

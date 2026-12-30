import AppKit
import FluxCore
import SwiftUI

@main
struct FluxStudioApp: App {
    @StateObject private var settings: SettingsStore
    @StateObject private var state: AppState

    init() {
        // Antes de dibujar nada: la tipografía Geist de la interfaz.
        AppFonts.register()
        let settings = SettingsStore()
        _settings = StateObject(wrappedValue: settings)
        _state = StateObject(wrappedValue: AppState(settings: settings))
        // Necesario si se lanza con `swift run` (fuera de un .app).
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("FLUX Studio") {
            ContentView()
                .environmentObject(settings)
                .environmentObject(state)
                .environmentObject(state.history)
                .environmentObject(state.preciseEdit)
                .onAppear {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    state.updates.checkAtLaunchIfNeeded()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nuevo") { state.requestNew() }
                    .keyboardShortcut("n", modifiers: .command)
            }
            // ⌘, abre Ajustes, como en cualquier app de Mac.
            CommandGroup(replacing: .appSettings) {
                Button("Ajustes…") { state.mode = .settings }
                    .keyboardShortcut(",", modifiers: .command)
            }
            // Herramientas con ⌘1…⌘9, en el mismo orden que la barra lateral.
            CommandMenu("Herramientas") {
                ForEach(WorkspaceTool.groups) { group in
                    Section(group.title) {
                        ForEach(group.tools) { tool in
                            Button(tool.title) { state.selectTool(tool) }
                                .keyboardShortcut(KeyEquivalent(Character(String(tool.shortcutNumber))), modifiers: .command)
                                .disabled(state.imageModel.isGoogle && !tool.worksWithNanoBanana)
                        }
                    }
                }
                Divider()
                Button("Historial") { state.mode = .history }
                    .keyboardShortcut("y", modifiers: .command)
                Button("Prompts guardados") { state.mode = .library }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
            }
            CommandMenu("Imagen") {
                Button("Abrir imagen…") {
                    if let url = chooseImages(allowsMultiple: false).first { state.focus(url) }
                }
                .keyboardShortcut("o", modifiers: .command)
                Divider()
                Button("Imagen anterior de la tira (↑)") { state.mode = .generate; state.selectAdjacent(-1) }
                Button("Imagen siguiente de la tira (↓)") { state.mode = .generate; state.selectAdjacent(1) }
                Button("Volver al original (⌘↑)") { state.goToOriginal() }
                Divider()
                Button("Usar como referencia") {
                    if let url = state.focusedURL, !VideoModel.isVideo(url) { state.useAsReference(url) }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Marcar o quitar favorita") {
                    if let url = state.focusedURL { state.history.toggleFavorite(url) }
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Mostrar en el Finder") {
                    if let url = state.focusedURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                Divider()
                Button("Mover a la Papelera (⌘⌫)") {
                    if let url = state.focusedURL { state.moveToTrash(url) }
                }
            }
            CommandGroup(after: .toolbar) {
                Button("Asistente de prompts") {
                    state.assistant.isOpen.toggle()
                    if state.assistant.isOpen { state.mode = .generate }
                }
                .keyboardShortcut("l", modifiers: .command)
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Copiar prompt y parámetros") {
                    if let url = state.focusedURL { state.copyRecipe(from: url) }
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                Button("Pegar prompt y parámetros") { state.pasteRecipe() }
                    .keyboardShortcut("v", modifiers: [.command, .option])
                Button("Guardar prompt en Prompts guardados…") { state.saveCurrentRecipe() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
            }
        }
    }
}

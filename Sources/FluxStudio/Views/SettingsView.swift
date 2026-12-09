import AppKit
import FluxCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var state: AppState

    @State private var keyInput = ""
    @State private var keyMessage: String?
    @State private var keyMessageIsError = false
    @State private var testing = false
    @State private var claudeKeyInput = ""
    @State private var claudeMessage: String?
    @State private var claudeMessageIsError = false
    @State private var claudeTesting = false
    @State private var falKeyInput = ""
    @State private var falMessage: String?
    @State private var falMessageIsError = false
    @State private var falTesting = false
    @State private var tab = SettingsTab.keys

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Ajustes")
                    .font(.ui(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.top, 40)

                Picker("Sección de Ajustes", selection: $tab) {
                    ForEach(SettingsTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch tab {
                case .keys: keysTab
                case .generation: generationTab
                case .appearance: appearanceTab
                case .files: filesTab
                case .about: aboutTab
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            // Si hay una versión nueva esperando, Ajustes se abre por donde se instala.
            if state.updates.isAvailable { tab = .about }
        }
    }

    // MARK: Claves

    @ViewBuilder private var keysTab: some View {
        Text("Las claves se guardan en el Llavero de macOS, no en los ajustes de la app. Solo la de Black Forest Labs es imprescindible.")
            .font(.ui(size: 12))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

        card {
            SectionLabel("API key de Black Forest Labs")
            HStack(spacing: 6) {
                Icon(settings.hasAPIKey ? "checkmark.seal.fill" : "exclamationmark.circle")
                    .foregroundStyle(settings.hasAPIKey ? Theme.success : Theme.danger)
                Text(settings.hasAPIKey ? "Hay una clave guardada en el Llavero." : "Todavía no hay ninguna clave guardada.")
                    .font(.ui(size: 13))
            }
            SecureField("Pega aquí tu API key (dashboard.bfl.ai → API Keys)", text: $keyInput)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Guardar en el Llavero", action: saveKey)
                    .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                Button(action: testConnection) {
                    if testing {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Probar conexión")
                    }
                }
                .disabled((!settings.hasAPIKey && keyInput.trimmingCharacters(in: .whitespaces).isEmpty) || testing)
                Spacer()
                if settings.hasAPIKey {
                    DeleteKeyButton(service: "Black Forest Labs") {
                        settings.deleteAPIKey()
                        show("Clave borrada del Llavero.", error: false)
                    }
                }
            }
            if let keyMessage {
                Text(keyMessage)
                    .font(.ui(size: 12))
                    .foregroundStyle(keyMessageIsError ? Theme.danger : Theme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        GoogleKeyCard()

        card {
            SectionLabel("Mejorar prompts con Claude (opcional)")
            Text("El botón «Mejorar» de la caja del prompt usa Claude Haiku para reescribir tu idea siguiendo las guías del modelo elegido (FLUX 3 o FLUX 3.1), y el «Asistente» (⌘L) usa Claude Sonnet u Opus para analizar imágenes y escribir prompts contigo. Necesita una API key de Anthropic (console.anthropic.com → API Keys). Cada mejora cuesta décimas de céntimo.")
                .font(.ui(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Icon(settings.hasAnthropicKey ? "checkmark.seal.fill" : "circle.dashed")
                    .foregroundStyle(settings.hasAnthropicKey ? Theme.success : Theme.textSecondary)
                Text(settings.hasAnthropicKey ? "Hay una clave de Anthropic guardada en el Llavero." : "Sin clave de Anthropic.")
                    .font(.ui(size: 13))
            }
            SecureField("Pega aquí tu API key de Anthropic (sk-ant-…)", text: $claudeKeyInput)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Guardar en el Llavero") {
                    do {
                        try settings.saveAnthropicKey(claudeKeyInput)
                        claudeKeyInput = ""
                        showClaude("Clave guardada. Pulsa «Probar» para comprobarla.", error: false)
                    } catch {
                        showClaude(error.localizedDescription, error: true)
                    }
                }
                .disabled(claudeKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                Button(action: testClaude) {
                    if claudeTesting { ProgressView().controlSize(.small) } else { Text("Probar conexión") }
                }
                .disabled((!settings.hasAnthropicKey && claudeKeyInput.trimmingCharacters(in: .whitespaces).isEmpty) || claudeTesting)
                Spacer()
                if settings.hasAnthropicKey {
                    DeleteKeyButton(service: "Anthropic") {
                        settings.deleteAnthropicKey()
                        showClaude("Clave de Anthropic borrada.", error: false)
                    }
                }
            }
            if let claudeMessage {
                Text(claudeMessage)
                    .font(.ui(size: 12))
                    .foregroundStyle(claudeMessageIsError ? Theme.danger : Theme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        card {
            SectionLabel("Separar en capas por texto con fal.ai (opcional)")
            Text("En Collage → «Separar en capas» puedes escribir qué separar («la mesa y la lámpara»). Lo hacen modelos de fal.ai: SAM 3 (unos 0,005 $ por objeto; las capas conservan los píxeles de tu foto), Qwen Image Layered (separa él solo los objetos principales, unos 0,05 $ por capa; también conserva tus píxeles) o Seedream Layerize (de 0,03 a 0,07 $ por capa generada; regenera las capas y el fondo). Necesita una API key de fal.ai (fal.ai → Dashboard → Keys). Sin clave, separar marcando los objetos sigue funcionando igual.")
                .font(.ui(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Icon(settings.hasFalKey ? "checkmark.seal.fill" : "circle.dashed")
                    .foregroundStyle(settings.hasFalKey ? Theme.success : Theme.textSecondary)
                Text(settings.hasFalKey ? "Hay una clave de fal.ai guardada en el Llavero." : "Sin clave de fal.ai.")
                    .font(.ui(size: 13))
            }
            SecureField("Pega aquí tu API key de fal.ai", text: $falKeyInput)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Guardar en el Llavero") {
                    do {
                        try settings.saveFalKey(falKeyInput)
                        falKeyInput = ""
                        showFal("Clave guardada. Pulsa «Probar» para comprobarla.", error: false)
                    } catch {
                        showFal(error.localizedDescription, error: true)
                    }
                }
                .disabled(falKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                Button(action: testFal) {
                    if falTesting { ProgressView().controlSize(.small) } else { Text("Probar conexión") }
                }
                .disabled((!settings.hasFalKey && falKeyInput.trimmingCharacters(in: .whitespaces).isEmpty) || falTesting)
                Spacer()
                if settings.hasFalKey {
                    DeleteKeyButton(service: "fal.ai") {
                        settings.deleteFalKey()
                        showFal("Clave de fal.ai borrada.", error: false)
                    }
                }
            }
            if let falMessage {
                Text(falMessage)
                    .font(.ui(size: 12))
                    .foregroundStyle(falMessageIsError ? Theme.danger : Theme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Generación

    @ViewBuilder private var generationTab: some View {
        card {
            SectionLabel("Modelo de imagen")
            // Solo informa: el modelo se elige en un único sitio, junto al prompt.
            Text("Ahora: \(settings.imageModel.displayName)").font(.ui(size: 13))
            Text(settings.imageModel.detail + " Se cambia junto al prompt: el motor (FLUX o Nano Banana), arriba en la barra lateral, y el modelo concreto de FLUX, con el primer chip de la barra de Generar, Editar o Collage. Al cambiarlo se ajustan solas las opciones de cada herramienta, el botón «Mejorar» y el «Asistente».")
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        card {
            SectionLabel("Región de la API")
            Picker("Región", selection: $settings.region) {
                ForEach(APIRegion.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("EU guarda y procesa los datos en Europa. Global reparte la carga automáticamente.")
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
        }

        card {
            SectionLabel("Valores por defecto")
            SafetyToleranceControl(value: $settings.defaultSafety, range: 0...5)
            Text("Si un modo admite menos (FLUX 3 y 3.1 Image y Vídeo: 0–4), se ajusta al máximo permitido.")
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
            Stepper(value: $settings.defaultImageCount, in: 1...4) {
                Text("Número de imágenes por defecto: \(settings.defaultImageCount)")
                    .font(.ui(size: 13))
            }
        }
    }

    // MARK: Apariencia

    @ViewBuilder private var appearanceTab: some View {
        card {
            SectionLabel("Apariencia")
            Picker("Apariencia", selection: $settings.appearance) {
                ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 340)
            Text("«Sistema» sigue el modo claro u oscuro de macOS.")
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    // MARK: Archivos

    @ViewBuilder private var filesTab: some View {
        card {
            SectionLabel("Archivos")
            HStack {
                Text(settings.outputFolder.path)
                    .font(.mono(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer()
                Button("Mostrar") { revealOutputFolder() }
                Button("Cambiar…") { chooseOutputFolder() }
            }
            Text("Cada resultado se guarda en una subcarpeta por día (AAAA-MM-DD) junto con un .json con sus parámetros.")
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
            Picker("Formato de salida por defecto", selection: $settings.defaultFormat) {
                ForEach(OutputFormat.allCases) { Text($0.label).tag($0) }
            }
            .frame(maxWidth: 340)
            Text("Se usa en las herramientas que lo admiten (Ampliar, Borrar, Enfocar, Probador). FLUX 3.1 Image lo usa si es JPEG o PNG (con WebP, JPEG); FLUX 3 Image elige el formato él solo.")
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    // MARK: Acerca de

    @ViewBuilder private var aboutTab: some View {
        UpdateCard(updates: state.updates)

        card {
            SectionLabel("Gastado en esta sesión")
            Text(state.sessionSpentText)
                .font(.ui(size: 20, weight: .semibold))
                .monospacedDigit()
            Text(state.sessionSpentBreakdown)
                .font(.ui(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Todo en dólares: 1 crédito de BFL = 0,01 $. Lo de Google se calcula con el consumo que devuelve cada petición. fal.ai no devuelve el importe: se suma el precio publicado.")
                .font(.ui(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        card {
            SectionLabel("Acerca de")
            Text("FLUX Studio \(appVersion) · com.grupocosmic.fluxstudio")
                .font(.ui(size: 13))
                .textSelection(.enabled)
            Button("Abrir el README en GitHub") {
                if let url = URL(string: "https://github.com/marcos-GC/Flux3/blob/claude/flux-studio-macos-app-afvdnk/README.md") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceStyle(cornerRadius: 14)
    }

    private func show(_ text: String, error: Bool) {
        keyMessage = text
        keyMessageIsError = error
    }

    private func saveKey() {
        do {
            try settings.saveAPIKey(keyInput)
            keyInput = ""
            show("Clave guardada en el Llavero. Pulsa «Probar conexión» para comprobarla.", error: false)
        } catch {
            show(error.localizedDescription, error: true)
        }
    }

    private func testConnection() {
        // Si hay una clave recién pegada, se guarda antes: si no, se probaría la anterior.
        if !keyInput.trimmingCharacters(in: .whitespaces).isEmpty {
            do {
                try settings.saveAPIKey(keyInput)
                keyInput = ""
            } catch {
                show(error.localizedDescription, error: true)
                return
            }
        }
        testing = true
        Task {
            defer { testing = false }
            do {
                await settings.ensureKey(.bfl)
                let client = try settings.makeClient()
                if let credits = try await client.credits() {
                    show("Conexión correcta con \(settings.region.displayName). Saldo: \(formatDollars(credits / 100)) (\(formatCredits(credits)) créditos de BFL).", error: false)
                } else {
                    show("Conexión correcta con \(settings.region.displayName).", error: false)
                }
            } catch {
                show(error.localizedDescription, error: true)
            }
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "(desarrollo)"
    }

    private func showClaude(_ text: String, error: Bool) {
        claudeMessage = text
        claudeMessageIsError = error
    }

    private func testClaude() {
        // Si hay una clave recién pegada, se guarda antes: si no, se probaría la anterior.
        if !claudeKeyInput.trimmingCharacters(in: .whitespaces).isEmpty {
            do {
                try settings.saveAnthropicKey(claudeKeyInput)
                claudeKeyInput = ""
            } catch {
                showClaude(error.localizedDescription, error: true)
                return
            }
        }
        claudeTesting = true
        Task {
            defer { claudeTesting = false }
            do {
                await settings.ensureKey(.anthropic)
                try await PromptEnhancer.testKey(try settings.anthropicKey())
                showClaude("Conexión correcta: Claude Haiku está disponible.", error: false)
            } catch {
                showClaude(error.localizedDescription, error: true)
            }
        }
    }

    private func showFal(_ text: String, error: Bool) {
        falMessage = text
        falMessageIsError = error
    }

    private func testFal() {
        // Si hay una clave recién pegada, se guarda antes: si no, se probaría la anterior.
        if !falKeyInput.trimmingCharacters(in: .whitespaces).isEmpty {
            do {
                try settings.saveFalKey(falKeyInput)
                falKeyInput = ""
            } catch {
                showFal(error.localizedDescription, error: true)
                return
            }
        }
        falTesting = true
        Task {
            defer { falTesting = false }
            do {
                await settings.ensureKey(.fal)
                try await settings.makeFalClient().checkKey()
                showFal("fal.ai acepta la clave. (Esta prueba no gasta nada; no comprueba el saldo de la cuenta.)", error: false)
            } catch {
                showFal(error.localizedDescription, error: true)
            }
        }
    }

    private func revealOutputFolder() {
        try? FileManager.default.createDirectory(at: settings.outputFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([settings.outputFolder])
    }

    private func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Elegir"
        panel.directoryURL = settings.outputFolder
        if panel.runModal() == .OK, let url = panel.url {
            settings.outputFolder = url
        }
    }
}

/// Tarjeta de Ajustes con la API key de Google (Gemini), la que usa Nano Banana 3.
private struct GoogleKeyCard: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var keyInput = ""
    @State private var message: String?
    @State private var messageIsError = false
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                AppIcon(name: AppIcon.nanoBanana, size: 12, weight: .semibold)
                    .foregroundStyle(Theme.textSecondary)
                SectionLabel("Nano Banana 3 de Google (opcional)")
            }
            Text("El motor «Nano Banana» de la barra lateral genera y edita con el modelo de imagen de Google, y en el Collage separa una foto en capas (fondo reconstruido y un objeto por capa). Necesita una API key de Gemini con facturación activada: créala en Google AI Studio (aistudio.google.com/apikey). Se paga a Google: unos 0,03 $ por imagen a 1K, 0,05 $ a 2K y 0,11 $ a 4K.")
                .font(.ui(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Image(systemName: settings.hasGoogleKey ? "checkmark.seal.fill" : "circle.dashed")
                    .foregroundStyle(settings.hasGoogleKey ? Theme.success : Theme.textSecondary)
                Text(settings.hasGoogleKey ? "Hay una clave de Google guardada en el Llavero." : "Sin clave de Google.")
                    .font(.ui(size: 13))
            }
            SecureField("Pega aquí tu API key de Gemini", text: $keyInput)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Guardar en el Llavero") {
                    do {
                        try settings.saveGoogleKey(keyInput)
                        keyInput = ""
                        show("Clave guardada. Pulsa «Probar conexión» para comprobarla.", error: false)
                    } catch {
                        show(error.localizedDescription, error: true)
                    }
                }
                .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                Button(action: test) {
                    if testing { ProgressView().controlSize(.small) } else { Text("Probar conexión") }
                }
                .disabled((!settings.hasGoogleKey && pendingKey.isEmpty) || testing)
                Spacer()
                if settings.hasGoogleKey {
                    DeleteKeyButton(service: "Google") {
                        settings.deleteGoogleKey()
                        show("Clave de Google borrada.", error: false)
                    }
                }
            }
            if let message {
                Text(message)
                    .font(.ui(size: 12))
                    .foregroundStyle(messageIsError ? Theme.danger : Theme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceStyle(cornerRadius: 14)
    }

    private func show(_ text: String, error: Bool) {
        message = text
        messageIsError = error
    }

    /// Clave escrita en el campo y todavía sin guardar.
    private var pendingKey: String { keyInput.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func test() {
        // Si hay una clave recién pegada, se guarda antes: si no, se probaría la anterior.
        if !pendingKey.isEmpty {
            do {
                try settings.saveGoogleKey(keyInput)
                keyInput = ""
            } catch {
                show(error.localizedDescription, error: true)
                return
            }
        }
        testing = true
        Task {
            defer { testing = false }
            do {
                await settings.ensureKey(.google)
                let seesModel = try await settings.makeGoogleClient().checkKey()
                if seesModel {
                    show("Google acepta la clave y tiene acceso a Nano Banana 3. (Esta prueba no gasta nada.)", error: false)
                } else {
                    show("Google acepta la clave, pero no ve el modelo Nano Banana 3: revisa que el proyecto tenga la facturación activada.", error: true)
                }
            } catch {
                show(error.localizedDescription, error: true)
            }
        }
    }
}

/// Pestañas de Ajustes.
private enum SettingsTab: String, CaseIterable, Identifiable {
    case keys, generation, appearance, files, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .keys: return "Claves"
        case .generation: return "Generación"
        case .appearance: return "Apariencia"
        case .files: return "Archivos"
        case .about: return "Acerca de"
        }
    }
}

/// «Borrar clave»: en rojo y con confirmación, porque no se puede deshacer.
private struct DeleteKeyButton: View {
    let service: String
    let action: () -> Void
    @State private var confirming = false

    var body: some View {
        Button("Borrar clave", role: .destructive) { confirming = true }
            .foregroundStyle(Theme.danger)
            .confirmationDialog("¿Borrar la clave de \(service)?", isPresented: $confirming) {
                Button("Borrar clave", role: .destructive, action: action)
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se quita del Llavero de este Mac y no se puede recuperar desde la app: para volver a usar \(service) tendrás que pegarla otra vez.")
            }
    }
}

/// Tarjeta de Ajustes para buscar e instalar versiones nuevas sin pasar por Terminal.
private struct UpdateCard: View {
    @ObservedObject var updates: UpdateModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Actualizaciones")
            HStack(spacing: 6) {
                Icon(icon).foregroundStyle(iconColor)
                Text(title).font(.ui(size: 13))
            }
            if let detail {
                Text(detail)
                    .font(.ui(size: 12))
                    .foregroundStyle(isError ? Theme.danger : Theme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if case .available(let release) = updates.phase {
                    Button("Descargar e instalar la \(release.version)") { updates.downloadAndInstall() }
                        .keyboardShortcut(.defaultAction)
                }
                Button(action: { updates.check() }) {
                    if updates.isBusy { ProgressView().controlSize(.small) } else { Text("Buscar actualizaciones") }
                }
                .disabled(updates.isBusy)
            }
            Toggle("Buscar actualizaciones al abrir la app", isOn: $updates.checksAtLaunch)
                .font(.ui(size: 12))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceStyle(cornerRadius: 14)
    }

    private var installed: String { updates.installedVersion ?? "(desarrollo)" }

    private var isError: Bool {
        if case .failed = updates.phase { return true }
        return false
    }

    private var icon: String {
        switch updates.phase {
        case .available, .downloading: return "arrow.down.circle"
        case .failed: return "exclamationmark.circle"
        case .upToDate: return "checkmark.seal.fill"
        default: return "arrow.clockwise"
        }
    }

    private var iconColor: Color {
        switch updates.phase {
        case .failed: return Theme.danger
        case .upToDate: return Theme.success
        default: return Theme.textSecondary
        }
    }

    private var title: String {
        switch updates.phase {
        case .idle: return "Tienes FLUX Studio \(installed)."
        case .checking: return "Buscando actualizaciones…"
        case .upToDate: return "Tienes la última versión (\(installed))."
        case .available(let release): return "Hay una versión nueva: \(release.version). Tienes la \(installed)."
        case .downloading(let release): return "Descargando FLUX Studio \(release.version)…"
        case .installerOpened(let release): return "Instalador de la \(release.version) abierto."
        case .failed: return "No se ha podido comprobar."
        }
    }

    private var detail: String? {
        switch updates.phase {
        case .available(let release):
            let megabytes = (Double(release.size) / 1_000_000).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "es_ES")))
            return "Se descarga el instalador de GitHub (\(megabytes) MB) y se abre. Pulsa Continuar → Instalar; macOS te pedirá la contraseña del Mac y cerrará FLUX Studio para sustituirla."
        case .installerOpened:
            return "Sigue los pasos del instalador (Continuar → Instalar). Al terminar, vuelve a abrir FLUX Studio."
        case .failed(let message): return message
        default: return nil
        }
    }
}

import AppKit
import FluxCore
import SwiftUI

/// Barra flotante inferior de las herramientas.
struct ToolBarContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(14)
            .frame(maxWidth: Theme.barWidth)
            .surfaceStyle(cornerRadius: Theme.cornerPromptBar)
            .padding(.horizontal, 28)
    }
}

/// Lo que va a costar, a la vista ANTES de enviar. Si el precio se conoce (Klein, Ampliar) se usa;
/// si no, lo que costó la última vez esa misma herramienta según el Historial.
struct CostHint: View {
    @EnvironmentObject private var state: AppState
    /// Nombre con el que la herramienta queda en el Historial («Borrar», «Ampliar»…); nil = el
    /// modelo de imagen elegido (Generar).
    var tool: String?
    var count = 1
    /// Créditos por imagen, si se conocen de antemano.
    var known: Double?
    /// La herramienta usa el modelo de imagen elegido (Editar, Collage, Inpaint): solo vale lo que
    /// costó con ese mismo modelo.
    var usesImageModel = false

    var body: some View {
        let name = tool ?? state.imageModel.displayName
        let last = known == nil
            ? state.history.lastCost(model: name, endpoint: usesImageModel ? state.imageModel.endpoint.path : nil)
            : nil
        if let each = known ?? last, state.imageModel.isGoogle, tool == nil || usesImageModel {
            // Nano Banana 3 se paga a Google en dólares, no con créditos de BFL.
            let dollars = each * Double(max(1, count)) / 100
            Text("≈ \(formatDollars(dollars))")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .help(known != nil
                      ? "Coste aproximado de esta petición en tu cuenta de Google: la imagen de salida. Las imágenes de entrada y el razonamiento añaden unos céntimos; el importe exacto se ve al terminar."
                      : "Lo que costó la última vez con Nano Banana 3, en tu cuenta de Google.")
                .accessibilityLabel("Coste aproximado: \(formatDollars(dollars))")
        } else if let each = known ?? last {
            let total = each * Double(max(1, count))
            Text("≈ \(formatCredits(total)) créditos")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .help(known != nil
                      ? "Coste aproximado de esta petición (1 crédito = 0,01 $). El importe exacto lo fija BFL al enviarla."
                      : "Lo que costó la última vez «\(ToolNames.display(name))» (1 crédito = 0,01 $). Puede variar con el tamaño de la imagen; el importe exacto lo fija BFL al enviarla.")
                .accessibilityLabel("Coste aproximado: \(formatCredits(total)) créditos")
        }
    }
}

/// Botón circular negro de generar, con estado y cancelación.
struct ToolGenerateControls: View {
    @ObservedObject var runner: ToolRunner
    let enabled: Bool
    /// Herramienta (nombre del Historial) para mostrar el coste aproximado; nil = no se muestra.
    var costTool: String?
    var knownCost: Double?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let costTool, !runner.isRunning {
                CostHint(tool: costTool, known: knownCost)
            }
            if runner.isRunning {
                ProgressView().controlSize(.small)
                Text(runner.runningCount > 1 ? "\(runner.runningCount) en marcha" : runner.status)
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                Button("Cancelar") { runner.cancel() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.danger)
                    .help("Deja de esperar el resultado. BFL puede cobrar igualmente si ya había aceptado la petición.")
            }
            Button(action: action) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.onAction)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.action.opacity(enabled ? 1 : 0.3)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!enabled) // se puede lanzar otra aunque haya alguna en marcha
            .help("Generar (⌘↩)")
            .accessibilityLabel("Generar")
        }
    }
}

/// Chip "Ajustes" con tolerancia de seguridad, formato y (opcional) semilla.
struct ToolSettingsChip<Extra: View>: View {
    @ObservedObject var model: BaseToolModel
    var showsSeed = true
    @ViewBuilder var extra: () -> Extra
    @State private var isOpen = false

    var body: some View {
        Button { isOpen.toggle() } label: {
            Chip(icon: "slider.horizontal.3", text: "Ajustes", isActive: isOpen)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 14) {
                SafetyToleranceControl(value: $model.safety, range: SafetyTolerance.range(for: model.endpoint))
                HStack {
                    SectionLabel("Formato de salida")
                    Spacer()
                    Picker("", selection: $model.format) {
                        ForEach(ToolOutputFormat.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                }
                if showsSeed {
                    HStack {
                        SectionLabel("Semilla")
                        Spacer()
                        TextField("Aleatoria", text: $model.seedText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                    }
                    Text("Con la misma semilla y los mismos datos, el resultado se repite.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                extra()
            }
            .padding(16)
            .frame(width: 340)
        }
    }
}

extension ToolSettingsChip where Extra == EmptyView {
    init(model: BaseToolModel, showsSeed: Bool = true) {
        self.init(model: model, showsSeed: showsSeed, extra: { EmptyView() })
    }
}

/// Mientras se prepara la imagen seleccionada para una herramienta.
struct ToolLoadingView: View {
    let isLoading: Bool
    let error: String?

    var body: some View {
        VStack(spacing: 8) {
            if let error {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 22))
                Text(error).font(.system(size: 12)).multilineTextAlignment(.center)
            } else {
                ProgressView()
                Text("Preparando la imagen…").font(.system(size: 12))
            }
        }
        .foregroundStyle(error == nil ? Theme.textSecondary : Theme.danger)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Tamaño de una imagen ajustada (sin recortar) a un espacio.
func fittedSize(_ image: CGSize, in container: CGSize) -> CGSize {
    guard image.width > 0, image.height > 0, container.width > 0, container.height > 0 else { return .zero }
    let scale = min(container.width / image.width, container.height / image.height)
    return CGSize(width: image.width * scale, height: image.height * scale)
}

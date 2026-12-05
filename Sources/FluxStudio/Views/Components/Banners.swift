import SwiftUI

/// Avisos no modales (errores y avisos): no bloquean la ventana, se apilan si hay varios
/// y los de un trabajo fallido permiten reintentarlo.
struct BannerStack: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(state.banners) { banner in
                BannerCard(banner: banner)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 40)
        .padding(.leading, 14)
        .animation(.easeOut(duration: 0.2), value: state.banners)
    }
}

private struct BannerCard: View {
    @EnvironmentObject private var state: AppState
    let banner: AppAlert

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(Theme.danger)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(banner.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(banner.message)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(8)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: 12) {
                    if let job = banner.retryJob, state.canRetryJob(job) {
                        Button("Reintentar") { state.retryJob(job) }
                    }
                    if banner.opensSettings {
                        Button("Abrir Ajustes") {
                            state.dismissBanner(banner.id)
                            state.mode = .settings
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .underline()
            }
            Spacer(minLength: 4)
            Button { state.dismissBanner(banner.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)
            .help("Cerrar aviso")
            .accessibilityLabel("Cerrar aviso")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .frame(width: 360, alignment: .leading)
        .surfaceStyle(cornerRadius: 14)
        .task(id: banner.id) {
            guard banner.transient else { return }
            try? await Task.sleep(for: .seconds(10))
            state.dismissBanner(banner.id)
        }
    }
}

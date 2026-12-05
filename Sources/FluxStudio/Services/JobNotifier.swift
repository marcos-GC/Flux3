import AppKit
import UserNotifications

/// Avisa con una notificación de macOS cuando termina un trabajo y la app no está delante
/// (un vídeo tarda minutos). Si las notificaciones no están permitidas, el icono del Dock salta.
@MainActor
enum JobNotifier {
    private static var asked = false

    /// Fuera de un .app (p. ej. con `swift run`) no hay centro de notificaciones.
    private static var available: Bool { Bundle.main.bundleIdentifier != nil }

    static func finished(label: String, seconds: TimeInterval) {
        guard !NSApp.isActive else { return }
        NSApp.requestUserAttention(.informationalRequest)
        guard available else { return }
        if asked {
            send(label)
        } else {
            asked = true
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                if granted { send(label) }
            }
        }
    }

    nonisolated private static func send(_ label: String) {
        let content = UNMutableNotificationContent()
        content.title = "FLUX Studio"
        content.body = "Listo: \(label)"
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        )
    }
}

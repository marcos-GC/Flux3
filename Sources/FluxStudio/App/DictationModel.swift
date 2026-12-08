import AVFoundation
import FluxCore
import Foundation
import Speech

/// Dictado por voz para escribir sin teclado (asistente de IA). Usa el reconocimiento de voz de
/// macOS: en el propio Mac si el idioma lo admite (gratis, sin enviar el audio); si no, el de Apple.
/// Necesita los permisos de micrófono y de reconocimiento de voz (textos en el Info.plist).
@MainActor
final class DictationModel: ObservableObject {
    @Published private(set) var isListening = false
    /// Pidiendo permisos o arrancando el micrófono.
    @Published private(set) var isStarting = false

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var session = UUID()
    /// Lo que había escrito al empezar y a dónde va el resultado.
    private var base = ""
    private var onText: ((String) -> Void)?

    static let locale = Locale(identifier: "es-ES")

    /// Empieza a dictar. `onText` recibe el texto completo (lo que había más lo dictado) cada vez que
    /// cambia la transcripción. `onError` recibe un mensaje para el usuario.
    func start(base: String, onText: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        guard !isListening, !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            guard await Self.speechAuthorized() else {
                onError("FLUX Studio no tiene permiso para el reconocimiento de voz. Actívalo en Ajustes del Sistema → Privacidad y seguridad → Reconocimiento de voz.")
                return
            }
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                onError("FLUX Studio no tiene permiso para usar el micrófono. Actívalo en Ajustes del Sistema → Privacidad y seguridad → Micrófono.")
                return
            }
            guard let recognizer = SFSpeechRecognizer(locale: Self.locale), recognizer.isAvailable else {
                onError("El reconocimiento de voz en español no está disponible ahora mismo en este Mac. Comprueba la conexión o activa el dictado en Ajustes del Sistema → Teclado.")
                return
            }
            do {
                try begin(recognizer: recognizer, base: base, onText: onText, onError: onError)
            } catch {
                finish()
                onError("No se ha podido empezar a dictar: \(error.localizedDescription)")
            }
        }
    }

    /// Termina de dictar: lo ya transcrito se queda en el campo.
    func stop() {
        guard isListening else { return }
        // Al cerrar el audio, el reconocedor entrega el resultado final y después se limpia.
        request?.endAudio()
        finish()
    }

    private func begin(recognizer: SFSpeechRecognizer, base: String,
                       onText: @escaping (String) -> Void, onError: @escaping (String) -> Void) throws {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        // En el Mac: sin límite de un minuto y sin enviar la voz fuera.
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        request.taskHint = .dictation

        let id = UUID()
        session = id
        self.base = base
        self.onText = onText
        self.request = request

        Self.installTap(on: engine.inputNode, feeding: request)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw error
        }
        isListening = true
        task = Self.recognize(recognizer, request: request) { [weak self] text, isFinal, failure in
            guard let self, self.session == id else { return }
            if let text { self.onText?(DictationText.merge(base: self.base, spoken: text)) }
            if let failure, self.isListening {
                self.finish()
                onError(failure)
            } else if isFinal {
                self.finish()
            }
        }
    }

    /// Para el micrófono y suelta la petición (la transcripción final aún puede llegar).
    private func finish() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request = nil
        isListening = false
    }

    // MARK: - Fuera del hilo principal

    /// El audio llega en un hilo de tiempo real: el bloque no debe pertenecer al MainActor.
    nonisolated private static func installTap(on input: AVAudioInputNode, feeding request: SFSpeechAudioBufferRecognitionRequest) {
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    /// Las respuestas del reconocedor llegan en otra cola: se pasan al hilo principal ya como texto.
    nonisolated private static func recognize(
        _ recognizer: SFSpeechRecognizer, request: SFSpeechAudioBufferRecognitionRequest,
        update: @escaping @MainActor (String?, Bool, String?) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            // «No speech detected» (1110) al parar sin haber dicho nada no es un error para el usuario.
            let nsError = error as NSError?
            let failure: String? = nsError.flatMap { $0.code == 1110 || $0.code == 216 || $0.code == 301 ? nil : "El dictado se ha cortado: \($0.localizedDescription)" }
            let done = isFinal || error != nil
            Task { @MainActor in update(text, done, failure) }
        }
    }

    nonisolated private static func speechAuthorized() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .denied, .restricted: return false
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
        @unknown default: return false
        }
    }
}

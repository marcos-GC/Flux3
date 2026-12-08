import Foundation

/// Endpoints de fal.ai que usa la app (selección por texto en «Separar en capas» del Collage).
public enum FalEndpoint: String, CaseIterable, Codable, Sendable {
    case sam3Image
    case seedreamLayerizePro
    case seedreamLayerize55
    case qwenImageLayered
    case qwenMultipleAngles
    case moge3

    /// Identificador del modelo: `https://queue.fal.run/<path>`.
    public var path: String {
        switch self {
        case .sam3Image: return "fal-ai/sam-3/image"
        case .seedreamLayerizePro: return "bytedance/seedream/v5/pro/layerize"
        case .seedreamLayerize55: return "bytedance/seedream/v5.5/layerize"
        case .qwenImageLayered: return "fal-ai/qwen-image-layered"
        case .qwenMultipleAngles: return "fal-ai/qwen-image-edit-2511-multiple-angles"
        case .moge3: return "microsoft/moge-3"
        }
    }

    public var displayName: String {
        switch self {
        case .sam3Image: return "SAM 3"
        case .seedreamLayerizePro: return "Seedream 5 Pro Layerize"
        case .seedreamLayerize55: return "Seedream 5.5 Layerize"
        case .qwenImageLayered: return "Qwen Image Layered"
        case .qwenMultipleAngles: return "Qwen Multiple Angles"
        case .moge3: return "MoGe-3"
        }
    }

    public var pollInterval: TimeInterval { 1 }
    public var pollTimeout: TimeInterval { 10 * 60 }
}

/// Errores de fal.ai traducidos a mensajes claros en español.
public enum FalError: LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case http(status: Int, detail: String?)
    case requestFailed(detail: String?)
    case timeout(minutes: Int)
    case invalidResponse(String)
    case network(String)
    case noResult

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Falta la API key de fal.ai. Pégala en Ajustes y pulsa «Guardar en el Llavero»."
        case let .http(status, detail):
            let extra = detail.flatMap { $0.isEmpty ? nil : " Detalle: \($0)" } ?? ""
            switch status {
            case 401:
                return "La API key de fal.ai no es válida. Revísala en Ajustes." + extra
            case 403:
                return "fal.ai ha rechazado la petición: la clave no tiene permiso o la cuenta no tiene saldo." + extra
            case 404, 405:
                return "fal.ai no reconoce este modelo o esta petición (\(status))." + extra
            case 413:
                return "La imagen enviada es demasiado grande para fal.ai."
            case 422:
                return "fal.ai ha rechazado la petición (imagen o texto no admitidos)." + extra
            case 429:
                return "fal.ai pide que esperemos (demasiadas peticiones a la vez). Vuelve a intentarlo en un momento."
            case 500...599:
                return "Error temporal en los servidores de fal.ai (\(status)). No se cobra: inténtalo de nuevo en unos minutos." + extra
            default:
                return "Error HTTP \(status) de fal.ai." + extra
            }
        case .requestFailed(let detail):
            let extra = detail.flatMap { $0.isEmpty ? nil : " Detalle: \($0)" } ?? ""
            return "fal.ai no ha podido completar la petición." + extra
        case .timeout(let minutes):
            return "fal.ai ha tardado más de \(minutes) minutos y se ha dejado de esperar."
        case .invalidResponse(let what):
            return "Respuesta inesperada de fal.ai: \(what)"
        case .network(let what):
            return "Problema de conexión con fal.ai: \(what). Comprueba tu Internet."
        case .noResult:
            return "fal.ai ha terminado pero no ha devuelto ninguna imagen."
        }
    }
}

/// Respuesta al enviar a la cola: fal devuelve las URLs con las que seguir la petición.
public struct FalSubmitResponse: Decodable, Equatable, Sendable {
    public let requestID: String
    public let responseURL: String
    public let statusURL: String
    public let cancelURL: String?
    public let queuePosition: Int?

    enum CodingKeys: String, CodingKey {
        case requestID = "request_id"
        case responseURL = "response_url"
        case statusURL = "status_url"
        case cancelURL = "cancel_url"
        case queuePosition = "queue_position"
    }
}

/// Estado de una petición en la cola.
public struct FalStatusResponse: Decodable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case queued, running, completed, unknown }

    public let status: String
    public let queuePosition: Int?
    /// Solo si la petición ha fallado (llega con `COMPLETED`).
    public let error: String?
    public let errorType: String?

    enum CodingKeys: String, CodingKey {
        case status, error
        case queuePosition = "queue_position"
        case errorType = "error_type"
    }

    public var kind: Kind {
        switch status.uppercased() {
        case "IN_QUEUE": return .queued
        case "IN_PROGRESS": return .running
        case "COMPLETED": return .completed
        default: return .unknown
        }
    }

    /// Texto para la interfaz.
    public var label: String {
        switch kind {
        case .queued:
            if let queuePosition, queuePosition > 0 { return "En cola (\(queuePosition) delante)" }
            return "En cola"
        case .running: return "Procesando"
        case .completed: return "Descargando"
        case .unknown: return "Esperando"
        }
    }
}

/// Cliente de la cola de fal.ai (`queue.fal.run`): enviar → sondear el estado → leer el resultado.
/// Mismo estilo que `BFLClient`: se cancela al cancelar la `Task` que lo llama.
public final class FalClient: @unchecked Sendable {
    public static let queueBase = URL(string: "https://queue.fal.run")!

    private let apiKey: String
    private let session: URLSession
    private let baseURL: URL

    public init(apiKey: String, session: URLSession = .shared, baseURL: URL = FalClient.queueBase) {
        self.apiKey = apiKey
        self.session = session
        self.baseURL = baseURL
    }

    private func authorized(_ url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Key \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    // MARK: - Envío

    /// POST `https://queue.fal.run/<modelo>`. Devuelve `request_id` y las URLs de estado y resultado.
    public func submit<Body: Encodable>(_ endpoint: FalEndpoint, body: Body) async throws -> FalSubmitResponse {
        guard !apiKey.isEmpty else { throw FalError.missingAPIKey }
        var request = authorized(baseURL.appendingPathComponent(endpoint.path), method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        request.timeoutInterval = 300 // la imagen va incrustada en base64
        let (data, response) = try await perform(request)
        try Self.validate(response, data: data)
        do {
            return try JSONDecoder().decode(FalSubmitResponse.self, from: data)
        } catch {
            throw FalError.invalidResponse(String(data: data, encoding: .utf8).map { String($0.prefix(300)) } ?? "sin cuerpo")
        }
    }

    // MARK: - Sondeo

    /// Consulta la `status_url` devuelta (sin reconstruirla: fal usa solo «propietario/app» en esas
    /// rutas) hasta que la petición termina. Lanza si terminó con error.
    public func waitUntilCompleted(
        statusURL: URL, interval: TimeInterval, timeout: TimeInterval,
        onUpdate: @escaping @Sendable (FalStatusResponse) async -> Void
    ) async throws {
        let start = Date()
        var failures = 0
        var wait = interval
        while true {
            try Task.checkCancellation()
            if Date().timeIntervalSince(start) > timeout { throw FalError.timeout(minutes: Int(timeout / 60)) }
            var request = authorized(statusURL)
            request.timeoutInterval = 60
            do {
                let (data, response) = try await session.data(for: request)
                failures = 0
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 429 || code == 502 || code == 503 || code == 504 {
                    // La petición sigue viva en la cola: esperar más y volver a consultar. Nunca reenviar.
                    wait = min(wait * 2, 30)
                } else {
                    try Self.validate(response, data: data)
                    guard let status = try? JSONDecoder().decode(FalStatusResponse.self, from: data) else {
                        throw FalError.invalidResponse(String(data: data, encoding: .utf8).map { String($0.prefix(300)) } ?? "sin cuerpo")
                    }
                    await onUpdate(status)
                    if status.kind == .completed {
                        if let error = status.error, !error.isEmpty { throw FalError.requestFailed(detail: error) }
                        return
                    }
                    wait = interval
                }
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch let error as URLError {
                failures += 1
                if failures >= 6 { throw FalError.network(error.localizedDescription) }
                wait = min(wait * 2, 30)
            }
            try await Self.sleep(wait)
        }
    }

    /// Lee el resultado (la salida propia de cada modelo) de la `response_url`.
    public func result<Output: Decodable>(_ type: Output.Type, responseURL: URL) async throws -> Output {
        var request = authorized(responseURL)
        request.timeoutInterval = 120
        let (data, response) = try await perform(request)
        try Self.validate(response, data: data)
        do {
            return try JSONDecoder().decode(Output.self, from: data)
        } catch {
            throw FalError.invalidResponse(String(data: data, encoding: .utf8).map { String($0.prefix(300)) } ?? "sin cuerpo")
        }
    }

    /// Envía, espera y devuelve el resultado. Si se cancela la `Task`, pide a fal que cancele la
    /// petición (si aún estaba en cola, no llega a ejecutarse ni se cobra).
    public func run<Body: Encodable, Output: Decodable>(
        _ endpoint: FalEndpoint, body: Body, as type: Output.Type,
        onUpdate: @escaping @Sendable (FalStatusResponse) async -> Void = { _ in }
    ) async throws -> Output {
        let submitted = try await submit(endpoint, body: body)
        guard let statusURL = URL(string: submitted.statusURL), let responseURL = URL(string: submitted.responseURL) else {
            throw FalError.invalidResponse("status_url o response_url no válidas")
        }
        do {
            try await waitUntilCompleted(statusURL: statusURL, interval: endpoint.pollInterval,
                                         timeout: endpoint.pollTimeout, onUpdate: onUpdate)
            return try await result(type, responseURL: responseURL)
        } catch is CancellationError {
            if let cancel = submitted.cancelURL.flatMap(URL.init(string:)) { await self.cancel(cancel) }
            throw CancellationError()
        }
    }

    /// PUT a la `cancel_url`. Sin errores: es solo un aviso de cortesía.
    public func cancel(_ cancelURL: URL) async {
        var request = authorized(cancelURL, method: "PUT")
        request.timeoutInterval = 20
        // Con la Task ya cancelada, la petición tiene que salir igualmente.
        let session = session
        _ = await Task.detached { try? await session.data(for: request) }.value
    }

    // MARK: - Descarga

    /// Descarga una imagen del resultado (URL pública del CDN de fal: no lleva la API key).
    public func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 300
        let (data, response) = try await perform(request)
        try Self.validate(response, data: data)
        return data
    }

    // MARK: - Probar la clave

    /// Comprueba la clave sin gastar nada: consulta el estado de una petición que no existe.
    /// fal responde 401 si la clave no vale y 404 («NOT_FOUND») si la acepta. fal no documenta un
    /// endpoint para validar claves, así que una clave aceptada aquí puede no tener saldo o permisos.
    public func checkKey() async throws {
        guard !apiKey.isEmpty else { throw FalError.missingAPIKey }
        let url = baseURL.appendingPathComponent("fal-ai/sam-3/requests/00000000-0000-0000-0000-000000000000/status")
        var request = authorized(url)
        request.timeoutInterval = 30
        let (data, response) = try await perform(request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw FalError.http(status: code, detail: Self.errorDetail(from: data)) }
        if code >= 500 { throw FalError.http(status: code, detail: Self.errorDetail(from: data)) }
    }

    // MARK: - Utilidades

    /// Lanza la petición y reintenta los fallos de red pasajeros. Un POST solo se repite si el fallo
    /// ocurrió antes de que la petición saliera, así nunca se crea ni se cobra dos veces.
    private func perform(_ request: URLRequest, maxAttempts: Int = 3) async throws -> (Data, URLResponse) {
        let idempotent = (request.httpMethod ?? "GET").uppercased() == "GET"
        var attempt = 1
        while true {
            do {
                return try await session.data(for: request)
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch let error as URLError {
                let retry = idempotent ? BFLClient.isTransient(error) : BFLClient.failedBeforeSending(error)
                guard retry, attempt < maxAttempts else { throw FalError.network(error.localizedDescription) }
                try await Self.sleep(Double(attempt))
                attempt += 1
            }
        }
    }

    static func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            throw FalError.http(status: http.statusCode, detail: errorDetail(from: data))
        }
    }

    /// Texto útil de un cuerpo de error de fal. Hay dos formas: errores de la petición
    /// (`{"detail": "texto", "error_type": …}`) y errores del modelo
    /// (`{"detail": [{"loc": […], "msg": "texto", "type": …}]}`).
    public static func errorDetail(from data: Data) -> String? {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : String(text.prefix(400))
        }
        if case .array(let items)? = json["detail"] {
            let parts = items.compactMap { item -> String? in
                guard let msg = item["msg"]?.stringValue, !msg.isEmpty else { return nil }
                if let type = item["type"]?.stringValue, type == "content_policy_violation" {
                    return "contenido bloqueado por el filtro de seguridad (\(msg))"
                }
                return msg
            }
            if !parts.isEmpty { return String(parts.joined(separator: "; ").prefix(400)) }
        }
        if let text = json["detail"]?.stringValue, !text.isEmpty { return String(text.prefix(400)) }
        let text = json.readableText
        return text.isEmpty ? nil : String(text.prefix(400))
    }

    private static func sleep(_ seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

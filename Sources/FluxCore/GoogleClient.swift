import Foundation

/// Errores de la API de Gemini (Nano Banana 3) traducidos a mensajes claros en español.
public enum GoogleError: LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case http(status: Int, detail: String?)
    case blocked(detail: String?)
    case invalidResponse(String)
    case network(String)
    case noResult(detail: String?)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Falta la API key de Google (Gemini) para usar Nano Banana 3. Pégala en Ajustes y pulsa «Guardar en el Llavero»."
        case let .http(status, detail):
            let extra = detail.flatMap { $0.isEmpty ? nil : " Detalle: \($0)" } ?? ""
            switch status {
            case 400:
                return "Google ha rechazado la petición (algún parámetro o imagen no es válido)." + extra
            case 401, 403:
                return "La API key de Google no es válida o no tiene permiso para Nano Banana 3 (hace falta una clave de Google AI Studio con facturación activada). Revísala en Ajustes." + extra
            case 404:
                return "Google no reconoce el modelo Nano Banana 3 con esta clave (404)." + extra
            case 413:
                return "Las imágenes enviadas pesan demasiado para Nano Banana 3 (unos 14 MB en total). Usa menos referencias o más pequeñas."
            case 429:
                return "Google pide que esperemos: has llegado al límite de peticiones o de gasto de tu clave. Vuelve a intentarlo en un momento." + extra
            case 500...599:
                return "Error temporal en los servidores de Google (\(status)). Inténtalo de nuevo en unos minutos." + extra
            default:
                return "Error HTTP \(status) de Google." + extra
            }
        case .blocked(let detail):
            let extra = detail.flatMap { $0.isEmpty ? nil : " Detalle: \($0)" } ?? ""
            return "Google ha bloqueado la petición o el resultado por sus normas de contenido. Cambia el prompt o las imágenes." + extra
        case .invalidResponse(let what):
            return "Respuesta inesperada de Google: \(what)"
        case .network(let what):
            return "Problema de conexión con Google: \(what)."
        case .noResult(let detail):
            let extra = detail.flatMap { $0.isEmpty ? nil : " El modelo ha respondido: \($0)" } ?? ""
            return "Nano Banana 3 ha terminado sin devolver ninguna imagen. Prueba a reformular el prompt." + extra
        }
    }
}

/// Cliente de la API de Gemini para Nano Banana 3. Una petición = una llamada síncrona que puede
/// tardar de segundos (1K) a un par de minutos (4K o separar en capas).
public final class GoogleClient: @unchecked Sendable {
    private let apiKey: String
    private let session: URLSession

    /// Espera máxima de una generación. Separar en capas o un 4K con razonamiento alto pasan de 2 minutos.
    public static let requestTimeout: TimeInterval = 420

    public init(apiKey: String, session: URLSession? = nil) {
        self.apiKey = apiKey
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = Self.requestTimeout
            configuration.timeoutIntervalForResource = Self.requestTimeout + 30
            self.session = URLSession(configuration: configuration)
        }
    }

    static let baseURL = URL(string: "https://\(NanoBanana.host)/v1beta")!

    private func makeRequest(_ path: String, method: String) -> URLRequest {
        var request = URLRequest(url: Self.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(NanoBanana.apiRevision, forHTTPHeaderField: "Api-Revision")
        request.timeoutInterval = Self.requestTimeout
        return request
    }

    /// Envía la petición y espera el resultado. Lanza `GoogleError.noResult` si no vuelve ninguna imagen.
    public func generate(_ body: NanoBananaRequest) async throws -> NanoBananaResponse {
        try await generate(encoding: body)
    }

    /// Igual, con cualquier cuerpo ya preparado para `POST /v1beta/interactions`.
    public func generate<Body: Encodable>(encoding body: Body) async throws -> NanoBananaResponse {
        var request = makeRequest("interactions", method: "POST")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await perform(request, retriesAfterSending: false)
        try Self.validate(response, data: data)
        return try Self.decode(data)
    }

    /// Comprueba la clave sin gastar nada: pide la lista de modelos y mira si está Nano Banana 3.
    /// Devuelve `true` si la clave ve el modelo.
    public func checkKey() async throws -> Bool {
        var request = makeRequest("models", method: "GET")
        var components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "pageSize", value: "1000")]
        request.url = components?.url ?? request.url
        request.timeoutInterval = 30
        let (data, response) = try await perform(request, retriesAfterSending: true)
        try Self.validate(response, data: data)
        struct Models: Decodable {
            struct Model: Decodable { let name: String? }
            let models: [Model]?
        }
        let list = try? JSONDecoder().decode(Models.self, from: data)
        return (list?.models ?? []).contains { $0.name == "models/\(NanoBanana.modelID)" }
    }

    // MARK: Respuesta

    static func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) else { return }
        throw GoogleError.http(status: http.statusCode, detail: errorDetail(from: data))
    }

    /// Texto del error de Google: `{"error": {"message": …, "code"/"status": …}}`.
    public static func errorDetail(from data: Data) -> String? {
        struct Envelope: Decodable {
            struct Body: Decodable { let message: String? }
            let error: Body?
        }
        if let message = (try? JSONDecoder().decode(Envelope.self, from: data))?.error?.message, !message.isEmpty {
            return String(message.prefix(500))
        }
        let text = String(data: data.prefix(600), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : String(text.prefix(500))
    }

    /// Decodifica la respuesta y comprueba que trae al menos una imagen.
    public static func decode(_ data: Data) throws -> NanoBananaResponse {
        let response: NanoBananaResponse
        do {
            response = try JSONDecoder().decode(NanoBananaResponse.self, from: data)
        } catch {
            throw GoogleError.invalidResponse("no se ha podido leer el resultado")
        }
        guard !response.images.isEmpty else {
            let text = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = text.isEmpty ? nil : String(text.prefix(300))
            if let status = response.status, status != "completed", status != "succeeded" {
                throw GoogleError.blocked(detail: detail ?? "estado «\(status)»")
            }
            throw GoogleError.noResult(detail: detail)
        }
        return response
    }

    // MARK: Red

    /// Un POST que ya ha salido no se repite (se cobraría dos veces); sí los fallos previos al envío.
    private func perform(_ request: URLRequest, retriesAfterSending: Bool) async throws -> (Data, URLResponse) {
        var attempt = 1
        while true {
            do {
                return try await session.data(for: request)
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                let retry = retriesAfterSending ? BFLClient.isTransient(error) : BFLClient.failedBeforeSending(error)
                guard retry, attempt < 3 else {
                    if error.code == .timedOut {
                        throw GoogleError.network("Google ha tardado demasiado en responder y se ha dejado de esperar")
                    }
                    throw GoogleError.network(error.localizedDescription
                        .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
                        + ". Comprueba tu Internet")
                }
                try await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000)
                attempt += 1
            }
        }
    }
}

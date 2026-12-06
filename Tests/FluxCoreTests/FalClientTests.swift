import XCTest
@testable import FluxCore

/// Cliente de la cola de fal.ai, contra un servidor falso.
final class FalClientTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        session = URLSession(configuration: config)
    }

    override func tearDown() {
        MockURLProtocol.handler = nil
    }

    private let submitJSON = #"""
    {"request_id":"r1","response_url":"https://queue.fal.run/fal-ai/sam-3/requests/r1",
     "status_url":"https://queue.fal.run/fal-ai/sam-3/requests/r1/status",
     "cancel_url":"https://queue.fal.run/fal-ai/sam-3/requests/r1/cancel","queue_position":0}
    """#

    func testEndpointPaths() {
        XCTAssertEqual(FalEndpoint.sam3Image.path, "fal-ai/sam-3/image")
        XCTAssertEqual(FalEndpoint.seedreamLayerizePro.path, "bytedance/seedream/v5/pro/layerize")
        XCTAssertEqual(FalEndpoint.seedreamLayerize55.path, "bytedance/seedream/v5.5/layerize")
    }

    func testSubmitPostsToTheModelWithKeyHeader() async throws {
        let log = RequestLog()
        let body = submitJSON
        MockURLProtocol.handler = { request in
            log.append(request)
            return (200, Data(body.utf8))
        }
        let client = FalClient(apiKey: "KEY", session: session)
        let submitted = try await client.submit(.sam3Image, body: Sam3Request(imageURL: "data:image/jpeg;base64,AAAA", prompt: "lamp"))
        XCTAssertEqual(submitted.requestID, "r1")
        XCTAssertEqual(submitted.statusURL, "https://queue.fal.run/fal-ai/sam-3/requests/r1/status")
        XCTAssertEqual(submitted.cancelURL, "https://queue.fal.run/fal-ai/sam-3/requests/r1/cancel")
        let request = try XCTUnwrap(log.all.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://queue.fal.run/fal-ai/sam-3/image")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Key KEY")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
    }

    func testMissingKeyDoesNotSendAnything() async {
        let log = RequestLog()
        MockURLProtocol.handler = { request in
            log.append(request)
            return (200, Data())
        }
        let client = FalClient(apiKey: "", session: session)
        do {
            _ = try await client.submit(.sam3Image, body: Sam3Request(imageURL: "x", prompt: "lamp"))
            XCTFail("debería fallar")
        } catch {
            XCTAssertEqual(error as? FalError, .missingAPIKey)
        }
        XCTAssertTrue(log.all.isEmpty)
    }

    /// Sondea la `status_url` devuelta (solo «propietario/app», sin la ruta del endpoint) hasta COMPLETED.
    func testWaitsUsingTheReturnedStatusURL() async throws {
        let log = RequestLog()
        let statuses = [
            #"{"status":"IN_QUEUE","request_id":"r1","queue_position":2}"#,
            #"{"status":"IN_PROGRESS","request_id":"r1","logs":[]}"#,
            #"{"status":"COMPLETED","request_id":"r1","logs":[],"metrics":{"inference_time":1.2}}"#,
        ]
        MockURLProtocol.handler = { request in
            log.append(request)
            return (200, Data(statuses[min(log.all.count - 1, statuses.count - 1)].utf8))
        }
        let client = FalClient(apiKey: "KEY", session: session)
        let seen = Labels()
        let url = URL(string: "https://queue.fal.run/fal-ai/sam-3/requests/r1/status")!
        try await client.waitUntilCompleted(statusURL: url, interval: 0.01, timeout: 30) { status in
            seen.append(status.label)
        }
        XCTAssertEqual(log.all.count, 3)
        XCTAssertTrue(log.all.allSatisfy { $0.url == url && $0.value(forHTTPHeaderField: "Authorization") == "Key KEY" })
        XCTAssertEqual(seen.all, ["En cola (2 delante)", "Procesando", "Descargando"])
    }

    func testCompletedWithErrorThrows() async {
        MockURLProtocol.handler = { _ in
            (200, Data(#"{"status":"COMPLETED","request_id":"r1","error":"Request timed out","error_type":"request_timeout"}"#.utf8))
        }
        let client = FalClient(apiKey: "KEY", session: session)
        do {
            try await client.waitUntilCompleted(statusURL: URL(string: "https://queue.fal.run/x/y/requests/r1/status")!,
                                                interval: 0.01, timeout: 30) { _ in }
            XCTFail("debería fallar")
        } catch {
            XCTAssertEqual(error as? FalError, .requestFailed(detail: "Request timed out"))
        }
    }

    func testRunSubmitsWaitsAndDecodesTheResult() async throws {
        let log = RequestLog()
        let body = submitJSON
        MockURLProtocol.handler = { request in
            log.append(request)
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST" { return (200, Data(body.utf8)) }
            if path.hasSuffix("/status") { return (200, Data(#"{"status":"COMPLETED","request_id":"r1"}"#.utf8)) }
            return (200, Data(#"{"masks":[{"url":"https://v3b.fal.media/files/a.png","content_type":"image/png","width":1024,"height":768}],"scores":[0.93]}"#.utf8))
        }
        let client = FalClient(apiKey: "KEY", session: session)
        let result = try await client.run(.sam3Image, body: Sam3Request(imageURL: "x", prompt: "lamp"), as: Sam3Response.self)
        XCTAssertEqual(result.masks.first?.url, "https://v3b.fal.media/files/a.png")
        XCTAssertEqual(result.score(at: 0), 0.93)
        XCTAssertEqual(log.all.map { $0.url?.path ?? "" }, [
            "/fal-ai/sam-3/image", "/fal-ai/sam-3/requests/r1/status", "/fal-ai/sam-3/requests/r1",
        ])
    }

    /// Al cancelar la tarea se avisa a fal con un PUT a la `cancel_url`.
    func testCancellingTheTaskCancelsTheRequest() async throws {
        let log = RequestLog()
        let body = submitJSON
        MockURLProtocol.handler = { request in
            log.append(request)
            if request.httpMethod == "POST" { return (200, Data(body.utf8)) }
            if request.httpMethod == "PUT" { return (200, Data(#"{"status":"OK"}"#.utf8)) }
            return (200, Data(#"{"status":"IN_QUEUE","request_id":"r1","queue_position":5}"#.utf8))
        }
        let client = FalClient(apiKey: "KEY", session: session)
        let task = Task {
            try await client.run(.sam3Image, body: Sam3Request(imageURL: "x", prompt: "lamp"), as: Sam3Response.self)
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("debería cancelarse")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        let cancel = try XCTUnwrap(log.all.first { $0.httpMethod == "PUT" })
        XCTAssertEqual(cancel.url?.absoluteString, "https://queue.fal.run/fal-ai/sam-3/requests/r1/cancel")
        XCTAssertEqual(cancel.value(forHTTPHeaderField: "Authorization"), "Key KEY")
    }

    func testHTTPErrorsAreReadable() async {
        MockURLProtocol.handler = { _ in (401, Data(#"{"detail":"invalid key credentials"}"#.utf8)) }
        let client = FalClient(apiKey: "MAL", session: session)
        do {
            _ = try await client.submit(.sam3Image, body: Sam3Request(imageURL: "x", prompt: "lamp"))
            XCTFail("debería fallar")
        } catch {
            XCTAssertEqual(error as? FalError, .http(status: 401, detail: "invalid key credentials"))
            XCTAssertTrue(error.localizedDescription.contains("no es válida"))
        }
    }

    func testErrorDetailReadsBothShapes() {
        // Error de la petición: `detail` es un texto.
        XCTAssertEqual(FalClient.errorDetail(from: Data(#"{"detail":"Request timed out","error_type":"request_timeout"}"#.utf8)),
                       "Request timed out")
        // Error del modelo: `detail` es una lista de objetos con `msg`.
        let model = #"{"detail":[{"loc":["body","image_url"],"msg":"Image too small","type":"image_too_small","url":"https://docs.fal.ai/errors#image_too_small"}]}"#
        XCTAssertEqual(FalClient.errorDetail(from: Data(model.utf8)), "Image too small")
        let policy = #"{"detail":[{"loc":["body","prompt"],"msg":"flagged","type":"content_policy_violation"}]}"#
        XCTAssertTrue(FalClient.errorDetail(from: Data(policy.utf8))?.contains("filtro de seguridad") == true)
        XCTAssertEqual(FalClient.errorDetail(from: Data("fallo".utf8)), "fallo")
        XCTAssertNil(FalClient.errorDetail(from: Data()))
    }

    /// «Probar»: 404 (la petición no existe) = clave aceptada; 401 = clave no válida.
    func testCheckKey() async throws {
        let log = RequestLog()
        MockURLProtocol.handler = { request in
            log.append(request)
            return (404, Data(#"{"status":"NOT_FOUND"}"#.utf8))
        }
        try await FalClient(apiKey: "KEY", session: session).checkKey()
        XCTAssertEqual(log.all.first?.httpMethod, "GET")
        XCTAssertEqual(log.all.first?.value(forHTTPHeaderField: "Authorization"), "Key KEY")

        MockURLProtocol.handler = { _ in (401, Data(#"{"detail":"invalid key credentials"}"#.utf8)) }
        do {
            try await FalClient(apiKey: "MAL", session: session).checkKey()
            XCTFail("debería fallar")
        } catch {
            XCTAssertEqual(error as? FalError, .http(status: 401, detail: "invalid key credentials"))
        }
    }
}

private final class Labels: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func append(_ s: String) { lock.lock(); items.append(s); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return items }
}

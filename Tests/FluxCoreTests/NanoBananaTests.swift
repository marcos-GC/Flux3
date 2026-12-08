import XCTest
@testable import FluxCore

final class NanoBananaTests: XCTestCase {
    private func json<T: Encodable>(_ value: T) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as! [String: Any]
    }

    func testModelAndCapabilities() {
        let model = ImageModel.nanoBanana3
        XCTAssertEqual(model.endpoint, .nanoBanana3)
        XCTAssertTrue(BFLEndpoint.nanoBanana3.isGoogle)
        XCTAssertFalse(BFLEndpoint.flux31Image.isGoogle)
        XCTAssertEqual(ImageModel(endpointPath: "google/gemini-nano-banana-3"), .nanoBanana3)
        XCTAssertEqual(model.provider, .nanoBanana)
        XCTAssertEqual(ImageModel.flux31.provider, .flux)
        XCTAssertEqual(ImageModel.Provider.nanoBanana.models, [.nanoBanana3])
        XCTAssertEqual(ImageModel.Provider.flux.models, [.flux3, .flux31, .klein])
        XCTAssertTrue(model.supportsMask)
        XCTAssertTrue(model.pastesMaskedResult)
        XCTAssertFalse(ImageModel.flux31.pastesMaskedResult)
        XCTAssertTrue(model.boxesInPrompt)
        XCTAssertTrue(model.supportsQualityMode)
        XCTAssertTrue(model.supportsGrounding)
        XCTAssertFalse(model.supportsGroundingModes)
        XCTAssertFalse(model.supportsSeed)
        XCTAssertFalse(model.supportsSafetyTolerance)
        XCTAssertFalse(model.supportsExactSize)
        XCTAssertTrue(model.supportsTransparentBackground)
        XCTAssertTrue(model.supportsLayerSeparation)
        XCTAssertEqual(model.maxReferences, 14)
        XCTAssertEqual(ImageModel.flux3.maxReferences, 10)
        XCTAssertEqual(model.defaultGrounding, .off)
        XCTAssertEqual(ImageModel.flux31.defaultGrounding, .auto)
        XCTAssertEqual(model.maxMaskedImageDimension, 2048)
        XCTAssertFalse(model.isValidExactSize(width: 1024, height: 1024))
        XCTAssertEqual(model.nanoBananaPrice(resolution: "2k"), 0.05)
        XCTAssertNil(ImageModel.flux3.nanoBananaPrice(resolution: "2k"))
    }

    func testResolutionsAndAspectRatios() {
        let model = ImageModel.nanoBanana3
        XCTAssertEqual(model.resolutions, ["1k", "2k", "4k"])
        XCTAssertEqual(model.convertResolution("1.5k"), "2k")
        XCTAssertEqual(model.convertResolution("768sq"), "1k")
        XCTAssertEqual(model.convertResolution("16MP"), "4k")
        XCTAssertEqual(model.convertResolution("match_first_image", forEdit: true), "1k")
        XCTAssertEqual(model.convertResolution("auto"), "1k")
        XCTAssertEqual(model.convertAspectRatio("2:1"), "auto")
        XCTAssertEqual(model.convertAspectRatio("16:9"), "16:9")
        XCTAssertEqual(model.suggestedEditResolution(width: 1248, height: 832), "1k")
        XCTAssertEqual(model.suggestedEditResolution(width: 2496, height: 1664), "2k")
        XCTAssertEqual(model.suggestedEditResolution(width: 5000, height: 4000), "4k")
        XCTAssertEqual(ImageModel.nearestNanoBananaAspectRatio(width: 1248, height: 832), "3:2")
        XCTAssertEqual(ImageModel.nearestNanoBananaAspectRatio(width: 1080, height: 1920), "9:16")
        XCTAssertEqual(ImageModel.nearestNanoBananaAspectRatio(width: 1000, height: 1000), "1:1")
        XCTAssertEqual(NanoBanana.imageSize("2k"), "2K")
        XCTAssertNil(NanoBanana.imageSize("auto"))
    }

    func testGenerationRequestBody() throws {
        let options = FluxImageOptions(aspectRatio: "3:2", resolution: "2k", grounding: .auto, quality: .fast, outputFormat: .png)
        let request = ImageModel.nanoBanana3.request(prompt: "A room", options: options)
        XCTAssertEqual(request.endpoint, .nanoBanana3)
        XCTAssertEqual(request.model, .nanoBanana3)
        let body = try json(request)
        XCTAssertEqual(body["model"] as? String, "gemini-nano-banana-3")
        let input = try XCTUnwrap(body["input"] as? [[String: Any]])
        XCTAssertEqual(input.count, 1)
        XCTAssertEqual(input[0]["type"] as? String, "text")
        XCTAssertEqual(input[0]["text"] as? String, "A room")
        let format = try XCTUnwrap(body["response_format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "image")
        XCTAssertEqual(format["mime_type"] as? String, "image/png")
        XCTAssertEqual(format["aspect_ratio"] as? String, "3:2")
        XCTAssertEqual(format["image_size"] as? String, "2K")
        XCTAssertNil(format["background"])
        let config = try XCTUnwrap(body["generation_config"] as? [String: Any])
        XCTAssertEqual(config["thinking_level"] as? String, "minimal")
        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual(tools[0]["type"] as? String, "google_search")
        XCTAssertNil(body["safety_tolerance"])
        XCTAssertNil(body["seed"])
    }

    func testAutoAspectAndTransparentBackground() throws {
        var options = FluxImageOptions(aspectRatio: "auto", resolution: "1k", grounding: .off, outputFormat: .jpeg)
        options.transparentBackground = true
        let body = try json(ImageModel.nanoBanana3.request(prompt: "An armchair", options: options))
        let format = try XCTUnwrap(body["response_format"] as? [String: Any])
        XCTAssertNil(format["aspect_ratio"], "«auto» no se envía: decide el modelo")
        XCTAssertEqual(format["background"] as? String, "transparent")
        XCTAssertEqual(format["mime_type"] as? String, "image/png", "la transparencia necesita PNG")
        XCTAssertNil(body["tools"])
        XCTAssertEqual((body["generation_config"] as? [String: Any])?["thinking_level"] as? String, "medium")
    }

    func testMaskRequestAnnotatesBaseAndMask() throws {
        let png = "iVBORw0KGgoAAAA", jpeg = "/9j/4AAQSkZJRg"
        let options = FluxImageOptions(aspectRatio: "16:9", resolution: "2k")
        let body = try json(ImageModel.nanoBanana3.request(prompt: "Fill", images: [jpeg, png], options: options, mask: png))
        let input = try XCTUnwrap(body["input"] as? [[String: Any]])
        XCTAssertEqual(input.map { $0["type"] as? String }, ["image", "image", "image", "text"])
        XCTAssertEqual(input[0]["mime_type"] as? String, "image/jpeg")
        let base = try XCTUnwrap(input[0]["annotations"] as? [[String: Any]])
        XCTAssertEqual(base[0]["reference_type"] as? String, "base_image")
        let mask = try XCTUnwrap(input[1]["annotations"] as? [[String: Any]])
        XCTAssertEqual(mask[0]["reference_type"] as? String, "mask")
        XCTAssertEqual(input[1]["mime_type"] as? String, "image/png")
        XCTAssertNil(input[2]["annotations"])
        let format = try XCTUnwrap(body["response_format"] as? [String: Any])
        XCTAssertNil(format["image_size"], "con máscara la API rechaza pedir tamaño")
        XCTAssertNil(format["aspect_ratio"])
    }

    func testBoxLegendIsAddedOnce() {
        let boxes = "Edit. [{\"id\":\"region_1\",\"from\":null,\"src_bbox\":null,\"tgt_bbox\":[1,2,3,4],\"desc\":\"x\"}]"
        let once = NanoBanana.promptWithBoxLegend(boxes)
        XCTAssertTrue(once.hasSuffix(NanoBanana.boxLegend))
        XCTAssertEqual(NanoBanana.promptWithBoxLegend(once), once)
        XCTAssertEqual(NanoBanana.promptWithBoxLegend("A room"), "A room")
    }

    func testUpscaleRequest() throws {
        let body = try json(NanoBananaRequest.upscale(image: "/9j/AAAA", imageSize: "4K"))
        let input = try XCTUnwrap(body["input"] as? [[String: Any]])
        XCTAssertEqual(input.count, 1, "escalar no lleva prompt")
        let config = try XCTUnwrap(body["generation_config"] as? [String: Any])
        XCTAssertEqual((config["image_config"] as? [String: Any])?["task"] as? String, "upscale")
        XCTAssertNil(config["thinking_level"])
        XCTAssertEqual((body["response_format"] as? [String: Any])?["image_size"] as? String, "4K")
    }

    func testResponseDecodingAndCost() throws {
        let raw = """
        {"id":"v1_abc","status":"completed","object":"interaction",
         "usage":{"total_input_tokens":1285,"total_output_tokens":2500,"total_thought_tokens":1000,
                  "output_tokens_by_modality":[{"modality":"image","tokens":2240}]},
         "steps":[
           {"type":"thought","signature":"AAAA","summary":[{"type":"text","text":"thinking"}]},
           {"type":"model_output","content":[{"type":"image","mime_type":"image/png","data":"iVBORw0KGgo="}]},
           {"type":"processing_call","id":"c1","signature":"BBBB"},
           {"type":"model_output","content":[{"type":"image","mime_type":"image/png","data":"iVBORw0KGgo="},
                                             {"type":"text","text":"[{\\"name\\":\\"Fondo\\"}]"}]}
         ]}
        """
        let response = try GoogleClient.decode(Data(raw.utf8))
        XCTAssertEqual(response.id, "v1_abc")
        XCTAssertEqual(response.images.count, 2)
        XCTAssertEqual(response.images[0].mimeType, "image/png")
        XCTAssertNotNil(response.images[0].data)
        XCTAssertEqual(response.text, "[{\"name\":\"Fondo\"}]", "el resumen del razonamiento no cuenta como texto")
        // 1285 × 1,5 + (260 de texto + 1000 de razonamiento) × 7,5 + 2240 × 30, en millonésimas de dólar.
        let expected: Double = (1285.0 * 1.5 + 1260.0 * 7.5 + 2240.0 * 30.0) / 1_000_000.0
        XCTAssertEqual(response.usage.dollars, expected, accuracy: 1e-9)
    }

    func testResponseWithoutImagesThrows() {
        let empty = Data(#"{"id":"x","status":"completed","steps":[{"type":"model_output","content":[{"type":"text","text":"No puedo"}]}]}"#.utf8)
        XCTAssertThrowsError(try GoogleClient.decode(empty)) { error in
            XCTAssertEqual(error as? GoogleError, .noResult(detail: "No puedo"))
        }
        let blocked = Data(#"{"id":"x","status":"failed","steps":[]}"#.utf8)
        XCTAssertThrowsError(try GoogleClient.decode(blocked)) { error in
            XCTAssertEqual(error as? GoogleError, .blocked(detail: "estado «failed»"))
        }
        XCTAssertEqual(GoogleClient.errorDetail(from: Data(#"{"error":{"message":"Request contains an invalid argument.","code":"invalid_request"}}"#.utf8)),
                       "Request contains an invalid argument.")
    }

    func testLayerPromptAndRequest() throws {
        let request = NanoBananaLayers.request(image: "iVBORw0KGgo", width: 1248, height: 832, objects: "sofá, alfombra")
        XCTAssertEqual(request.aspectRatio, "3:2")
        XCTAssertEqual(request.imageSize, "1K")
        XCTAssertEqual(request.thinkingLevel, "high")
        XCTAssertTrue(request.prompt.contains("Decompose this 3:2 image"))
        XCTAssertTrue(request.prompt.contains("sofá, alfombra"))
        XCTAssertTrue(request.prompt.contains("Do not center, enlarge or re-crop"))
        XCTAssertTrue(request.prompt.contains("box_2d"))
        let body = try json(request)
        let formats = try XCTUnwrap(body["response_format"] as? [[String: Any]])
        XCTAssertEqual(formats.map { $0["type"] as? String }, ["text", "image"])
        XCTAssertEqual(formats[1]["mime_type"] as? String, "image/png")
        XCTAssertEqual(NanoBananaLayers.request(image: "x", width: 4000, height: 3000).imageSize, "2K", "nunca 4K por capa")
        XCTAssertTrue(NanoBananaLayers.prompt(aspectRatio: "1:1").contains("per main movable object"))
    }

    func testManifestParsing() {
        let text = """
        Aquí tienes las capas:
        ```json
        [{"name": "Fondo", "box_2d": [0, 0, 1000, 1000]},
         {"name": "Sofá", "box_2d": [520, 100, 880, 600]},
         {"name": "Mesa de centro", "box_2d": [700, 400, 900, 700]}]
        ```
        """
        let manifest = NanoBananaLayers.parseManifest(text)
        XCTAssertEqual(manifest.map(\.name), ["Fondo", "Sofá", "Mesa de centro"])
        let rect = try? XCTUnwrap(manifest[1].unitRect)
        XCTAssertEqual(rect?.minX ?? 0, 0.1, accuracy: 1e-9)
        XCTAssertEqual(rect?.minY ?? 0, 0.52, accuracy: 1e-9)
        XCTAssertEqual(rect?.width ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(rect?.height ?? 0, 0.36, accuracy: 1e-9)
        XCTAssertEqual(NanoBananaLayers.names(manifest: manifest, imageCount: 3), ["Fondo", "Sofá", "Mesa de centro"])
        // Si la lista no trae el fondo, los nombres se desplazan una posición.
        XCTAssertEqual(NanoBananaLayers.names(manifest: Array(manifest.dropFirst()), imageCount: 3), [nil, "Sofá", "Mesa de centro"])
        XCTAssertEqual(NanoBananaLayers.names(manifest: [], imageCount: 2), [nil, nil])
        XCTAssertTrue(NanoBananaLayers.parseManifest("sin lista").isEmpty)
    }

    func testSavedSettingsRoundTrip() throws {
        var options = FluxImageOptions(aspectRatio: "16:9", resolution: "4k", grounding: .auto, quality: .fast)
        options.transparentBackground = true
        let request = ImageModel.nanoBanana3.request(prompt: "p", options: options)
        let settings = Flux3ImageSettings(parameters: try JSONValue(encoding: request), model: .nanoBanana3)
        XCTAssertEqual(settings.aspectRatio, "16:9")
        XCTAssertEqual(settings.resolution, "4k")
        XCTAssertTrue(settings.grounding)
        XCTAssertEqual(settings.quality, .fast)
        XCTAssertTrue(settings.transparentBackground)
    }

    func testEngineAndGuides() {
        XCTAssertNil(SeparationEngine.nanoBanana.endpoint)
        XCTAssertTrue(SeparationEngine.nanoBanana.isGoogle)
        XCTAssertTrue(SeparationEngine.nanoBanana.regenerates)
        XCTAssertFalse(SeparationEngine.nanoBanana.needsPrompts)
        let cost = LayerSeparation.estimatedCost(engine: .nanoBanana, objectCount: 0, basePixels: 1_000_000)
        XCTAssertLessThan(cost.min, cost.max)
        XCTAssertGreaterThan(cost.min, 0.1)
        XCTAssertLessThan(cost.max, 0.6)
        XCTAssertTrue(FluxGuide.text(for: .nanoBanana3).contains("gemini-nano-banana-3"))
        XCTAssertTrue(PromptEnhancer.systemPrompt(for: .image, model: .nanoBanana3).contains("Nano Banana 3"))
        XCTAssertTrue(PromptEnhancer.systemPrompt(for: .edit, model: .nanoBanana3).contains("Nano Banana 3"))
        XCTAssertEqual(SafetyTolerance.range(for: .nanoBanana3), 0...4)
    }

    func testUpscaleSizesAndCost() {
        XCTAssertTrue(ImageModel.nanoBanana3.supportsUpscale)
        XCTAssertFalse(ImageModel.flux31.supportsUpscale)
        XCTAssertEqual(NanoBananaUpscale.availableSizes(width: 1248, height: 832), ["2K", "4K"], "el 8K pide partir de unos 2K")
        XCTAssertEqual(NanoBananaUpscale.availableSizes(width: 2048, height: 1366), ["4K", "8K"])
        XCTAssertEqual(NanoBananaUpscale.availableSizes(width: 4096, height: 4096), ["8K"])
        XCTAssertEqual(NanoBananaUpscale.availableSizes(width: 8192, height: 4096), [])
        XCTAssertEqual(NanoBananaUpscale.availableSizes(width: 1800, height: 100), [], "más alargada que 8:1")
        XCTAssertNil(NanoBananaUpscale.unavailableReason(width: 1024, height: 1024))
        XCTAssertNotNil(NanoBananaUpscale.unavailableReason(width: 8192, height: 8192))
        XCTAssertNotNil(NanoBananaUpscale.unavailableReason(width: 10, height: 10))
        let cost2K: Double = (1120.0 * 1.5 + 1680.0 * 30.0) / 1_000_000.0
        XCTAssertEqual(NanoBananaUpscale.estimatedCost(size: "2K"), cost2K, accuracy: 1e-9)
        XCTAssertGreaterThan(NanoBananaUpscale.estimatedCost(size: "8K"), NanoBananaUpscale.estimatedCost(size: "4K"))
    }
}

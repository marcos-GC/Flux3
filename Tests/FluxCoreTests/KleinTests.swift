import XCTest
@testable import FluxCore

final class KleinTests: XCTestCase {
    private func json<T: Encodable>(_ value: T) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as! [String: Any]
    }

    func testEndpointAndCapabilities() {
        XCTAssertEqual(ImageModel.klein.endpoint, .flux3ImageKlein)
        XCTAssertEqual(BFLEndpoint.flux3ImageKlein.path, "v1/flux-3-image-klein")
        XCTAssertEqual(ImageModel(endpointPath: "v1/flux-3-image-klein"), .klein)
        XCTAssertEqual(SafetyTolerance.range(for: .flux3ImageKlein), 0...4)
        XCTAssertTrue(ImageModel.klein.boxesInPrompt)
        XCTAssertTrue(ImageModel.klein.supportsSeed)
        XCTAssertTrue(ImageModel.klein.supportsOutputFormat)
        XCTAssertFalse(ImageModel.klein.supportsGrounding)
        XCTAssertFalse(ImageModel.klein.supportsMask)
        XCTAssertFalse(ImageModel.flux3.supportsSeed)
        XCTAssertFalse(ImageModel.flux31.supportsSeed)
        XCTAssertFalse(ImageModel.klein.editResolutions.contains("match_input"))
        XCTAssertEqual(ImageModel.klein.defaultGrounding, .off)
        XCTAssertEqual(ImageModel.klein.kleinPrice(resolution: "1k"), 0.009)
        XCTAssertNil(ImageModel.flux3.kleinPrice(resolution: "1k"))
    }

    func testRequestOmitsDefaultsAndUnknownFields() throws {
        let body = try json(Flux3KleinImageRequest(prompt: "p"))
        XCTAssertEqual(Set(body.keys), ["prompt", "resolution", "safety_tolerance"])
        XCTAssertNil(body["grounding"], "Klein no tiene grounding: enviarlo daría 422")
    }

    func testSeedStepsAndFormat() throws {
        let body = try json(Flux3KleinImageRequest(prompt: "p", images: ["a"], resolution: "match_input",
                                                    seed: 42, steps: 40, outputFormat: .png))
        XCTAssertEqual(body["seed"] as? Int, 42)
        XCTAssertNil(body["steps"], "40 se limita a 16, el valor por defecto, y no se envía")
        XCTAssertEqual(body["output_format"] as? String, "png")
        XCTAssertEqual(body["resolution"] as? String, "1k", "match_input no existe en Klein")
        let fewer = try json(Flux3KleinImageRequest(prompt: "p", steps: 8))
        XCTAssertEqual(fewer["steps"] as? Int, 8)
    }

    func testModelBuildsKleinRequest() throws {
        let options = FluxImageOptions(aspectRatio: "match_first_image", resolution: "2MP", grounding: .force,
                                       outputFormat: .png, seed: 7, steps: 12)
        let request = ImageModel.klein.request(prompt: "p", options: options, mask: "m")
        XCTAssertEqual(request.endpoint, .flux3ImageKlein)
        let body = try json(request)
        XCTAssertNil(body["grounding"])
        XCTAssertNil(body["mask"])
        XCTAssertNil(body["aspect_ratio"])
        XCTAssertEqual(body["resolution"] as? String, "1.5k")
        XCTAssertEqual(body["seed"] as? Int, 7)
        XCTAssertEqual(body["steps"] as? Int, 12)
    }

    func testSettingsRoundTrip() {
        let s = Flux3ImageSettings(parameters: .object(["seed": .number(99), "steps": .number(10)]), model: .klein)
        XCTAssertEqual(s.seed, 99)
        XCTAssertEqual(s.steps, 10)
        XCTAssertEqual(s.groundingMode, .off)
    }

    func testGuidesUseFlux3Rules() {
        XCTAssertTrue(FluxGuide.text(for: .klein).hasPrefix(FluxGuide.text))
        XCTAssertTrue(FluxGuide.text(for: .klein).contains("flux-3-image-klein"))
        XCTAssertEqual(PromptEnhancer.systemPrompt(for: .image, model: .klein),
                       PromptEnhancer.systemPrompt(for: .image, model: .flux3))
    }

    func testExactSizePerModel() throws {
        XCTAssertTrue(ImageModel.flux3.isValidExactSize(width: 3000, height: 2000))
        XCTAssertFalse(ImageModel.flux3.isValidExactSize(width: 3000, height: 2000, withReferences: true), "más de 4 MP con referencias")
        XCTAssertFalse(ImageModel.flux3.isValidExactSize(width: 200, height: 800))
        XCTAssertTrue(ImageModel.klein.isValidExactSize(width: 200, height: 800))
        XCTAssertFalse(ImageModel.klein.isValidExactSize(width: 64, height: 1000), "más de 8:1")

        let body = try json(Flux3ImageRequest(prompt: "p", aspectRatio: "16:9", resolution: "2k", width: 1600, height: 900))
        XCTAssertEqual(body["width"] as? Int, 1600)
        XCTAssertEqual(body["height"] as? Int, 900)
        XCTAssertNil(body["resolution"])
        XCTAssertNil(body["aspect_ratio"])

        let invalid = try json(Flux3ImageRequest(prompt: "p", width: 100, height: 100))
        XCTAssertNil(invalid["width"])
        XCTAssertEqual(invalid["resolution"] as? String, "1k")

        let viaModel = try json(ImageModel.klein.request(prompt: "p", options: FluxImageOptions(width: 512, height: 768)))
        XCTAssertEqual(viaModel["width"] as? Int, 512)
        XCTAssertNil(viaModel["resolution"])
    }
}

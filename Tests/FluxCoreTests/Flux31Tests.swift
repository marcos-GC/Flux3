import CoreGraphics
import ImageIO
import XCTest
@testable import FluxCore

/// FLUX 3.1 Image y lo que cambia al elegir un modelo u otro.
final class Flux31Tests: XCTestCase {
    private func json<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: - Modelo

    func testEndpoints() {
        XCTAssertEqual(ImageModel.flux3.endpoint.path, "v1/flux-3-image")
        XCTAssertEqual(ImageModel.flux31.endpoint.path, "v1/flux-3.1-image")
        XCTAssertEqual(BFLEndpoint.flux31Image.displayName, "FLUX 3.1 Image")
        XCTAssertFalse(BFLEndpoint.flux31Image.isVideo)
        XCTAssertEqual(SafetyTolerance.range(for: .flux31Image), 0...4)
        XCTAssertEqual(ImageModel(endpointPath: "v1/flux-3.1-image"), .flux31)
        XCTAssertEqual(ImageModel(endpointPath: "v1/flux-3-image"), .flux3)
        XCTAssertNil(ImageModel(endpointPath: "v1/flux-tools/erase-v1"))
        XCTAssertNil(ImageModel(endpointPath: nil))
    }

    func testOptionsPerModel() {
        XCTAssertTrue(ImageModel.flux31.aspectRatios.contains("match_first_image"))
        XCTAssertFalse(ImageModel.flux3.aspectRatios.contains("match_first_image"))
        XCTAssertTrue(ImageModel.flux31.resolutions.contains("16MP"))
        XCTAssertTrue(ImageModel.flux31.resolutions.contains("uhd"))
        XCTAssertFalse(ImageModel.flux31.resolutions.contains("768sq"))
        XCTAssertEqual(ImageModel.flux3.editResolutions.last, "match_input")
        XCTAssertEqual(ImageModel.flux31.editResolutions.first, "match_first_image")
        XCTAssertTrue(ImageModel.flux31.supportsMask)
        XCTAssertFalse(ImageModel.flux3.supportsMask)
        XCTAssertTrue(ImageModel.flux3.boxesInPrompt)
        XCTAssertFalse(ImageModel.flux31.boxesInPrompt)
        XCTAssertEqual(ImageModel.flux31.suggestedEditResolution(width: 4000, height: 3000), "match_first_image")
        XCTAssertEqual(ImageModel.flux3.suggestedEditResolution(width: 1800, height: 1350), "1.5k")
    }

    func testConvertResolutionBetweenModels() {
        XCTAssertEqual(ImageModel.flux31.convertResolution("1k"), "1k")
        XCTAssertEqual(ImageModel.flux31.convertResolution("1.5k"), "2MP")
        XCTAssertEqual(ImageModel.flux31.convertResolution("768sq"), "1MP")
        XCTAssertEqual(ImageModel.flux31.convertResolution("match_input", forEdit: true), "match_first_image")
        XCTAssertEqual(ImageModel.flux31.convertResolution("match_input"), "auto")
        XCTAssertEqual(ImageModel.flux3.convertResolution("match_first_image", forEdit: true), "match_input")
        XCTAssertEqual(ImageModel.flux3.convertResolution("2MP"), "1.5k")
        XCTAssertEqual(ImageModel.flux3.convertResolution("16MP"), "4k")
        XCTAssertEqual(ImageModel.flux3.convertResolution("auto"), "1k")
        XCTAssertEqual(ImageModel.flux3.convertResolution("uhd"), "2k")
        XCTAssertEqual(ImageModel.flux3.convertAspectRatio("match_first_image"), "auto")
        XCTAssertEqual(ImageModel.flux3.convertAspectRatio("3:2"), "3:2")
    }

    // MARK: - Petición

    func testMinimalFlux31RequestSendsOnlyNonDefaults() throws {
        let body = try json(Flux31ImageRequest(prompt: "una silla"))
        XCTAssertEqual(body["prompt"] as? String, "una silla")
        XCTAssertEqual(body["safety_tolerance"] as? Int, 2)
        for key in ["images", "mask", "aspect_ratio", "resolution", "width", "height", "grounding",
                    "bounding_boxes", "mode", "output_format"] {
            XCTAssertNil(body[key], key)
        }
    }

    func testFullFlux31Request() throws {
        let body = try json(Flux31ImageRequest(
            prompt: "p", images: ["a", "b"], mask: "m", aspectRatio: "match_first_image",
            resolution: "match_first_image", safetyTolerance: 9, grounding: .force,
            boundingBoxes: [Flux31BoundingBox(id: "x_1", desc: "d", bbox: [0, 0, 1, 1])],
            mode: .fast, outputFormat: .png
        ))
        XCTAssertEqual(body["images"] as? [String], ["a", "b"])
        XCTAssertEqual(body["mask"] as? String, "m")
        XCTAssertEqual(body["aspect_ratio"] as? String, "match_first_image")
        XCTAssertEqual(body["resolution"] as? String, "match_first_image")
        XCTAssertEqual(body["safety_tolerance"] as? Int, 4, "Se ajusta al máximo")
        XCTAssertEqual(body["grounding"] as? String, "force")
        XCTAssertEqual(body["mode"] as? String, "fast")
        XCTAssertEqual(body["output_format"] as? String, "png")
        XCTAssertEqual((body["bounding_boxes"] as? [[String: Any]])?.first?["id"] as? String, "x_1")
    }

    func testMaskLimitsImagesToNineAndNeedsImages() throws {
        let withMask = Flux31ImageRequest(prompt: "p", images: Array(repeating: "x", count: 12), mask: "m")
        XCTAssertEqual(withMask.images?.count, 9)
        let without = Flux31ImageRequest(prompt: "p", images: Array(repeating: "x", count: 12))
        XCTAssertEqual(without.images?.count, 10)
        XCTAssertNil(Flux31ImageRequest(prompt: "p", mask: "m").mask, "Sin imagen 1 no hay sobre qué aplicar la máscara")
    }

    func testExactSizeOverridesAspectAndResolution() throws {
        let body = try json(Flux31ImageRequest(prompt: "p", aspectRatio: "1:1", resolution: "4k", width: 2560, height: 1080))
        XCTAssertEqual(body["width"] as? Int, 2560)
        XCTAssertEqual(body["height"] as? Int, 1080)
        XCTAssertNil(body["aspect_ratio"])
        XCTAssertNil(body["resolution"])
        // Fuera de límites (más de 8:1) se ignora y se usan proporción y resolución.
        let bad = try json(Flux31ImageRequest(prompt: "p", aspectRatio: "1:1", width: 4000, height: 400))
        XCTAssertNil(bad["width"])
        XCTAssertEqual(bad["aspect_ratio"] as? String, "1:1")
        XCTAssertTrue(Flux31ImageRequest.isValidSize(width: 500, height: 500))
        XCTAssertFalse(Flux31ImageRequest.isValidSize(width: 176, height: 2000))
        XCTAssertFalse(Flux31ImageRequest.isValidSize(width: 5000, height: 5000))
    }

    func testBoundingBoxEncoding() throws {
        // «target» nunca lleva src_bbox (la API devuelve 422).
        let target = try json(Flux31BoundingBox(id: "a", desc: "d", from: "target", srcBbox: [0, 0, 1, 1], tgtBbox: [0.1, 0.2, 0.3, 0.4]))
        XCTAssertNil(target["src_bbox"])
        XCTAssertEqual(target["tgt_bbox"] as? [Double], [0.1, 0.2, 0.3, 0.4])
        // Quitar: tgt_bbox explícitamente null.
        let remove = try json(Flux31BoundingBox(id: "b", desc: "d", from: "ref_image_0", srcBbox: [0, 0, 0.5, 0.5],
                                                tgtBbox: [0, 0, 1, 1], removes: true))
        XCTAssertTrue(remove.keys.contains("tgt_bbox"))
        XCTAssertTrue(remove["tgt_bbox"] is NSNull)
        XCTAssertEqual(remove["src_bbox"] as? [Double], [0, 0, 0.5, 0.5])
        // desc se corta a 1000 caracteres.
        let long = Flux31BoundingBox(id: "c", desc: String(repeating: "x", count: 1500))
        XCTAssertEqual(long.desc?.count, 1000)
    }

    func testRequestBuilderPerModel() throws {
        let options = FluxImageOptions(aspectRatio: "match_first_image", resolution: "match_first_image",
                                       safetyTolerance: 2, grounding: .force, quality: .fast, outputFormat: .png)
        let box = Flux31BoundingBox(id: "r", desc: "d", from: "target", tgtBbox: [0, 0, 1, 1])

        let r31 = ImageModel.flux31.request(prompt: "p", images: ["a"], options: options, mask: "m", boxes: [box])
        XCTAssertEqual(r31.endpoint, .flux31Image)
        let b31 = try json(r31)
        XCTAssertEqual(b31["mask"] as? String, "m")
        XCTAssertEqual(b31["grounding"] as? String, "force")
        XCTAssertNotNil(b31["bounding_boxes"])

        let r3 = ImageModel.flux3.request(prompt: "p", images: ["a"], options: options, mask: "m", boxes: [box])
        XCTAssertEqual(r3.endpoint, .flux3Image)
        let b3 = try json(r3)
        XCTAssertNil(b3["mask"], "FLUX 3 no admite máscara")
        XCTAssertNil(b3["bounding_boxes"])
        XCTAssertNil(b3["mode"])
        XCTAssertNil(b3["aspect_ratio"], "match_first_image pasa a auto en FLUX 3")
        XCTAssertEqual(b3["resolution"] as? String, "match_input")
        XCTAssertNil(b3["grounding"], "force = activada (por defecto) en FLUX 3")
    }

    func testSettingsFromSavedParameters() {
        let s31 = Flux3ImageSettings(parameters: .object(["grounding": .string("force"), "mode": .string("fast")]), model: .flux31)
        XCTAssertEqual(s31.groundingMode, .force)
        XCTAssertTrue(s31.grounding)
        XCTAssertEqual(s31.quality, .fast)
        XCTAssertEqual(s31.resolution, "auto")
        let unsent = Flux3ImageSettings(parameters: .object([:]), model: .flux31)
        XCTAssertEqual(unsent.groundingMode, .off, "En FLUX 3.1, sin grounding es off")
        let old = Flux3ImageSettings(parameters: .object(["grounding": .bool(false)]))
        XCTAssertEqual(old.groundingMode, .off)
        XCTAssertEqual(Flux3ImageSettings(parameters: .object([:])).groundingMode, .auto)
    }

    // MARK: - Editar con precisión

    func testPreciseEditFlux31() throws {
        let regions = [
            EditRegionSpec(number: 1, kind: .edit, source: PixelRect(x: 241, y: 34, width: 583, height: 219),
                           instruction: "make the hat bright red"),
            EditRegionSpec(number: 2, kind: .new, target: PixelRect(x: 700, y: 700, width: 200, height: 200),
                           instruction: "a green armchair", referenceImageIndex: 1),
            EditRegionSpec(number: 3, kind: .move, source: PixelRect(x: 0, y: 0, width: 100, height: 100),
                           target: PixelRect(x: 800, y: 0, width: 100, height: 100), instruction: ""),
            EditRegionSpec(number: 4, kind: .remove, source: PixelRect(x: 0, y: 900, width: 100, height: 100),
                           instruction: "the floor lamp"),
            EditRegionSpec(number: 5, kind: .anchor, source: PixelRect(x: 400, y: 400, width: 200, height: 200), instruction: ""),
        ]
        let edit = PreciseEdit.buildFlux31(globalInstruction: "warmer light", regions: regions,
                                           imageWidth: 1000, imageHeight: 1000)
        XCTAssertTrue(edit.prompt.hasPrefix("Edit <ref_image_0>. warmer light. Apply this edit to the marked area <region_1> in the upper middle: \"make the hat bright red\"."))
        XCTAssertTrue(edit.prompt.hasSuffix(PreciseEdit.closingSentence31))
        XCTAssertFalse(edit.prompt.contains("["), "Las cajas no van en el prompt")
        XCTAssertTrue(edit.prompt.contains("Remove the element in the marked area <region_4> in the lower left: \"the floor lamp\"."))
        XCTAssertEqual(edit.boxes.count, 5)
        XCTAssertEqual(edit.droppedBoxes, 0)

        let rows = try edit.boxes.map { try json($0) }
        XCTAssertEqual(rows[0]["from"] as? String, "target")
        XCTAssertNil(rows[0]["src_bbox"])
        XCTAssertEqual(rows[0]["tgt_bbox"] as? [Double], [0.034, 0.241, 0.253, 0.824])
        XCTAssertEqual(rows[0]["desc"] as? String, "make the hat bright red")
        XCTAssertEqual(rows[1]["from"] as? String, "ref_image_1")
        XCTAssertEqual(rows[1]["src_bbox"] as? [Double], [0, 0, 1, 1])
        XCTAssertEqual(rows[2]["from"] as? String, "ref_image_0")
        XCTAssertEqual(rows[2]["src_bbox"] as? [Double], [0, 0, 0.1, 0.1])
        XCTAssertEqual(rows[2]["tgt_bbox"] as? [Double], [0, 0.8, 0.1, 0.9])
        XCTAssertTrue(rows[3]["tgt_bbox"] is NSNull)
        XCTAssertEqual(rows[4]["src_bbox"] as? [Double], rows[4]["tgt_bbox"] as? [Double])
    }

    func testPreciseEditFlux31LimitsBoxes() {
        let copies = (0..<40).map { PixelRect(x: Double($0 * 20), y: 0, width: 20, height: 20) }
        let region = EditRegionSpec(number: 1, kind: .new, target: PixelRect(x: 0, y: 500, width: 50, height: 50),
                                    instruction: "a candle", copies: copies)
        let edit = PreciseEdit.buildFlux31(globalInstruction: "", regions: [region], imageWidth: 1000, imageHeight: 1000)
        XCTAssertEqual(edit.boxes.count, 32)
        XCTAssertEqual(edit.droppedBoxes, 9)
    }

    func testRemoveKindInFlux3Prompt() {
        let r = EditRegionSpec(number: 1, kind: .remove, source: PixelRect(x: 265, y: 40, width: 135, height: 815),
                               instruction: "")
        XCTAssertTrue(r.isUsable)
        let prompt = PreciseEdit.buildPrompt(globalInstruction: "", regions: [r], imageWidth: 1000, imageHeight: 1000)
        XCTAssertTrue(prompt.contains("Remove the element in the marked area <region_1> in the middle left."))
        XCTAssertTrue(prompt.contains(#"{"id":"region_1","from":"ref_image_0","src_bbox":[40,265,855,400],"tgt_bbox":null,"desc":"The element in this area, together with its shadow and reflection."}"#))
    }

    // MARK: - Pintar y rellenar

    func testMaskFillFlux31Prompt() {
        let p = MaskFill.flux31Prompt(instruction: "a green velvet armchair", hasReference: true)
        XCTAssertTrue(p.hasPrefix("Inside the painted mask in image 1: a green velvet armchair."))
        XCTAssertTrue(p.contains("Use image 2 as the reference"))
        XCTAssertTrue(p.hasSuffix("Keep everything outside the mask completely unchanged."))
        XCTAssertFalse(MaskFill.flux31Prompt(instruction: "a rug!").contains("image 2"))
        let several = MaskFill.flux31Prompt(instruction: "espresso cups", referenceCount: 3)
        XCTAssertTrue(several.contains("Use images 2, 3 and 4 as references for what goes inside the mask."))
        XCTAssertEqual(MaskFill.flux31Prompt(instruction: "a rug", referenceCount: 1),
                       MaskFill.flux31Prompt(instruction: "a rug", hasReference: true))
        XCTAssertFalse(MaskFill.flux31Prompt(instruction: "a rug", referenceCount: 0).contains("reference"))
    }

    func testMaskFillFlux31MaskPNG() throws {
        let stroke = MaskStroke(points: [CGPoint(x: 0.25, y: 0.25), CGPoint(x: 0.75, y: 0.25),
                                         CGPoint(x: 0.75, y: 0.75), CGPoint(x: 0.25, y: 0.75)],
                                radius: 0, erases: false, isPolygon: true)
        let data = try XCTUnwrap(MaskFill.flux31MaskPNG(strokes: [stroke], inverted: false, width: 200, height: 100,
                                                        grow: 0, feather: 0))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 200)
        XCTAssertEqual(image.height, 100)
        // Centro blanco (cambia), esquina negra (se conserva).
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 200,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 200, height: 100))
        let px = try XCTUnwrap(ctx.data).bindMemory(to: UInt8.self, capacity: 200 * 100)
        XCTAssertEqual(px[50 * 200 + 100], 255)
        XCTAssertEqual(px[2 * 200 + 2], 0)
    }

    // MARK: - Mejorador y asistente

    func testEnhancerFollowsModel() throws {
        let data = try PromptEnhancer.requestBody(
            userPrompt: "la Sagrada Familia al atardecer",
            context: .init(kind: .image, model: .flux31, grounding: .off)
        )
        let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let system = try XCTUnwrap((body["system"] as? [[String: Any]])?.first?["text"] as? String)
        XCTAssertTrue(system.contains("FLUX 3.1 Image"))
        XCTAssertTrue(system.contains("<consulta_internet>"))
        let content = try XCTUnwrap((body["messages"] as? [[String: Any]])?.first?["content"] as? String)
        XCTAssertTrue(content.contains("<tipo>FLUX 3.1 Image</tipo>"))
        XCTAssertTrue(content.contains("<consulta_internet>off</consulta_internet>"))

        // En FLUX 3 no se cuenta el modo de consulta (solo hay activada o no).
        let flux3 = PromptEnhancer.userMessage(userPrompt: "x", context: .init(kind: .image, grounding: .off))
        XCTAssertFalse(flux3.contains("consulta_internet"))
        XCTAssertNotEqual(PromptEnhancer.systemPrompt(for: .edit, model: .flux3),
                          PromptEnhancer.systemPrompt(for: .edit, model: .flux31))
        XCTAssertEqual(PromptEnhancer.systemPrompt(for: .video, model: .flux3),
                       PromptEnhancer.systemPrompt(for: .video, model: .flux31))
    }

    func testEnhancerMaskAndRemoveFields() {
        let mask = PromptEnhancer.userMessage(userPrompt: "un mural", context: .init(kind: .edit, editField: .mask, model: .flux31))
        XCTAssertTrue(mask.contains("Pintar y rellenar"))
        XCTAssertTrue(mask.contains("Zona pintada (máscara)"))
        XCTAssertTrue(PromptEnhancer.systemPrompt(for: .edit, model: .flux31).contains("Inside the painted mask"))
        let remove = PromptEnhancer.userMessage(userPrompt: "la lámpara", context: .init(kind: .edit, editField: .regionRemove))
        XCTAssertTrue(remove.contains("Región «Quitar»"))
    }

    func testGuidePerModel() {
        XCTAssertEqual(FluxGuide.text(for: .flux3), FluxGuide.text)
        let g31 = FluxGuide.text(for: .flux31)
        XCTAssertTrue(g31.contains("flux-3.1-image"))
        XCTAssertTrue(g31.contains("match_first_image"))
        XCTAssertTrue(g31.contains("bounding_boxes"))
        XCTAssertFalse(g31.contains("match_input"))
        XCTAssertFalse(g31.contains("0–1000"))
        XCTAssertTrue(g31.contains("## Formato de los prompts (obligatorio)"), "Conserva el formato que lee la app")
    }
}

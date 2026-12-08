import CoreGraphics
import XCTest
@testable import FluxCore

/// Selección por texto: peticiones a fal.ai, respuestas, coste y geometría de las capas de Seedream.
final class LayerSeparationTests: XCTestCase {
    private func json<T: Encodable>(_ value: T) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    // MARK: Peticiones

    func testSam3RequestAsksForPureMasksPerObject() throws {
        let body = try json(Sam3Request(imageURL: "data:image/jpeg;base64,AAAA", prompt: "  lamp \n", maxMasks: 80))
        XCTAssertEqual(body["image_url"] as? String, "data:image/jpeg;base64,AAAA")
        XCTAssertEqual(body["prompt"] as? String, "lamp")
        XCTAssertEqual(body["apply_mask"] as? Bool, false, "máscaras puras, no aplicadas sobre la imagen")
        XCTAssertEqual(body["return_multiple_masks"] as? Bool, true)
        XCTAssertEqual(body["max_masks"] as? Int, 32, "el máximo que admite fal")
        XCTAssertEqual(body["include_scores"] as? Bool, true)
        XCTAssertEqual(body["include_boxes"] as? Bool, true)
        XCTAssertEqual(body["output_format"] as? String, "png")
        XCTAssertEqual(body.count, 8)
    }

    func testSam3PointRequestSendsClicksInPixelsOfTheSentImage() throws {
        let points = [PickPoint(u: 0.5, v: 0.25), PickPoint(u: 1, v: -0.2, positive: false)]
        let body = try json(Sam3PointRequest(imageURL: "u", points: points, width: 2560, height: 1440))
        XCTAssertEqual(body["image_url"] as? String, "u")
        XCTAssertEqual(body["prompt"] as? String, "", "sin texto: segmenta lo señalado")
        XCTAssertEqual(body["apply_mask"] as? Bool, false)
        XCTAssertEqual(body["return_multiple_masks"] as? Bool, false)
        XCTAssertEqual(body["max_masks"] as? Int, 1)
        XCTAssertEqual(body["output_format"] as? String, "png")
        let sent = try XCTUnwrap(body["point_prompts"] as? [[String: Any]])
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent[0]["x"] as? Int, 1280)
        XCTAssertEqual(sent[0]["y"] as? Int, 360)
        XCTAssertEqual(sent[0]["label"] as? Int, 1)
        XCTAssertEqual(sent[0]["object_id"] as? Int, 1)
        // Fuera de la imagen se lleva al borde; ⌥-clic = punto negativo.
        XCTAssertEqual(sent[1]["x"] as? Int, 2559)
        XCTAssertEqual(sent[1]["y"] as? Int, 0)
        XCTAssertEqual(sent[1]["label"] as? Int, 0)
    }

    func testPickPointPixelHandlesDegenerateSizes() {
        XCTAssertEqual(PickPoint(u: 0.5, v: 0.5).pixel(width: 0, height: 0).x, 0)
        XCTAssertEqual(PickPoint(u: .nan, v: 0.999).pixel(width: 100, height: 100).x, 0)
        XCTAssertEqual(PickPoint(u: .nan, v: 0.999).pixel(width: 100, height: 100).y, 99)
    }

    func testLayerizeRequestPerEngine() throws {
        let pro = try json(LayerizeRequest(imageURL: "u", prompt: "la mesa y la lámpara", engine: .seedreamPro))
        XCTAssertEqual(pro["image_url"] as? String, "u")
        XCTAssertEqual(pro["prompt"] as? String, "Separate into layers: la mesa y la lámpara. Return layer names in Spanish.")
        XCTAssertEqual(pro["image_size"] as? String, "auto")
        XCTAssertEqual(pro["output_format"] as? String, "png")
        XCTAssertNil(pro["max_images"], "5 Pro no tiene ese campo")
        // 5.5 admite hasta 100 imágenes: se limita a base + 16 para que cueste como mucho lo que 5 Pro.
        let v55 = try json(LayerizeRequest(imageURL: "u", prompt: "", engine: .seedream55))
        XCTAssertEqual(v55["max_images"] as? Int, 17)
        XCTAssertEqual(v55["prompt"] as? String, "Return layer names in Spanish.")
    }

    func testDataURI() {
        XCTAssertEqual(LayerSeparation.dataURI(base64: "AAAA", isPNG: false), "data:image/jpeg;base64,AAAA")
        XCTAssertEqual(LayerSeparation.dataURI(base64: "AAAA", isPNG: true), "data:image/png;base64,AAAA")
    }

    // MARK: Respuestas

    func testSam3ResponseDecodes() throws {
        let data = Data(#"""
        {"image":{"url":"https://v3b.fal.media/p.png"},
         "masks":[{"url":"https://v3b.fal.media/a.png","content_type":"image/png","file_name":"a.png","file_size":4404019,"width":1024,"height":1024},
                  {"url":"https://v3b.fal.media/b.png"}],
         "metadata":[{"index":0,"score":0.91,"box":[0.5,0.5,0.2,0.3]},{"index":1}],
         "scores":[0.91,null],"boxes":[[0.5,0.5,0.2,0.3],null]}
        """#.utf8)
        let response = try JSONDecoder().decode(Sam3Response.self, from: data)
        XCTAssertEqual(response.masks.count, 2)
        XCTAssertEqual(response.masks[0].width, 1024)
        XCTAssertNil(response.masks[1].width)
        XCTAssertEqual(response.score(at: 0), 0.91)
        XCTAssertNil(response.score(at: 1))
        XCTAssertNil(response.score(at: 9))
        // El ejemplo de la documentación: solo `masks` (y sin puntuaciones).
        let minimal = try JSONDecoder().decode(Sam3Response.self, from: Data(#"{"masks":[],"metadata":[{}]}"#.utf8))
        XCTAssertTrue(minimal.masks.isEmpty)
    }

    func testLayerizeResponseDecodesBaseAndLayersInOrder() throws {
        // Forma del resultado real que enseña la página de Seedream 5.5 (base + capas con caja y nombre).
        let data = Data(#"""
        {"images":[{"url":"https://v3b.fal.media/base.png"}],
         "layers":[
           {"image":{"url":"https://v3b.fal.media/vase.png","width":null,"height":null},"z_index":2,
            "bounding_box":{"absolute":[621,380,1197,1367],"normalized":[248,227,478,816]},
            "name":"Jarrón de cristal azul","description":"…","text_recognition":null},
           {"image":{"url":"https://v3b.fal.media/base.png"},"z_index":0,"bounding_box":null,"name":null},
           {"image":{"url":"https://v3b.fal.media/plinth.png"},"z_index":1,
            "bounding_box":{"absolute":[343,811,2068,1675],"normalized":[137,484,826,1000]},"name":"Pedestal"}
         ]}
        """#.utf8)
        let response = try JSONDecoder().decode(LayerizeResponse.self, from: data)
        XCTAssertEqual(response.base?.image.url, "https://v3b.fal.media/base.png")
        XCTAssertEqual(response.objects.map(\.name), ["Pedestal", "Jarrón de cristal azul"], "de abajo arriba")
        XCTAssertEqual(response.objects.first?.boundingBox?.absolute, [343, 811, 2068, 1675])
        XCTAssertEqual(response.objects.last?.boundingBox?.normalized, [248, 227, 478, 816])
    }

    /// El ejemplo del esquema omite `z_index`: la base es la que no trae caja y el orden es el recibido.
    func testLayerizeResponseWithoutZIndex() throws {
        let data = Data(#"""
        {"layers":[{"image":{"url":"base"}},
                   {"image":{"url":"a"},"bounding_box":{"absolute":[0,0,10,10],"normalized":[0,0,100,100]},"name":"A"},
                   {"image":{"url":"b"},"bounding_box":{"absolute":[5,5,10,10],"normalized":[50,50,100,100]},"name":"B"}]}
        """#.utf8)
        let response = try JSONDecoder().decode(LayerizeResponse.self, from: data)
        XCTAssertEqual(response.base?.image.url, "base")
        XCTAssertEqual(response.objects.map(\.image.url), ["a", "b"])
        let empty = try JSONDecoder().decode(LayerizeResponse.self, from: Data(#"{"layers":[]}"#.utf8))
        XCTAssertNil(empty.base)
        XCTAssertTrue(empty.objects.isEmpty)
    }

    // MARK: Texto

    func testSplitPromptsOnePerObject() {
        XCTAssertEqual(LayerSeparation.splitPrompts("la mesa y la lámpara"), ["mesa", "lámpara"])
        XCTAssertEqual(LayerSeparation.splitPrompts("The goat and the box"), ["goat", "box"])
        XCTAssertEqual(LayerSeparation.splitPrompts("sofá gris, una alfombra; el jarrón\nLa Alfombra."), ["sofá gris", "alfombra", "jarrón"])
        XCTAssertEqual(LayerSeparation.splitPrompts("wooden table"), ["wooden table"])
        XCTAssertEqual(LayerSeparation.splitPrompts("  ,  y , "), [])
        XCTAssertEqual(LayerSeparation.splitPrompts("a, b, c, d", limit: 2), ["a", "b"])
        XCTAssertEqual(LayerSeparation.splitPrompts("la"), ["la"], "una palabra sola no se quita aunque parezca un artículo")
    }

    /// Nombres reales devueltos el 5-12-2026: 5 Pro, corto y en español; 5.5, una descripción en chino.
    func testLayerTitle() {
        XCTAssertEqual(LayerSeparation.layerTitle(name: "Sujeto principal de la obra", number: 1), "Sujeto principal de la obra")
        XCTAssertEqual(LayerSeparation.layerTitle(name: "  Jarrón de cristal azul ", number: 2), "Jarrón de cristal azul")
        XCTAssertEqual(LayerSeparation.layerTitle(name: "深夜街角玻璃转角餐厅外立面，含深绿色弧形外框", number: 3), "Capa 3")
        XCTAssertEqual(LayerSeparation.layerTitle(name: nil, number: 4), "Capa 4")
        XCTAssertEqual(LayerSeparation.layerTitle(name: "  ", number: 5), "Capa 5")
        let long = LayerSeparation.layerTitle(name: "Barra de madera oscura con tazas blancas, vasos y taburetes redondos", number: 6)
        XCTAssertEqual(long.count, 40)
        XCTAssertTrue(long.hasSuffix("…"))
        XCTAssertTrue(long.hasPrefix("Barra de madera oscura"))
    }

    /// Respuesta real de `fal-ai/sam-3/image` (5-12-2026): `masks` sin puntuación propia y
    /// `metadata` con un `index` que no sigue el orden de la lista.
    func testRealSam3ResponseDecodes() throws {
        let data = Data(#"""
        {"image":{"url":"https://v3b.fal.media/a.png","width":1800,"height":1200,"content_type":"image/png"},
         "masks":[{"url":"https://v3b.fal.media/a.png","width":1800,"height":1200,"content_type":"image/png"},
                  {"url":"https://v3b.fal.media/b.png","width":1800,"height":1200,"content_type":"image/png"}],
         "metadata":[{"index":0,"score":0.95,"box":[0.31,0.61,0.13,0.18]},{"index":3,"score":0.90,"box":[0.73,0.60,0.09,0.05]}],
         "scores":[0.95,0.90],"boxes":[[0.31,0.61,0.13,0.18],[0.73,0.60,0.09,0.05]]}
        """#.utf8)
        let response = try JSONDecoder().decode(Sam3Response.self, from: data)
        XCTAssertEqual(response.masks.count, 2)
        XCTAssertEqual(response.masks[1].width, 1800)
    }

    /// Respuesta real de Seedream 5 Pro Layerize (5-12-2026): tamaños `null`, base sin caja ni nombre.
    /// La base devuelta medía 1376 × 752 y el PNG de la capa, 995 × 333: su caja ampliada.
    func testRealLayerizeResponseAndPlacement() throws {
        let data = Data(#"""
        {"images":[{"url":"https://v3b.fal.media/base.png","content_type":"image/png","file_name":"b.png","file_size":1536522,"width":null,"height":null}],
         "layers":[{"image":{"url":"https://v3b.fal.media/base.png","content_type":"image/png","file_name":"b.png","file_size":1536522,"width":null,"height":null},
                    "z_index":0,"bounding_box":null,"name":null,"description":null},
                   {"image":{"url":"https://v3b.fal.media/l.png","content_type":"image/png","file_name":"l.png","file_size":921276,"width":null,"height":null},
                    "z_index":1,"bounding_box":{"absolute":[701,364,1210,535],"normalized":[509,484,879,711]},
                    "name":"Sujeto principal de la obra","description":"…"}]}
        """#.utf8)
        let response = try JSONDecoder().decode(LayerizeResponse.self, from: data)
        XCTAssertEqual(response.base?.image.url, "https://v3b.fal.media/base.png")
        let layer = try XCTUnwrap(response.objects.first)
        XCTAssertEqual(response.objects.count, 1)
        // La imagen enviada medía 843 × 461: la caja se lleva a ese lienzo en proporción.
        let base = CGSize(width: 1376, height: 752), canvas = CGSize(width: 843, height: 461)
        let rect = try XCTUnwrap(LayerSeparation.canvasRect(box: try XCTUnwrap(layer.boundingBox), baseSize: base, canvas: canvas))
        assertRect(rect, CGRect(x: 701.0 / 1376 * 843, y: 364.0 / 752 * 461, width: 509.0 / 1376 * 843, height: 171.0 / 752 * 461))
        // El PNG (más grande que su caja, misma proporción) va dentro de la caja, no a lienzo completo.
        XCTAssertFalse(LayerSeparation.isFullCanvas(layerSize: CGSize(width: 995, height: 333), baseSize: base, rect: rect, canvas: canvas))
    }

    // MARK: Coste

    func testSam3CostIsPerObject() {
        let one = LayerSeparation.estimatedCost(engine: .sam3, objectCount: 1, basePixels: 4_000_000)
        XCTAssertEqual(one.min, 0.005, accuracy: 1e-9)
        XCTAssertEqual(one.text, "≈ 0,005 $")
        let two = LayerSeparation.estimatedCost(engine: .sam3, objectCount: 2, basePixels: 4_000_000)
        XCTAssertEqual(two.max, 0.01, accuracy: 1e-9)
        XCTAssertEqual(two.text, "≈ 0,01 $")
        // Sin nada escrito todavía se enseña el precio de una búsqueda.
        XCTAssertEqual(LayerSeparation.estimatedCost(engine: .sam3, objectCount: 0, basePixels: 1).min, 0.005, accuracy: 1e-9)
    }

    func testSeedreamCostIsARangePerLayer() {
        // 5 Pro: por capa generada; el precio se dobla si la base pasa de 1536 × 1536.
        let small = LayerSeparation.estimatedCost(engine: .seedreamPro, objectCount: 3, basePixels: 1024 * 1024)
        XCTAssertEqual(small.min, 0.0675, accuracy: 1e-9)
        XCTAssertEqual(small.max, 0.03375 * 17, accuracy: 1e-9)
        let large = LayerSeparation.estimatedCost(engine: .seedreamPro, objectCount: 3, basePixels: 2560 * 1920)
        XCTAssertEqual(large.min, 0.135, accuracy: 1e-9)
        XCTAssertEqual(large.max, 0.0675 * 17, accuracy: 1e-9)
        // 5.5: 0,012 $ por la entrada + cada imagen devuelta (base incluida).
        let v55 = LayerSeparation.estimatedCost(engine: .seedream55, objectCount: 0, basePixels: 2_000_000)
        XCTAssertEqual(v55.min, 0.072, accuracy: 1e-9)
        XCTAssertEqual(v55.max, 0.522, accuracy: 1e-9)
        XCTAssertEqual(v55.text, "0,072–0,52 $")
        let v55Large = LayerSeparation.estimatedCost(engine: .seedream55, objectCount: 0, basePixels: 2_610_001)
        XCTAssertEqual(v55Large.min, 0.012 + 0.0405 * 2, accuracy: 1e-9)
    }

    func testEnginesAndEndpoints() {
        XCTAssertEqual(SeparationEngine.sam3.endpoint, .sam3Image)
        XCTAssertEqual(SeparationEngine.seedreamPro.endpoint, .seedreamLayerizePro)
        XCTAssertEqual(SeparationEngine.seedream55.endpoint, .seedreamLayerize55)
        XCTAssertFalse(SeparationEngine.sam3.regenerates)
        XCTAssertTrue(SeparationEngine.seedreamPro.regenerates)
        XCTAssertTrue(SeparationEngine.seedream55.regenerates)
        XCTAssertEqual(SeparationEngine.qwenLayered.endpoint, .qwenImageLayered)
        XCTAssertEqual(FalEndpoint.qwenImageLayered.path, "fal-ai/qwen-image-layered")
        XCTAssertFalse(SeparationEngine.qwenLayered.regenerates, "se usa su alfa sobre los píxeles originales")
        XCTAssertTrue(SeparationEngine.sam3.needsPrompts)
        XCTAssertFalse(SeparationEngine.qwenLayered.needsPrompts)
        XCTAssertFalse(SeparationEngine.seedreamPro.needsPrompts)
    }

    func testQwenLayeredRequest() throws {
        let body = try json(QwenLayeredRequest(imageURL: "u", prompt: "  ", layers: 40))
        XCTAssertEqual(body["image_url"] as? String, "u")
        XCTAssertNil(body["prompt"], "sin descripción, el modelo la deduce")
        XCTAssertEqual(body["num_layers"] as? Int, 10, "el máximo que admite fal")
        XCTAssertEqual(body["output_format"] as? String, "png")
        let described = try json(QwenLayeredRequest(imageURL: "u", prompt: " salón ", layers: 1))
        XCTAssertEqual(described["prompt"] as? String, "salón")
        XCTAssertEqual(described["num_layers"] as? Int, 2, "el fondo y al menos un objeto")
    }

    func testQwenLayeredResponseSkipsTheBackground() throws {
        let data = Data(#"{"images":[{"url":"fondo"},{"url":"a"},{"url":"b"}],"seed":1,"has_nsfw_concepts":[false,false,false],"timings":{}}"#.utf8)
        let response = try JSONDecoder().decode(QwenLayeredResponse.self, from: data)
        XCTAssertEqual(response.objects.map(\.url), ["a", "b"])
    }

    func testQwenCostPerReturnedImage() {
        XCTAssertEqual(LayerSeparation.estimatedCost(engine: .qwenLayered, objectCount: 6, basePixels: 1).min, 0.30, accuracy: 1e-9)
        XCTAssertEqual(LayerSeparation.estimatedCost(engine: .qwenLayered, objectCount: 99, basePixels: 1).max, 0.50, accuracy: 1e-9)
        XCTAssertEqual(LayerSeparation.spent(engine: .qwenLayered, objectCount: 6, returnedLayers: 4, basePixels: 1), 0.20, accuracy: 1e-9)
    }

    func testDroppingFaintAlpha() throws {
        let mask = try XCTUnwrap(GrayMask(width: 2, height: 2, bytes: [3, 15, 16, 255]))
        XCTAssertEqual(mask.droppingFaint(below: 16).bytes, [0, 0, 16, 255])
    }

    // MARK: Geometría de las capas de Seedream

    private func assertRect(_ a: CGRect, _ b: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.minX, b.minX, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(a.minY, b.minY, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(a.width, b.width, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(a.height, b.height, accuracy: 1e-6, file: file, line: line)
    }

    func testCanvasRectScalesTheBoxToOurCanvas() throws {
        // La base devuelta mide 2000 × 1000 y nuestro lienzo 3000 × 1500: todo × 1,5.
        let box = try JSONDecoder().decode(LayerizeResponse.BoundingBox.self,
                                           from: Data(#"{"absolute":[200,100,600,500],"normalized":[100,100,300,500]}"#.utf8))
        let rect = try XCTUnwrap(LayerSeparation.canvasRect(box: box, baseSize: CGSize(width: 2000, height: 1000),
                                                            canvas: CGSize(width: 3000, height: 1500)))
        assertRect(rect, CGRect(x: 300, y: 150, width: 600, height: 600))
        // Mismo tamaño: la caja tal cual.
        let same = try XCTUnwrap(LayerSeparation.canvasRect(box: box, baseSize: CGSize(width: 2000, height: 1000),
                                                            canvas: CGSize(width: 2000, height: 1000)))
        assertRect(same, CGRect(x: 200, y: 100, width: 400, height: 400))
        // Sin caja absoluta se usa la normalizada (0–1000).
        let onlyNormalized = try JSONDecoder().decode(LayerizeResponse.BoundingBox.self,
                                                      from: Data(#"{"normalized":[100,100,300,500]}"#.utf8))
        let fromNormalized = try XCTUnwrap(LayerSeparation.canvasRect(box: onlyNormalized, baseSize: .zero,
                                                                      canvas: CGSize(width: 2000, height: 1000)))
        assertRect(fromNormalized, CGRect(x: 200, y: 100, width: 400, height: 400))
        // Caja vacía o del revés: no vale.
        let bad = try JSONDecoder().decode(LayerizeResponse.BoundingBox.self, from: Data(#"{"absolute":[600,100,200,500]}"#.utf8))
        XCTAssertNil(LayerSeparation.canvasRect(box: bad, baseSize: CGSize(width: 2000, height: 1000),
                                                canvas: CGSize(width: 2000, height: 1000)))
    }

    func testFullCanvasLayerDetection() {
        let base = CGSize(width: 2000, height: 1000)
        let box = CGRect(x: 200, y: 100, width: 400, height: 400)
        // PNG recortado a su caja.
        XCTAssertFalse(LayerSeparation.isFullCanvas(layerSize: CGSize(width: 400, height: 400), baseSize: base, rect: box, canvas: base))
        // PNG recortado pero reescalado: sigue teniendo la forma de la caja, no la de la base.
        XCTAssertFalse(LayerSeparation.isFullCanvas(layerSize: CGSize(width: 1024, height: 1024), baseSize: base, rect: box, canvas: base))
        // PNG a lienzo completo con el objeto dentro.
        XCTAssertTrue(LayerSeparation.isFullCanvas(layerSize: base, baseSize: base, rect: box, canvas: base))
        // Una capa que de verdad ocupa todo: da igual, va a su caja (que es el lienzo).
        XCTAssertFalse(LayerSeparation.isFullCanvas(layerSize: base, baseSize: base,
                                                    rect: CGRect(origin: .zero, size: base), canvas: base))
    }

    // MARK: Máscaras devueltas por SAM 3

    private func context(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    /// Máscara pura: blanco sobre negro, opaca. Se lee la luminosidad y se lleva al tamaño de la base.
    func testMaskFromOpaqueBlackAndWhiteImage() throws {
        let ctx = context(100, 50)
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        // En el contexto la y va hacia arriba: esto es la mitad izquierda de la franja de ARRIBA.
        ctx.fill(CGRect(x: 0, y: 25, width: 50, height: 25))
        let mask = try XCTUnwrap(GrayMask.fromModelOutput(try XCTUnwrap(ctx.makeImage()), width: 200, height: 100))
        XCTAssertEqual(mask.width, 200)
        XCTAssertTrue(mask.contains(u: 0.25, v: 0.25))
        XCTAssertFalse(mask.contains(u: 0.75, v: 0.25))
        XCTAssertFalse(mask.contains(u: 0.25, v: 0.75))
        let bounds = try XCTUnwrap(mask.bounds(threshold: 127))
        XCTAssertEqual(bounds.minX, 0, accuracy: 1)
        XCTAssertEqual(bounds.minY, 0, accuracy: 1)
        XCTAssertEqual(bounds.maxX, 100, accuracy: 2)
        XCTAssertEqual(bounds.maxY, 50, accuracy: 2)
    }

    /// Si fal devolviera el recorte aplicado sobre fondo transparente, la máscara es el alfa
    /// (aunque el objeto sea oscuro).
    func testMaskFromTransparentCutoutUsesAlpha() throws {
        let ctx = context(100, 100)
        ctx.setFillColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)
        ctx.fill(CGRect(x: 40, y: 40, width: 20, height: 20))
        let mask = try XCTUnwrap(GrayMask.fromModelOutput(try XCTUnwrap(ctx.makeImage()), width: 100, height: 100))
        XCTAssertTrue(mask.contains(u: 0.5, v: 0.5), "objeto oscuro pero opaco")
        XCTAssertFalse(mask.contains(u: 0.1, v: 0.1), "fondo transparente")
        XCTAssertEqual(Double(mask.area), 400, accuracy: 8)
    }
}

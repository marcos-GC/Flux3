import CoreGraphics
import ImageIO
import XCTest
@testable import FluxCore

/// Fase 3 del compositor: inpaint por capa y ampliar el lienzo sin mover las capas.
final class CollageCompositorTests: XCTestCase {
    private func solid(_ w: Int, _ h: Int, r: CGFloat, g: CGFloat, b: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    /// RGBA del píxel (x, y), con el origen arriba a la izquierda.
    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 4)
        out.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        }
        return out
    }

    // MARK: Inpaint

    func testInpaintTitle() {
        XCTAssertEqual(CollageInpaint.title(for: "Fondo"), "Inpaint – Fondo")
        XCTAssertEqual(CollageInpaint.title(for: " Lámpara "), "Inpaint – Lámpara")
        XCTAssertEqual(CollageInpaint.title(for: ""), "Inpaint – Capa")
    }

    /// Solo cambia la zona pintada; el resto de la capa queda idéntico y el tamaño no cambia,
    /// aunque el modelo devuelva otra resolución.
    func testPasteOnlyChangesThePaintedZone() throws {
        let original = solid(200, 100, r: 1, g: 0, b: 0)
        let generated = solid(400, 200, r: 0, g: 0, b: 1)
        // Un polígono en el cuarto superior izquierdo.
        let stroke = MaskStroke(points: [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.4, y: 0.1),
                                         CGPoint(x: 0.4, y: 0.4), CGPoint(x: 0.1, y: 0.4)],
                                radius: 0, erases: false, isPolygon: true)
        let result = try XCTUnwrap(CollageInpaint.paste(original: original, generated: generated, strokes: [stroke], inverted: false))
        XCTAssertEqual(result.width, 200)
        XCTAssertEqual(result.height, 100)
        XCTAssertEqual(pixel(result, 50, 25), [0, 0, 255, 255], "dentro: lo generado")
        XCTAssertEqual(pixel(result, 150, 75), [255, 0, 0, 255], "fuera: el original")
        XCTAssertEqual(pixel(result, 199, 0), [255, 0, 0, 255])
        XCTAssertEqual(pixel(result, 0, 99), [255, 0, 0, 255])
    }

    func testPasteWithoutMaskLeavesTheOriginal() throws {
        let original = solid(64, 64, r: 0, g: 1, b: 0)
        let result = try XCTUnwrap(CollageInpaint.paste(original: original, generated: solid(64, 64, r: 0, g: 0, b: 1),
                                                         strokes: [], inverted: false))
        XCTAssertEqual(pixel(result, 32, 32), [0, 255, 0, 255])
    }

    /// El recorte de la capa nueva deja ver lo rellenado aunque estuviera fuera del recorte anterior.
    func testVisibleMaskAddsThePaintedZone() throws {
        // Recorte anterior: solo la mitad izquierda.
        var bytes = [UInt8](repeating: 0, count: 100 * 100)
        for y in 0..<100 { for x in 0..<50 { bytes[y * 100 + x] = 255 } }
        let existing = try XCTUnwrap(GrayMask(width: 100, height: 100, bytes: bytes)?.cgImage())
        let stroke = MaskStroke(points: [CGPoint(x: 0.7, y: 0.2), CGPoint(x: 0.9, y: 0.2),
                                         CGPoint(x: 0.9, y: 0.4), CGPoint(x: 0.7, y: 0.4)],
                                radius: 0, erases: false, isPolygon: true)
        let image = try XCTUnwrap(CollageInpaint.visibleMask(existing: existing, strokes: [stroke], inverted: false,
                                                            width: 100, height: 100))
        let mask = try XCTUnwrap(GrayMask(image))
        XCTAssertTrue(mask.contains(u: 0.25, v: 0.5), "lo que ya se veía")
        XCTAssertTrue(mask.contains(u: 0.8, v: 0.3), "la zona rellenada")
        XCTAssertFalse(mask.contains(u: 0.8, v: 0.8), "lo demás sigue recortado")
        // Sin recorte previo no hace falta máscara: se ve todo.
        XCTAssertNil(CollageInpaint.visibleMask(existing: nil, strokes: [stroke], inverted: false, width: 100, height: 100))
    }

    // MARK: Ampliar el lienzo

    func testInsetsDragAndClamp() {
        var insets = CollageExpand.Insets()
        XCTAssertTrue(insets.isEmpty)
        // Tirar del lado derecho hacia fuera.
        insets = insets.dragged(horizontal: 1, vertical: 0, by: CGVector(dx: 120.4, dy: 50), limit: 1000)
        XCTAssertEqual(insets, CollageExpand.Insets(right: 120))
        // Tirar de la esquina superior izquierda hacia fuera (dx y dy negativos).
        insets = insets.dragged(horizontal: -1, vertical: -1, by: CGVector(dx: -80, dy: -40), limit: 1000)
        XCTAssertEqual(insets, CollageExpand.Insets(left: 80, top: 40, right: 120))
        // Hacia dentro nunca pasa de la base; hacia fuera, del límite.
        insets = insets.dragged(horizontal: -1, vertical: 1, by: CGVector(dx: 500, dy: 5000), limit: 1000)
        XCTAssertEqual(insets, CollageExpand.Insets(left: 0, top: 40, right: 120, bottom: 1000))
        XCTAssertFalse(insets.isEmpty)
    }

    /// Base enviada a su tamaño: el lienzo crece lo pedido y la base queda justo donde se dijo.
    func testPlanAtFullResolution() throws {
        let base = CGSize(width: 1600, height: 1200)
        let plan = try XCTUnwrap(CollageExpand.plan(baseSize: base, insets: .init(left: 160, top: 80, right: 320, bottom: 0),
                                                    sentSize: base))
        XCTAssertEqual(plan.offsetX, 160)
        XCTAssertEqual(plan.offsetY, 80)
        XCTAssertEqual(plan.requestWidth, 2080)
        XCTAssertEqual(plan.requestHeight, 1280)
        XCTAssertEqual(plan.originX, 160)
        XCTAssertEqual(plan.originY, 80)
        XCTAssertEqual(plan.canvasWidth, 2080)
        XCTAssertEqual(plan.canvasHeight, 1280)
        XCTAssertEqual(plan.megapixels, 2.6624, accuracy: 1e-9)
        XCTAssertEqual(plan.cost, 0.26624, accuracy: 1e-9)
    }

    func testPlanRoundsUpToMultiplesOf16OnTheFarSides() throws {
        let base = CGSize(width: 1000, height: 700)
        let plan = try XCTUnwrap(CollageExpand.plan(baseSize: base, insets: .init(right: 5), sentSize: base))
        XCTAssertEqual(plan.requestWidth % 16, 0)
        XCTAssertEqual(plan.requestHeight % 16, 0)
        XCTAssertEqual(plan.requestWidth, 1008)
        XCTAssertEqual(plan.requestHeight, 704)
        // Lo que sobra va a la derecha y abajo: la base no se mueve.
        XCTAssertEqual(plan.originX, 0)
        XCTAssertEqual(plan.originY, 0)
        XCTAssertNil(CollageExpand.plan(baseSize: base, insets: .init(), sentSize: base), "sin ampliar no hay nada que pedir")
    }

    /// Base grande enviada reducida: la petición va en píxeles de lo enviado y el lienzo nuevo,
    /// en píxeles de la base.
    func testPlanWithReducedImage() throws {
        let base = CGSize(width: 3000, height: 2000)
        let sent = CGSize(width: 1500, height: 1000)
        let plan = try XCTUnwrap(CollageExpand.plan(baseSize: base, insets: .init(left: 300, top: 200, right: 300, bottom: 200),
                                                    sentSize: sent))
        XCTAssertEqual(plan.offsetX, 150)
        XCTAssertEqual(plan.offsetY, 100)
        XCTAssertEqual(plan.requestWidth, 1808)
        XCTAssertEqual(plan.requestHeight, 1200)
        XCTAssertEqual(plan.originX, 300)
        XCTAssertEqual(plan.originY, 200)
        XCTAssertEqual(plan.canvasWidth, 3616)
        XCTAssertEqual(plan.canvasHeight, 2400)
    }

    /// Nunca se pide un lienzo de más de 4 MP: la base se envía más pequeña si hace falta.
    func testSendDimensionKeepsTheRequestUnder4MP() throws {
        let cases: [(CGSize, CollageExpand.Insets)] = [
            (CGSize(width: 3072, height: 2048), .init(left: 3072, top: 2048, right: 3072, bottom: 2048)),
            (CGSize(width: 2048, height: 2048), .init(right: 2048)),
            (CGSize(width: 3000, height: 400), .init(top: 1000, bottom: 1000)),
            (CGSize(width: 1024, height: 768), .init(left: 100)),
        ]
        for (base, insets) in cases {
            let side = CollageExpand.sendDimension(baseSize: base, insets: insets)
            XCTAssertLessThanOrEqual(side, 2560)
            let scale = min(1, Double(side) / Double(max(base.width, base.height)))
            let sent = CGSize(width: (Double(base.width) * scale).rounded(), height: (Double(base.height) * scale).rounded())
            let plan = try XCTUnwrap(CollageExpand.plan(baseSize: base, insets: insets, sentSize: sent))
            XCTAssertLessThanOrEqual(plan.requestWidth * plan.requestHeight, CollageExpand.maxRequestPixels, "\(base) \(insets)")
            XCTAssertGreaterThanOrEqual(plan.canvasWidth, plan.originX + Int(base.width))
            XCTAssertGreaterThanOrEqual(plan.canvasHeight, plan.originY + Int(base.height))
        }
        // Una base pequeña con poca ampliación se envía entera.
        XCTAssertEqual(CollageExpand.sendDimension(baseSize: CGSize(width: 1024, height: 768), insets: .init(left: 100)), 1024)
    }

    /// Lo importante: tras ampliar, cada capa sigue exactamente en el mismo sitio respecto a la foto.
    func testLayersStayExactlyInPlace() throws {
        let base = CGSize(width: 3000, height: 2000)
        let quads = [
            CollageQuad(rect: CGRect(x: 100, y: 50, width: 400, height: 300)),
            // Girada y en perspectiva: valen las mismas cuentas, esquina a esquina.
            CollageQuad(corners: [CGPoint(x: 1200.5, y: 700.25), CGPoint(x: 1800, y: 650),
                                  CGPoint(x: 1900.75, y: 1400), CGPoint(x: 1100, y: 1350.5)]),
            // Parte fuera de la base.
            CollageQuad(rect: CGRect(x: -80, y: 1900, width: 300, height: 300)),
        ]
        for sent in [base, CGSize(width: 1500, height: 1000), CGSize(width: 2560, height: 1707)] {
            for insets in [CollageExpand.Insets(left: 333, top: 127, right: 50, bottom: 801),
                           CollageExpand.Insets(right: 640), CollageExpand.Insets(top: 17)] {
                let plan = try XCTUnwrap(CollageExpand.plan(baseSize: base, insets: insets, sentSize: sent))
                for quad in quads {
                    let moved = CollageExpand.shifted(quad, by: plan)
                    for (before, after) in zip(quad.corners, moved.corners) {
                        // Posición respecto a la esquina de la foto: idéntica antes y después.
                        XCTAssertEqual(after.x - CGFloat(plan.originX), before.x, accuracy: 1e-9)
                        XCTAssertEqual(after.y - CGFloat(plan.originY), before.y, accuracy: 1e-9)
                    }
                    // Ni se escala ni se deforma.
                    XCTAssertEqual(moved.approximateSize.width, quad.approximateSize.width, accuracy: 1e-9)
                    XCTAssertEqual(moved.approximateSize.height, quad.approximateSize.height, accuracy: 1e-9)
                }
                // La base cabe entera en el lienzo nuevo y el desplazamiento es de píxeles enteros.
                XCTAssertGreaterThanOrEqual(plan.canvasWidth, plan.originX + 3000)
                XCTAssertGreaterThanOrEqual(plan.canvasHeight, plan.originY + 2000)
                // El desplazamiento coincide con lo que se pidió (salvo el redondeo al enviar reducida).
                XCTAssertEqual(Double(plan.originX), insets.left, accuracy: 2)
                XCTAssertEqual(Double(plan.originY), insets.top, accuracy: 2)
            }
        }
    }

    /// La base nueva conserva la foto original píxel a píxel en su sitio; alrededor, lo generado.
    func testComposeKeepsTheOriginalPixelsInPlace() throws {
        let original = solid(100, 60, r: 1, g: 0, b: 0)
        let plan = try XCTUnwrap(CollageExpand.plan(baseSize: CGSize(width: 100, height: 60),
                                                    insets: .init(left: 32, top: 16, right: 28, bottom: 20),
                                                    sentSize: CGSize(width: 100, height: 60)))
        XCTAssertEqual(plan.canvasWidth, 160)
        XCTAssertEqual(plan.canvasHeight, 96)
        let result = solid(plan.requestWidth, plan.requestHeight, r: 0, g: 0, b: 1)
        let composed = try XCTUnwrap(CollageExpand.compose(result: result, original: original, plan: plan))
        XCTAssertEqual(composed.width, 160)
        XCTAssertEqual(composed.height, 96)
        // Esquinas de la foto original, ya desplazadas.
        XCTAssertEqual(pixel(composed, 32, 16), [255, 0, 0, 255])
        XCTAssertEqual(pixel(composed, 131, 75), [255, 0, 0, 255])
        // Justo fuera: lo generado.
        XCTAssertEqual(pixel(composed, 31, 16), [0, 0, 255, 255])
        XCTAssertEqual(pixel(composed, 32, 15), [0, 0, 255, 255])
        XCTAssertEqual(pixel(composed, 132, 75), [0, 0, 255, 255])
        XCTAssertEqual(pixel(composed, 131, 76), [0, 0, 255, 255])
        XCTAssertEqual(pixel(composed, 0, 0), [0, 0, 255, 255])
        XCTAssertEqual(pixel(composed, 159, 95), [0, 0, 255, 255])
    }

    /// Una versión anterior del fondo, más pequeña que el lienzo actual: en su sitio y transparente alrededor.
    func testPaddedOlderVersion() throws {
        let old = solid(40, 30, r: 0, g: 1, b: 0)
        let padded = try XCTUnwrap(CollageExpand.padded(old, canvasWidth: 100, canvasHeight: 80, originX: 10, originY: 20))
        XCTAssertEqual(padded.width, 100)
        XCTAssertEqual(pixel(padded, 10, 20), [0, 255, 0, 255])
        XCTAssertEqual(pixel(padded, 49, 49), [0, 255, 0, 255])
        XCTAssertEqual(pixel(padded, 9, 20), [0, 0, 0, 0])
        XCTAssertEqual(pixel(padded, 50, 50), [0, 0, 0, 0])
    }

    // MARK: Proyecto guardado

    func testProjectFileKeepsBaseHistory() throws {
        var file = CollageProjectFile(name: "c", created: Date(timeIntervalSince1970: 0), modified: Date(timeIntervalSince1970: 0),
                                      baseFile: "base-b.png", baseSource: nil, extraPrompt: "", resolution: "2k",
                                      sendOriginals: true, layers: [],
                                      baseTitle: "Inpaint – Fondo",
                                      baseHistory: [.init(file: "base-a.png", title: "Fondo original", offsetX: 160, offsetY: 80)])
        let decoded = try CollageProjectFile.decode(file.encoded())
        XCTAssertEqual(decoded, file)
        XCTAssertEqual(decoded.baseHistory?.first?.offsetX, 160)
        // Los collages guardados antes no traen estos campos.
        file.baseTitle = nil
        file.baseHistory = nil
        let text = String(decoding: try file.encoded(), as: UTF8.self)
        XCTAssertFalse(text.contains("baseHistory"))
        XCTAssertNil(try CollageProjectFile.decode(Data(text.utf8)).baseHistory)
    }

    // MARK: Mantener el fondo

    func testKeepBackgroundMargins() {
        // 5 % del lado corto (1000 px → 50 px), un tercio de él fundido.
        let m = CollageKeepBackground.margins(width: 2000, height: 1000)
        XCTAssertEqual(m.grow + m.feather, 50)
        XCTAssertEqual(m.feather, 16)
        // En lienzos pequeños hay un mínimo.
        let small = CollageKeepBackground.margins(width: 100, height: 80)
        XCTAssertEqual(small.grow + small.feather, 12)
    }

    func testObjectMaskFillsTheQuads() {
        let quad = CollageQuad(rect: CGRect(x: 20, y: 10, width: 40, height: 30))
        let mask = CollageKeepBackground.objectMask(quads: [quad], width: 100, height: 50)
        XCTAssertEqual(mask.count, 5000)
        XCTAssertEqual(mask[25 * 100 + 40], 255, "dentro del objeto")
        XCTAssertEqual(mask[12 * 100 + 22], 255, "cerca de la esquina de arriba: la fila 0 es la de arriba")
        XCTAssertEqual(mask[45 * 100 + 40], 0, "debajo del objeto")
        XCTAssertEqual(mask[25 * 100 + 90], 0, "a la derecha")
        // Escalado a la mitad (la imagen que se envía es más pequeña).
        let half = CollageKeepBackground.objectMask(quads: [quad], width: 50, height: 25, scale: 0.5)
        XCTAssertEqual(half[12 * 50 + 20], 255)
        XCTAssertEqual(half[22 * 50 + 20], 0)
    }

    func testAlphaCoversTheMarginAndNotTheRest() {
        let quad = CollageQuad(rect: CGRect(x: 400, y: 300, width: 200, height: 200))
        let a = CollageKeepBackground.alpha(quads: [quad], width: 1000, height: 800)
        let m = CollageKeepBackground.margins(width: 1000, height: 800) // 40 px en total
        XCTAssertEqual(a[400 * 1000 + 500], 255, "centro del objeto")
        XCTAssertEqual(a[400 * 1000 + 600 + m.grow / 2], 255, "dentro del margen")
        XCTAssertEqual(a[400 * 1000 + 600 + m.grow + 2 * m.feather + 5], 0, "pasado el margen y su fundido")
        XCTAssertEqual(a[10 * 1000 + 10], 0, "lejos")
    }

    func testMaskPNGHasTheSentSize() throws {
        let quad = CollageQuad(rect: CGRect(x: 100, y: 100, width: 200, height: 100))
        let data = try XCTUnwrap(CollageKeepBackground.maskPNG(quads: [quad], collageWidth: 1000, sentWidth: 500, sentHeight: 400))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 500)
        XCTAssertEqual(image.height, 400)
        let gray = try XCTUnwrap(GrayMask(image))
        XCTAssertEqual(gray.bytes[75 * 500 + 100], 255, "el objeto, a la mitad de tamaño")
        XCTAssertEqual(gray.bytes[350 * 500 + 450], 0)
    }

    /// Fuera de los objetos y su margen queda el collage, píxel a píxel, aunque el modelo devuelva
    /// otro tamaño (o haya movido la cámara).
    func testPasteKeepsTheBackground() throws {
        let collage = solid(400, 200, r: 1, g: 0, b: 0)
        let generated = solid(800, 400, r: 0, g: 0, b: 1)
        let quad = CollageQuad(rect: CGRect(x: 150, y: 50, width: 100, height: 100))
        let result = try XCTUnwrap(CollageKeepBackground.paste(collage: collage, generated: generated, quads: [quad]))
        XCTAssertEqual(result.width, 400)
        XCTAssertEqual(result.height, 200)
        XCTAssertEqual(pixel(result, 200, 100), [0, 0, 255, 255], "el objeto: lo generado")
        XCTAssertEqual(pixel(result, 10, 10), [255, 0, 0, 255], "el fondo: el collage")
        XCTAssertEqual(pixel(result, 390, 190), [255, 0, 0, 255])
    }

    func testProjectFileKeepBackground() throws {
        var file = CollageProjectFile(name: "c", created: Date(timeIntervalSince1970: 0), modified: Date(timeIntervalSince1970: 0),
                                      baseFile: "base.png", baseSource: nil, extraPrompt: "", resolution: "2k",
                                      sendOriginals: true, layers: [], keepBackground: false)
        XCTAssertEqual(try CollageProjectFile.decode(file.encoded()).keepBackground, false)
        file.keepBackground = nil
        XCTAssertFalse(String(decoding: try file.encoded(), as: UTF8.self).contains("keepBackground"))
    }
}

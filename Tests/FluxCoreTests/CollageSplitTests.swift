import CoreGraphics
import ImageIO
import XCTest
@testable import FluxCore

/// «Separar en capas»: máscaras por objeto, geometría del recorte, base limpia y formato del proyecto.
final class CollageSplitTests: XCTestCase {
    // MARK: Ayudas

    /// Máscara de `width × height` con un rectángulo blanco.
    private func mask(width: Int, height: Int, white: CGRect) -> GrayMask {
        var bytes = [UInt8](repeating: 0, count: width * height)
        for y in Int(white.minY)..<Int(white.maxY) {
            for x in Int(white.minX)..<Int(white.maxX) { bytes[y * width + x] = 255 }
        }
        return GrayMask(width: width, height: height, bytes: bytes)!
    }

    private func solid(width: Int, height: Int, red: CGFloat, green: CGFloat, blue: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    /// Píxel RGBA (fila `y` contada desde arriba).
    private func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        data.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let i = (y * w + x) * 4
        return Array(data[i..<i + 4])
    }

    // MARK: Máscaras

    func testGrayMaskBoundsAreaAndContains() {
        let m = mask(width: 100, height: 80, white: CGRect(x: 20, y: 10, width: 30, height: 40))
        XCTAssertEqual(m.bounds(), CGRect(x: 20, y: 10, width: 30, height: 40))
        XCTAssertEqual(m.area, 30 * 40)
        XCTAssertTrue(m.contains(u: 0.35, v: 0.35))
        XCTAssertFalse(m.contains(u: 0.9, v: 0.9))
        XCTAssertFalse(m.contains(u: -0.1, v: 0.5), "fuera de la imagen")
        XCTAssertNil(mask(width: 10, height: 10, white: .zero).bounds(), "máscara vacía")
        XCTAssertNil(GrayMask(width: 4, height: 4, bytes: [1, 2, 3]), "tamaño que no cuadra")
    }

    func testGrayMaskUnionAndBinarize() throws {
        let a = mask(width: 50, height: 50, white: CGRect(x: 0, y: 0, width: 10, height: 10))
        let b = mask(width: 50, height: 50, white: CGRect(x: 30, y: 30, width: 10, height: 10))
        let both = try XCTUnwrap(a.union(b))
        XCTAssertEqual(both.area, 200)
        XCTAssertEqual(both.bounds(), CGRect(x: 0, y: 0, width: 40, height: 40))
        XCTAssertNil(a.union(mask(width: 20, height: 20, white: .zero)), "tamaños distintos")
        let soft = try XCTUnwrap(GrayMask(width: 2, height: 1, bytes: [100, 200]))
        XCTAssertEqual(soft.binarized.bytes, [0, 255])
    }

    /// Las filas van de arriba abajo también al pasar por CGImage y al recortar: de esto depende
    /// que cada capa salga del sitio correcto de la base.
    func testGrayMaskImageRoundTripAndCropUseTopLeftOrigin() throws {
        let m = mask(width: 60, height: 40, white: CGRect(x: 5, y: 2, width: 10, height: 6))
        let image = try XCTUnwrap(m.cgImage())
        XCTAssertEqual(GrayMask(image), m)
        // Recorte de la esquina superior izquierda: contiene el rectángulo blanco, desplazado.
        let crop = CGRect(x: 4, y: 1, width: 20, height: 10)
        let cropped = try XCTUnwrap(GrayMask(try XCTUnwrap(image.cropping(to: crop))))
        XCTAssertEqual(cropped.bounds(), CGRect(x: 1, y: 1, width: 10, height: 6))
        // Y la parte de abajo no contiene nada.
        let bottom = try XCTUnwrap(GrayMask(try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 20, width: 60, height: 20)))))
        XCTAssertNil(bottom.bounds())
    }

    func testGrayMaskScalesWhenDrawn() throws {
        let m = mask(width: 100, height: 100, white: CGRect(x: 0, y: 0, width: 50, height: 50))
        let small = try XCTUnwrap(GrayMask(try XCTUnwrap(m.cgImage()), width: 20, height: 20))
        XCTAssertTrue(small.contains(u: 0.2, v: 0.2), "arriba a la izquierda sigue siendo blanco")
        XCTAssertFalse(small.contains(u: 0.8, v: 0.8))
        XCTAssertEqual(Double(small.area), 100, accuracy: 25)
        let fitted = GrayMask.fittedSize(width: 3072, height: 2048, maxSide: 768)
        XCTAssertEqual(fitted.width, 768)
        XCTAssertEqual(fitted.height, 512)
        XCTAssertEqual(GrayMask.fittedSize(width: 300, height: 200, maxSide: 768).width, 300, "nunca amplía")
    }

    /// El objeto pintado a mano (pincel o polígono) da la misma máscara que usa Borrar, sin girar.
    func testPaintedObjectMaskMatchesRenderer() throws {
        let square = MaskStroke(points: [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.4, y: 0.1),
                                         CGPoint(x: 0.4, y: 0.3), CGPoint(x: 0.1, y: 0.3)],
                                radius: 0, erases: false, isPolygon: true)
        let image = try XCTUnwrap(MaskRenderer.cgImage(strokes: [square], inverted: false, width: 200, height: 100))
        let painted = try XCTUnwrap(GrayMask(image))
        XCTAssertEqual(painted.bytes.map { $0 >= 128 ? UInt8(255) : 0 },
                       MaskRenderer.renderBitmap(strokes: [square], inverted: false, width: 200, height: 100))
        let bounds = try XCTUnwrap(painted.bounds(threshold: 127))
        XCTAssertEqual(bounds.minX, 20, accuracy: 1)
        XCTAssertEqual(bounds.minY, 10, accuracy: 1)
        XCTAssertEqual(bounds.maxX, 80, accuracy: 1)
        XCTAssertEqual(bounds.maxY, 30, accuracy: 1)
    }

    // MARK: Qué objeto hay bajo el puntero

    func testHitIndexPrefersSmallestObject() {
        let table = mask(width: 100, height: 100, white: CGRect(x: 10, y: 40, width: 80, height: 50))
        let lamp = mask(width: 100, height: 100, white: CGRect(x: 40, y: 45, width: 10, height: 20))
        let masks = [table, lamp]
        XCTAssertEqual(CollageSplit.hitIndex(u: 0.45, v: 0.5, masks: masks), 1, "la lámpara, encima de la mesa")
        XCTAssertEqual(CollageSplit.hitIndex(u: 0.2, v: 0.8, masks: masks), 0, "solo la mesa")
        XCTAssertNil(CollageSplit.hitIndex(u: 0.5, v: 0.1, masks: masks), "fondo")
        XCTAssertEqual(CollageSplit.hitIndex(u: 0.45, v: 0.5, masks: masks, areas: [4000, 200]), 1)
        XCTAssertNil(CollageSplit.hitIndex(u: 0.5, v: 0.5, masks: []))
    }

    // MARK: Geometría del recorte

    func testCropRectAddsMarginAndStaysInsideImage() throws {
        // Objeto de 200 × 100 lejos de los bordes: margen del 5 % del lado largo (10 px).
        let inner = try XCTUnwrap(CollageSplit.cropRect(bounds: CGRect(x: 300, y: 400, width: 200, height: 100),
                                                        imageWidth: 2000, imageHeight: 1500))
        XCTAssertEqual(inner, CGRect(x: 290, y: 390, width: 220, height: 120))
        // Pegado a la esquina: se recorta contra la imagen.
        let corner = try XCTUnwrap(CollageSplit.cropRect(bounds: CGRect(x: 0, y: 0, width: 200, height: 100),
                                                         imageWidth: 2000, imageHeight: 1500))
        XCTAssertEqual(corner, CGRect(x: 0, y: 0, width: 210, height: 110))
        let far = try XCTUnwrap(CollageSplit.cropRect(bounds: CGRect(x: 1900, y: 1450, width: 100, height: 50),
                                                      imageWidth: 2000, imageHeight: 1500))
        XCTAssertEqual(far.maxX, 2000)
        XCTAssertEqual(far.maxY, 1500)
        // Objeto pequeño: margen mínimo de 8 px.
        let tiny = try XCTUnwrap(CollageSplit.cropRect(bounds: CGRect(x: 100, y: 100, width: 20, height: 20),
                                                       imageWidth: 500, imageHeight: 500))
        XCTAssertEqual(tiny, CGRect(x: 92, y: 92, width: 36, height: 36))
        XCTAssertNil(CollageSplit.cropRect(bounds: .zero, imageWidth: 500, imageHeight: 500))
    }

    func testCropRectIsIntegral() throws {
        let rect = try XCTUnwrap(CollageSplit.cropRect(bounds: CGRect(x: 10.4, y: 20.6, width: 33.3, height: 12.2),
                                                       imageWidth: 400, imageHeight: 300, marginFraction: 0, minMargin: 0.5))
        XCTAssertEqual(rect.minX, rect.minX.rounded())
        XCTAssertEqual(rect.width, rect.width.rounded())
        XCTAssertLessThanOrEqual(rect.minX, 10.4 - 0.5)
        XCTAssertGreaterThanOrEqual(rect.maxX, 10.4 + 33.3 + 0.5)
    }

    /// La capa se coloca con el rectángulo del recorte como cuadrilátero: cada píxel suyo cae
    /// exactamente sobre el píxel de la base del que salió.
    func testSplitLayerStaysExactlyInPlace() throws {
        let rect = try XCTUnwrap(CollageSplit.cropRect(bounds: CGRect(x: 640, y: 380, width: 300, height: 420),
                                                       imageWidth: 3072, imageHeight: 2048))
        let quad = CollageQuad(rect: rect)
        let h = quad.homography
        XCTAssertEqual(h.g, 0)
        XCTAssertEqual(h.h, 0)
        let points: [(CGFloat, CGFloat)] = [(0, 0), (17, 250), (rect.width, rect.height)]
        for (px, py) in points {
            // Píxel (px, py) de la capa → punto del lienzo.
            let onCanvas = h.apply(u: px / rect.width, v: py / rect.height)
            XCTAssertEqual(onCanvas.x, rect.minX + px, accuracy: 1e-9)
            XCTAssertEqual(onCanvas.y, rect.minY + py, accuracy: 1e-9)
        }
        XCTAssertEqual(quad.boundingBox, rect)
    }

    // MARK: Limpiar la base

    func testUnionOfMaskImagesAtBaseSize() throws {
        let a = try XCTUnwrap(mask(width: 80, height: 60, white: CGRect(x: 0, y: 0, width: 20, height: 20)).cgImage())
        // Otra resolución (p. ej. una máscara reducida): se lleva al tamaño de la base.
        let b = try XCTUnwrap(mask(width: 40, height: 30, white: CGRect(x: 30, y: 20, width: 10, height: 10)).cgImage())
        let union = try XCTUnwrap(CollageSplit.union([a, b], width: 80, height: 60))
        XCTAssertEqual(union.width, 80)
        XCTAssertTrue(union.contains(u: 0.1, v: 0.1))
        XCTAssertTrue(union.contains(u: 0.9, v: 0.85))
        XCTAssertFalse(union.contains(u: 0.9, v: 0.1))
        XCTAssertNil(CollageSplit.union([], width: 80, height: 60))
    }

    func testEraseMaskIsBinaryPNGAtSentSize() throws {
        let union = mask(width: 300, height: 200, white: CGRect(x: 100, y: 50, width: 60, height: 40))
        let data = try XCTUnwrap(CollageSplit.eraseMaskPNG(union: union, width: 150, height: 100))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png")
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 150)
        XCTAssertEqual(image.height, 100)
        let decoded = try XCTUnwrap(GrayMask(image))
        XCTAssertTrue(decoded.bytes.allSatisfy { $0 == 0 || $0 == 255 })
        XCTAssertTrue(decoded.contains(u: 0.43, v: 0.35), "blanco = borrar, en el mismo sitio")
        XCTAssertFalse(decoded.contains(u: 0.1, v: 0.9))
        // Al mismo tamaño no se reescala.
        let same = try XCTUnwrap(CollageSplit.eraseMaskPNG(union: union, width: 300, height: 200))
        let sameImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithData(same as CFData, nil)), 0, nil))
        XCTAssertEqual(GrayMask(sameImage), union)
    }

    func testPasteGrowCoversTheDilatedArea() {
        // Base de 3072 enviada a 2560: los 16 px de Borrar son ~19,2 px de la base.
        XCTAssertEqual(CollageSplit.pasteGrow(dilate: 16, baseWidth: 3072, sentWidth: 2560), 22)
        XCTAssertEqual(CollageSplit.pasteGrow(dilate: 16, baseWidth: 1000, sentWidth: 1000), 18)
    }

    /// Fuera de la zona de los objetos la base queda idéntica, aunque Borrar devuelva otra resolución.
    func testCleanBaseOnlyChangesTheObjectArea() throws {
        let original = solid(width: 80, height: 80, red: 1, green: 0, blue: 0)
        let erased = solid(width: 40, height: 40, red: 0, green: 0, blue: 1)
        let object = mask(width: 80, height: 80, white: CGRect(x: 30, y: 30, width: 20, height: 20))
        let clean = try XCTUnwrap(CollageSplit.cleanBase(original: original, erased: erased, mask: object, grow: 2, feather: 4))
        XCTAssertEqual(clean.width, 80)
        XCTAssertEqual(clean.height, 80)
        XCTAssertEqual(pixel(clean, x: 40, y: 40), [0, 0, 255, 255], "el hueco viene de Borrar")
        XCTAssertEqual(pixel(clean, x: 31, y: 31), [0, 0, 255, 255])
        XCTAssertEqual(pixel(clean, x: 2, y: 2), [255, 0, 0, 255], "lejos del objeto, la base original")
        XCTAssertEqual(pixel(clean, x: 77, y: 40), [255, 0, 0, 255])
        // La máscara tiene que ser del tamaño de la base.
        XCTAssertNil(CollageSplit.cleanBase(original: original, erased: erased,
                                            mask: mask(width: 40, height: 40, white: .zero), grow: 2, feather: 4))
    }

    func testCleanBaseRequestEncoding() throws {
        let request = EraseRequest(image: "i", mask: "m", dilatePixels: CollageSplit.eraseDilate,
                                   safetyTolerance: 2, outputFormat: .png)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(object["dilate_pixels"] as? Int, 16)
        XCTAssertEqual(object["output_format"] as? String, "png")
        XCTAssertEqual(object["image"] as? String, "i")
        XCTAssertEqual(object["mask"] as? String, "m")
        XCTAssertNil(object["seed"])
    }

    // MARK: Proyecto guardado

    func testBaseFileNameChangesWithTheImage() {
        let a = CollageProjectFile.baseFileName(token: "1a2b3c4d")
        XCTAssertEqual(a, "base-1a2b3c4d.png")
        XCTAssertNotEqual(a, CollageProjectFile.baseFileName(token: "ffffffff"))
        XCTAssertNotEqual(a, CollageProjectFile.legacyBaseFile)
        XCTAssertTrue(a.hasSuffix(".png"), "el guardado solo limpia los .png que sobran")
    }

    func testProjectFileKeepsSplitLayerFields() throws {
        let quad = CollageQuad(rect: CGRect(x: 290, y: 390, width: 220, height: 120))
        let layer = CollageProjectFile.Layer(
            id: UUID(), source: "/tmp/salon.jpg", imageFile: "capa-1.png", maskFile: "goma-1.png",
            corners: quad.cornerArrays, opacity: 1, visible: true, cutOut: true,
            autoMaskFile: "auto-1.png", maskEdge: 0, maskFeather: 1, title: "Objeto 1", fromBase: true
        )
        let file = CollageProjectFile(
            name: "Salón", created: Date(timeIntervalSince1970: 1_790_000_000),
            modified: Date(timeIntervalSince1970: 1_790_000_600),
            baseFile: CollageProjectFile.baseFileName(token: "1a2b3c4d"), baseSource: "/tmp/salon.jpg",
            extraPrompt: "", resolution: "2k", sendOriginals: true, layers: [layer]
        )
        let decoded = try CollageProjectFile.decode(try file.encoded())
        XCTAssertEqual(decoded, file)
        XCTAssertEqual(decoded.baseFile, "base-1a2b3c4d.png")
        XCTAssertEqual(decoded.layers.first?.title, "Objeto 1")
        XCTAssertEqual(decoded.layers.first?.fromBase, true)
        XCTAssertEqual(decoded.layers.first?.quad, quad)
    }

    /// Un collage guardado con una versión anterior (base «base.png», capas sin los campos nuevos)
    /// se sigue abriendo.
    func testOldProjectFileStillDecodes() throws {
        let json = """
        {
          "version": 1,
          "name": "Librería salón",
          "created": "2026-09-22T10:00:00Z",
          "modified": "2026-09-22T10:10:00Z",
          "baseFile": "base.png",
          "baseSource": "/Users/yo/Pictures/salon.jpg",
          "extraPrompt": "luz de tarde",
          "resolution": "2k",
          "sendOriginals": true,
          "layers": [
            {
              "id": "6F9619FF-8B86-D011-B42D-00C04FC964FF",
              "source": "/Users/yo/Pictures/cuenco.png",
              "imageFile": "capa-6F9619FF-ab12cd34.png",
              "corners": [[100, 100], [300, 100], [300, 200], [100, 200]],
              "opacity": 0.8,
              "visible": true,
              "cutOut": false
            }
          ]
        }
        """
        let file = try CollageProjectFile.decode(Data(json.utf8))
        XCTAssertEqual(file.baseFile, CollageProjectFile.legacyBaseFile)
        XCTAssertEqual(file.layers.count, 1)
        let layer = try XCTUnwrap(file.layers.first)
        XCTAssertNil(layer.title)
        XCTAssertNil(layer.fromBase)
        XCTAssertNil(layer.maskFile)
        XCTAssertNil(layer.autoMaskFile)
        XCTAssertEqual(layer.quad, CollageQuad(rect: CGRect(x: 100, y: 100, width: 200, height: 100)))
        // Y al volver a guardarlo no aparecen campos nuevos con valores inventados.
        let again = try CollageProjectFile.decode(try file.encoded())
        XCTAssertEqual(again, file)
    }
}

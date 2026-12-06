import CoreGraphics
import XCTest
@testable import FluxCore

/// Nombres de capas, ajuste de la caja de las capas de Layerize y solape de máscaras.
final class CollageNamingTests: XCTestCase {
    func testUniqueTitleNumbersRepeats() {
        XCTAssertEqual(CollageNaming.unique("Coffee table", existing: []), "Coffee table")
        XCTAssertEqual(CollageNaming.unique("Coffee table", existing: ["Coffee table"]), "Coffee table 2")
        XCTAssertEqual(CollageNaming.unique("Coffee table", existing: ["coffee TABLE", "Coffee table 2"]), "Coffee table 3")
        XCTAssertEqual(CollageNaming.unique("Fondo sin objetos", existing: ["Fondo original"]), "Fondo sin objetos")
    }

    func testFriendlyNameHidesGeneratedFileNames() {
        XCTAssertNil(CollageNaming.friendlyName(fileName: "flux3-klein_143523_7edcc6d2_1.jpg"))
        XCTAssertNil(CollageNaming.friendlyName(fileName: "collage-inpaint_125013_9ab254a2_1.png"))
        XCTAssertNil(CollageNaming.friendlyName(fileName: "IMG_4821.HEIC"))
        XCTAssertNil(CollageNaming.friendlyName(fileName: "3F2504E0-4F89-11D3-9A0C-0305E82C3301.png"))
        XCTAssertEqual(CollageNaming.friendlyName(fileName: "butaca roja.png"), "butaca roja")
        XCTAssertEqual(CollageNaming.friendlyName(fileName: "lámpara.webp"), "lámpara")
    }

    func testFriendlyNameShortensLongNames() {
        let long = String(repeating: "m", count: 60) + ".png"
        XCTAssertEqual(CollageNaming.friendlyName(fileName: long)?.count, 40)
    }

    func testFittedCropsToContentAndKeepsItInPlace() throws {
        // Imagen de 1000×1000 colocada a mitad de escala en (100, 50); el objeto ocupa 200×100 en (400, 300).
        let fitted = try XCTUnwrap(LayerSeparation.fitted(
            content: CGRect(x: 400, y: 300, width: 200, height: 100), imageWidth: 1000, imageHeight: 1000,
            rect: CGRect(x: 100, y: 50, width: 500, height: 500), margin: 0
        ))
        XCTAssertEqual(fitted.crop, CGRect(x: 400, y: 300, width: 200, height: 100))
        XCTAssertEqual(fitted.rect, CGRect(x: 300, y: 200, width: 100, height: 50))
    }

    func testFittedAddsMarginInsideTheImage() throws {
        let fitted = try XCTUnwrap(LayerSeparation.fitted(
            content: CGRect(x: 0, y: 0, width: 100, height: 100), imageWidth: 1000, imageHeight: 1000,
            rect: CGRect(x: 0, y: 0, width: 1000, height: 1000), margin: 0.1
        ))
        // 10 px de margen, sin salirse por arriba ni por la izquierda.
        XCTAssertEqual(fitted.crop, CGRect(x: 0, y: 0, width: 110, height: 110))
    }

    func testFittedLeavesLayersThatAlreadyFill() {
        XCTAssertNil(LayerSeparation.fitted(content: CGRect(x: 10, y: 10, width: 980, height: 980),
                                            imageWidth: 1000, imageHeight: 1000,
                                            rect: CGRect(x: 0, y: 0, width: 1000, height: 1000)))
        XCTAssertNil(LayerSeparation.fitted(content: .zero, imageWidth: 1000, imageHeight: 1000,
                                            rect: CGRect(x: 0, y: 0, width: 1000, height: 1000)))
    }

    func testMaskOverlapCountsSharedPixels() throws {
        func mask(_ white: Range<Int>) -> GrayMask {
            var bytes = [UInt8](repeating: 0, count: 100)
            for i in white { bytes[i] = 255 }
            return GrayMask(width: 10, height: 10, bytes: bytes)!
        }
        XCTAssertEqual(mask(0..<30).overlap(with: mask(20..<50)), 10)
        XCTAssertEqual(mask(0..<10).overlap(with: mask(50..<60)), 0)
        let other = try XCTUnwrap(GrayMask(width: 5, height: 5, bytes: [UInt8](repeating: 255, count: 25)))
        XCTAssertEqual(mask(0..<30).overlap(with: other), 0)
    }

    func testExpandCostHasTheObservedMinimum() throws {
        // 1376×736 ampliado a 1616×736 (1,19 MP): BFL cobró 20 créditos, no 12.
        let small = try XCTUnwrap(CollageExpand.plan(baseSize: CGSize(width: 1376, height: 736),
                                                     insets: CollageExpand.Insets(right: 240),
                                                     sentSize: CGSize(width: 1376, height: 736)))
        XCTAssertEqual(small.cost, 0.20, accuracy: 1e-9)
    }

    func testUniqueContinuesExistingNumber() {
        XCTAssertEqual(CollageNaming.unique("Imagen 2", existing: ["Imagen", "Imagen 2"]), "Imagen 3")
        XCTAssertEqual(CollageNaming.unique("Imagen 2", existing: ["Imagen 2", "Imagen 3"]), "Imagen 4")
        XCTAssertEqual(CollageNaming.unique("Silla 1", existing: ["Silla 1"]), "Silla 1 2")
        XCTAssertEqual(CollageNaming.unique("2", existing: ["2"]), "2 2")
    }
}

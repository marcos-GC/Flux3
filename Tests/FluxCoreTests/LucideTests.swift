import CoreGraphics
import XCTest
@testable import FluxCore

final class LucideTests: XCTestCase {
    func testEverySymbolHasAPath() {
        for (symbol, lucide) in LucideData.symbols {
            XCTAssertNotNil(LucideData.paths[lucide.name], "\(symbol) → \(lucide.name) sin trazado")
            XCTAssertNotNil(LucidePath.path(forSymbol: symbol), "\(symbol) no se puede dibujar")
        }
    }

    func testPathsStayInsideTheGrid() {
        for name in LucideData.paths.keys {
            guard let path = LucidePath.path(named: name) else { return XCTFail("\(name) vacío") }
            let box = path.boundingBoxOfPath
            XCTAssertGreaterThan(box.width + box.height, 2, name)
            XCTAssertTrue(box.minX >= -0.5 && box.minY >= -0.5 && box.maxX <= 24.5 && box.maxY <= 24.5,
                          "\(name) se sale de la rejilla: \(box)")
        }
    }

    func testParsesNegativeNumbersAndCurves() {
        let path = CGMutablePath()
        LucidePath.add("M2 2L-1 3C1 1 2 2 3 3Q4 4 5 5Z", to: path)
        XCTAssertEqual(path.boundingBoxOfPath.minX, -1, accuracy: 0.001)
        XCTAssertEqual(path.boundingBoxOfPath.maxX, 5, accuracy: 0.001)
    }

    func testUnknownSymbolFallsBack() {
        XCTAssertNil(LucidePath.path(forSymbol: "no.existe"))
    }
}

import CoreGraphics
import XCTest
@testable import FluxCore

final class CollageLassoTests: XCTestCase {
    private let square = [CGPoint(x: 20, y: 20), CGPoint(x: 60, y: 20), CGPoint(x: 60, y: 60), CGPoint(x: 20, y: 60)]

    private func value(_ image: CGImage, _ x: Int, _ y: Int) throws -> UInt8 {
        let mask = try XCTUnwrap(GrayMask(image))
        return mask.bytes[y * mask.width + x]
    }

    func testEraseInside() throws {
        let mask = try XCTUnwrap(LayerLasso.apply(mask: nil, polygon: square, width: 100, height: 80, visible: false, area: .inside))
        XCTAssertEqual(mask.width, 100)
        XCTAssertEqual(try value(mask, 40, 40), 0, "dentro: borrado")
        XCTAssertEqual(try value(mask, 80, 40), 255, "fuera: se ve")
        XCTAssertEqual(try value(mask, 40, 70), 255, "debajo (la y va hacia abajo)")
    }

    func testEraseOutsideKeepsOnlyTheLasso() throws {
        let mask = try XCTUnwrap(LayerLasso.apply(mask: nil, polygon: square, width: 100, height: 80, visible: false, area: .outside))
        XCTAssertEqual(try value(mask, 40, 40), 255)
        XCTAssertEqual(try value(mask, 80, 40), 0)
        XCTAssertEqual(try value(mask, 0, 0), 0)
        XCTAssertEqual(try value(mask, 99, 79), 0)
    }

    func testRestoreInsideOverAnExistingMask() throws {
        let erased = try XCTUnwrap(LayerLasso.apply(mask: nil, polygon: square, width: 100, height: 80, visible: false, area: .outside))
        let small = [CGPoint(x: 70, y: 10), CGPoint(x: 90, y: 10), CGPoint(x: 90, y: 30), CGPoint(x: 70, y: 30)]
        let restored = try XCTUnwrap(LayerLasso.apply(mask: erased, polygon: small, width: 100, height: 80, visible: true, area: .inside))
        XCTAssertEqual(try value(restored, 80, 20), 255, "recuperado")
        XCTAssertEqual(try value(restored, 40, 40), 255, "lo que ya se veía")
        XCTAssertEqual(try value(restored, 5, 70), 0, "lo borrado antes sigue borrado")
    }

    func testPolygonMayLeaveTheImage() throws {
        let big = [CGPoint(x: -50, y: -50), CGPoint(x: 50, y: -50), CGPoint(x: 50, y: 200), CGPoint(x: -50, y: 200)]
        let mask = try XCTUnwrap(LayerLasso.apply(mask: nil, polygon: big, width: 100, height: 80, visible: false, area: .inside))
        XCTAssertEqual(try value(mask, 10, 40), 0)
        XCTAssertEqual(try value(mask, 90, 40), 255)
    }

    func testNeedsThreePoints() {
        XCTAssertNil(LayerLasso.apply(mask: nil, polygon: Array(square.prefix(2)), width: 100, height: 80, visible: false, area: .inside))
    }

    func testSnapToStraightSides() {
        let last = CGPoint(x: 100, y: 100)
        let h = LayerLasso.snapped(CGPoint(x: 200, y: 108), from: last)
        XCTAssertEqual(h.y, 100, accuracy: 0.001, "casi horizontal → horizontal")
        XCTAssertEqual(h.x, 200, accuracy: 0.001)
        let v = LayerLasso.snapped(CGPoint(x: 95, y: 20), from: last)
        XCTAssertEqual(v.x, 100, accuracy: 0.001, "casi vertical → vertical")
        let d = LayerLasso.snapped(CGPoint(x: 150, y: 155), from: last)
        XCTAssertEqual(d.x - last.x, d.y - last.y, accuracy: 0.001, "45°")
    }
}

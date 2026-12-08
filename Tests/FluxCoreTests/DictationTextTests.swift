import XCTest
@testable import FluxCore

final class DictationTextTests: XCTestCase {
    func testMergeAddsASpaceOnlyWhenNeeded() {
        XCTAssertEqual(DictationText.merge(base: "", spoken: " Un salón nórdico "), "Un salón nórdico")
        XCTAssertEqual(DictationText.merge(base: "Luz de tarde.", spoken: "Más ordenado"), "Luz de tarde. Más ordenado")
        XCTAssertEqual(DictationText.merge(base: "Luz de tarde.\n", spoken: "Más ordenado"), "Luz de tarde.\nMás ordenado")
    }

    func testNothingSaidKeepsTheText() {
        XCTAssertEqual(DictationText.merge(base: "Hola ", spoken: "  "), "Hola ")
    }
}

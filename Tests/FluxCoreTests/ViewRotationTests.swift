import XCTest
@testable import FluxCore

final class ViewRotationTests: XCTestCase {
    func testRequestEncodesFalFieldNames() throws {
        let request = MultipleAnglesRequest(imageURL: "data:image/png;base64,AAAA", side: .frontLeft, height: .elevated)
        let data = try JSONEncoder().encode(request)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["image_urls"] as? [String], ["data:image/png;base64,AAAA"])
        XCTAssertEqual(json["horizontal_angle"] as? Double, 315)
        XCTAssertEqual(json["vertical_angle"] as? Double, 30)
        XCTAssertEqual(json["zoom"] as? Double, 5)
        XCTAssertEqual(json["num_images"] as? Int, 1)
        XCTAssertEqual(json["output_format"] as? String, "png")
    }

    func testAnglesStayInsideFalRanges() {
        for side in ViewRotation.Side.allCases { XCTAssertTrue((0..<360).contains(side.degrees)) }
        for height in ViewRotation.Height.allCases { XCTAssertTrue((-30...90).contains(height.degrees)) }
        XCTAssertEqual(ViewRotation.Side.allCases.count, 8)
    }

    func testCostIsPerMegapixel() {
        XCTAssertEqual(ViewRotation.cost(width: 1000, height: 1000), 0.035, accuracy: 0.0001)
        XCTAssertEqual(ViewRotation.cost(width: 2000, height: 1000), 0.07, accuracy: 0.0001)
        XCTAssertGreaterThan(ViewRotation.cost(width: 0, height: 0), 0)
    }

    func testResponseDecodesImages() throws {
        let json = #"{"images":[{"url":"https://example.com/a.png","content_type":"image/png","width":1024,"height":1024}],"seed":1,"prompt":"x"}"#
        let response = try JSONDecoder().decode(MultipleAnglesResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.images.first?.url, "https://example.com/a.png")
    }

    func testExactVerticalAngleIsRoundedAndClamped() throws {
        func vertical(_ degrees: Double) throws -> Double? {
            let data = try JSONEncoder().encode(MultipleAnglesRequest(imageURL: "x", side: .front, verticalDegrees: degrees))
            return (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["vertical_angle"] as? Double
        }
        XCTAssertEqual(try vertical(23.4), 23)
        XCTAssertEqual(try vertical(-45), -30)
        XCTAssertEqual(try vertical(120), 90)
    }
}

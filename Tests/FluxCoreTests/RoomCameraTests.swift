import XCTest
@testable import FluxCore

final class RoomCameraTests: XCTestCase {
    /// Puntos de un suelo visto por una cámara a `height` metros que mira `pitch` grados hacia abajo.
    private func floorPoints(height: Double, pitch: Double, noise: Double = 0) -> [SIMD3<Float>] {
        let p = pitch * .pi / 180
        var points: [SIMD3<Float>] = []
        var random = SplitMix64(seed: 3)
        for i in 0..<60 {
            for j in 0..<60 {
                // Mundo: x derecha, Y arriba, Z delante; cámara en (0, height, 0).
                let wx = -3 + 6 * Double(i) / 59, wz = 1 + 7 * Double(j) / 59
                let jitter = noise * (Double(random.next() % 1000) / 500 - 1)
                let wy = jitter - height
                // A coordenadas de cámara (y abajo, z delante) con cabeceo hacia abajo.
                let y = -(wy * cos(p) + wz * sin(p)) , z = -wy * sin(p) + wz * cos(p)
                points.append(SIMD3(Float(wx), Float(y), Float(z)))
            }
        }
        // Una pared al fondo, que no debe confundirse con el suelo.
        for i in 0..<40 { for j in 0..<20 {
            let wx = -3 + 6 * Double(i) / 39, wy = -height + 2.5 * Double(j) / 19, wz = 8.0
            points.append(SIMD3(Float(wx), Float(-(wy * cos(p) + wz * sin(p))), Float(-wy * sin(p) + wz * cos(p))))
        } }
        return points
    }

    func testFitRecoversHeightAndPitch() throws {
        let camera = try XCTUnwrap(RoomCamera.fit(points: floorPoints(height: 1.4, pitch: 10, noise: 0.004),
                                                  focalX: 0.63, focalY: 1.38, imageWidth: 1616, imageHeight: 736))
        XCTAssertEqual(camera.cameraHeight, 1.4, accuracy: 0.02)
        XCTAssertEqual(camera.pitchDown, 10, accuracy: 0.5)
        XCTAssertEqual(camera.fieldOfView, 76.9, accuracy: 0.5)
    }

    func testHorizonAndElevation() throws {
        let camera = try XCTUnwrap(RoomCamera.fit(points: floorPoints(height: 1.4, pitch: 10),
                                                  focalX: 0.63, focalY: 1.38, imageWidth: 1616, imageHeight: 736))
        let horizon = try XCTUnwrap(camera.horizonY(atX: 808))
        XCTAssertEqual(horizon, 368 - 1.38 * 736 * tan(10 * Double.pi / 180), accuracy: 2)
        // Por encima del horizonte no hay suelo.
        XCTAssertNil(camera.viewElevation(at: CGPoint(x: 808, y: horizon - 20)))
        // Cuanto más abajo en la foto, más cerca y más desde arriba.
        let near = try XCTUnwrap(camera.viewElevation(at: CGPoint(x: 808, y: 700)))
        let far = try XCTUnwrap(camera.viewElevation(at: CGPoint(x: 808, y: 420)))
        XCTAssertGreaterThan(near, far)
        let nearDistance = try XCTUnwrap(camera.distance(at: CGPoint(x: 808, y: 700)))
        XCTAssertEqual(asin(1.4 / nearDistance) * 180 / .pi, near, accuracy: 0.2)
        let nearScale = try XCTUnwrap(camera.pixelsPerMeter(at: CGPoint(x: 808, y: 700)))
        let farScale = try XCTUnwrap(camera.pixelsPerMeter(at: CGPoint(x: 808, y: 420)))
        XCTAssertGreaterThan(nearScale, farScale)
        XCTAssertFalse(camera.floorGrid().isEmpty)
    }

    func testFitFailsWithoutFloor() {
        // Solo una pared de frente.
        var wall: [SIMD3<Float>] = []
        for i in 0..<50 { for j in 0..<50 { wall.append(SIMD3(Float(i) / 10 - 2.5, Float(j) / 10 - 2.5, 4)) } }
        XCTAssertNil(RoomCamera.fit(points: wall, focalX: 0.8, focalY: 0.8, imageWidth: 1000, imageHeight: 1000))
    }

    func testPLYReaderFlipsGLTFConvention() throws {
        var data = Data("ply\nformat binary_little_endian 1.0\nelement vertex 2\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nelement face 0\nproperty list uchar int vertex_indices\nend_header\n".utf8)
        for values in [[Float(1), 2, -3], [Float(-1), -0.5, -4]] {
            for value in values { withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) } }
            data.append(255)
        }
        let points = try PLYPointCloud.positions(from: data)
        XCTAssertEqual(points, [SIMD3(1, -2, 3), SIMD3(-1, 0.5, 4)])
        XCTAssertThrowsError(try PLYPointCloud.positions(from: Data("hola".utf8)))
        XCTAssertThrowsError(try PLYPointCloud.positions(from: data.dropLast(3)))
    }

    func testNearestHeightAndResponse() throws {
        XCTAssertEqual(ViewRotation.Height.nearest(toElevation: 23), .elevated)
        XCTAssertEqual(ViewRotation.Height.nearest(toElevation: 12), .eyeLevel)
        XCTAssertEqual(ViewRotation.Height.nearest(toElevation: 50), .high)
        let json = #"{"point_cloud":{"url":"https://example.com/p.ply"},"fov_x":76.78,"fov_y":39.68,"intrinsics":[[0.63,0,0.5],[0,1.38,0.5],[0,0,1]]}"#
        let response = try JSONDecoder().decode(MoGeResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.focalX, 0.63)
        XCTAssertEqual(response.focalY, 1.38)
        XCTAssertEqual(response.pointCloud?.url, "https://example.com/p.ply")
        XCTAssertEqual(RoomReading.cost(width: 1000, height: 1000), 0.015, accuracy: 0.0001)
    }

    func testFloorMaskKeepsFloorAndSkipsWall() throws {
        let sparse = floorPoints(height: 1.4, pitch: 10)
        let camera = try XCTUnwrap(RoomCamera.fit(points: sparse, focalX: 0.63, focalY: 1.38, imageWidth: 1616, imageHeight: 736))
        // Como las nubes reales (un punto por píxel): el suelo visto en cada píxel de la mitad baja,
        // más una pared de frente arriba.
        var points: [SIMD3<Float>] = []
        for x in stride(from: 0, to: 1616, by: 4) {
            for y in stride(from: 0, to: 736, by: 4) {
                if let g = camera.ground(at: CGPoint(x: x, y: y)), g.z < 30 {
                    points.append(SIMD3(Float(g.x), Float(g.y), Float(g.z)))
                } else {
                    let ray = SIMD3(Float((Double(x) - 808) / camera.fx), Float((Double(y) - 368) / camera.fy), 1)
                    points.append(ray * 6)
                }
            }
        }
        let mask = camera.floorMask(points: points, columns: 200)
        XCTAssertGreaterThan(mask.coverage, 0.05)
        // Abajo en el centro hay suelo; arriba (la pared del fondo) no.
        XCTAssertTrue(mask.isFloor(x: 808, y: 680, imageWidth: 1616, imageHeight: 736))
        XCTAssertFalse(mask.isFloor(x: 808, y: 60, imageWidth: 1616, imageHeight: 736))
        XCTAssertFalse(mask.isFloor(x: -5, y: 680, imageWidth: 1616, imageHeight: 736))
    }

    func testNearFloorAndCalibration() throws {
        let mask = RoomFloorMask(width: 10, height: 10, values: (0..<100).map { $0 >= 80 ? 255 : 0 })
        XCTAssertTrue(mask.isNearFloor(x: 50, y: 95, imageWidth: 100, imageHeight: 100))
        XCTAssertTrue(mask.isNearFloor(x: 50, y: 65, imageWidth: 100, imageHeight: 100, radius: 2))
        XCTAssertFalse(mask.isNearFloor(x: 50, y: 30, imageWidth: 100, imageHeight: 100, radius: 2))
        XCTAssertFalse(mask.isNearFloor(x: -3, y: 95, imageWidth: 100, imageHeight: 100))
        let camera = try XCTUnwrap(RoomCamera.fit(points: floorPoints(height: 1.4, pitch: 10),
                                                  focalX: 0.63, focalY: 1.38, imageWidth: 1616, imageHeight: 736))
        let taller = camera.withHeight(2.8)
        let p = CGPoint(x: 808, y: 650)
        // El doble de altura: el doble de distancia y la mitad de píxeles por metro; el ángulo no cambia.
        XCTAssertEqual(try XCTUnwrap(taller.distance(at: p)) / camera.distance(at: p)!, 2, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(taller.pixelsPerMeter(at: p)) * 2, camera.pixelsPerMeter(at: p)!, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(taller.viewElevation(at: p)), camera.viewElevation(at: p)!, accuracy: 0.01)
        XCTAssertEqual(camera.withHeight(0).cameraHeight, 0.2)
    }
}

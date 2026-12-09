import XCTest
@testable import FluxCore

final class ResultGroupingTests: XCTestCase {
    private func item(_ name: String, model: String = "FLUX 3 Image", prompt: String, source: String? = nil) -> StoredResult {
        var record = GenerationRecord(
            taskID: name, endpoint: BFLEndpoint.flux3Image.path, model: model,
            prompt: prompt, sentPrompt: prompt, parameters: .object([:]), region: "eu"
        )
        record.sourceFile = source
        return StoredResult(record: record,
                            fileURL: URL(fileURLWithPath: "/tmp/\(name).jpg"),
                            metadataURL: URL(fileURLWithPath: "/tmp/\(name).json"))
    }

    func testSamePromptAndToolStackTogether() {
        let stacks = ResultGrouping.stacks([
            item("a", prompt: "salón"), item("b", prompt: "cocina"), item("c", prompt: " salón "),
            item("d", model: "Collage", prompt: "salón"),
        ])
        XCTAssertEqual(stacks.map { $0.items.map(\.record.taskID) }, [["a", "c"], ["b"], ["d"]])
        XCTAssertEqual(stacks[0].top.record.taskID, "a")
        XCTAssertEqual(stacks[0].id, "/tmp/a.json")
    }

    func testEditsStackBySourceImageNotByTitle() {
        let stacks = ResultGrouping.stacks([
            item("a", model: "Editar", prompt: "Edición", source: "/fotos/uno.jpg"),
            item("b", model: "Editar", prompt: "Edición", source: "/fotos/dos.jpg"),
            item("c", model: "Borrar", prompt: "Borrar zona pintada", source: "/fotos/uno.jpg"),
            item("d", model: "Editar", prompt: "Edición"),
        ])
        XCTAssertEqual(stacks.map { $0.items.map(\.record.taskID) }, [["a", "c"], ["b"], ["d"]])
    }

    func testEmptyListGivesNoStacks() {
        XCTAssertTrue(ResultGrouping.stacks([]).isEmpty)
    }
}

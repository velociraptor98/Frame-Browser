import Testing
@testable import Frame

/// One at a time, as a stroke is shared while anything holds it.
@Suite(.serialized)
struct StrokeTests {
    @Test(arguments: ["StrokePersonal", "StrokeWork", "StrokeReading", "StrokeSideProject"])
    func loads(name: String) async throws {
        let stroke = try #require(await Stroke.load(name))
        #expect(stroke.image.width == 1920 && stroke.image.height == 1952) // as StartLayout has it, at 2x
    }

    @Test func windowsShareOne() async throws {
        let first = try #require(await Stroke.load("StrokeWork"))
        #expect(await Stroke.load("StrokeWork") === first)
    }

    @Test func goesWithTheLastPageThatShowsIt() async throws {
        weak var stroke: Stroke?
        do {
            let loaded = try #require(await Stroke.load("StrokeReading"))
            stroke = loaded
        }
        for _ in 0..<100 where stroke != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(stroke == nil)
        #expect(Stroke.current("StrokeReading") == nil)
    }
}

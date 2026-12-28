import Foundation
import Testing

/// A folder for each test, removed when the test ends, also when it fails (only a crash
/// leaves it): the tests had left 11 GB in a Mac's temporary folder in a day (2026-12-26).
/// `@Suite(.ownFolder)`, then `OwnFolder.place()` in the test. Not a box that removes
/// itself: Swift may let go of that before the test is done with its files.
struct OwnFolder: SuiteTrait, TestTrait, TestScoping {
    @TaskLocal private static var current: URL?
    let isRecursive = true

    /// A new place in the running test's folder; nothing is there yet.
    static func place() -> URL {
        guard let current else { fatalError("no folder: give the test or its suite .ownFolder") }
        return current.appendingPathComponent(UUID().uuidString)
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clew-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { remove(folder) }
        try await Self.$current.withValue(folder) { try await function() }
    }

    private func remove(_ folder: URL) {
        do { try FileManager.default.removeItem(at: folder) } catch { Issue.record("the test's folder stays, is a file in it still locked? \(error)") }
    }
}

extension Trait where Self == OwnFolder {
    static var ownFolder: Self { OwnFolder() }
}

@Suite struct OwnFolderTests {
    /// Also when the test stops with an error.
    @Test func aTestsFolderGoesWhenItEnds() async throws {
        struct Stopped: Error { let place: URL }
        let test = try #require(Test.current)
        let stopped = await #expect(throws: Stopped.self) {
            try await OwnFolder().provideScope(for: test, testCase: Test.Case.current) {
                let place = OwnFolder.place()
                try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
                throw Stopped(place: place)
            }
        }
        let folder = try #require(stopped).place.deletingLastPathComponent()
        #expect(folder.lastPathComponent.hasPrefix("clew-test-") && !FileManager.default.fileExists(atPath: folder.path))
    }
}

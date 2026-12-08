import ClewStore
import Foundation
import Testing

/// SPEC 2026-12-08: one Clew per data folder.
@Suite struct InstanceLockTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("clew-lock-\(UUID().uuidString)")
    }

    private func acquired(_ outcome: InstanceLock.Outcome) -> InstanceLock? {
        if case .acquired(let lock) = outcome { return lock }
        return nil
    }

    @Test func aSecondClewIsRefusedUntilTheFirstEnds() {
        let dir = folder()
        var first = acquired(InstanceLock.acquire(in: dir))
        #expect(first != nil)
        guard case .heldElsewhere = InstanceLock.acquire(in: dir) else {
            Issue.record("a second Clew got the lock"); return
        }
        first = nil                                   // the first Clew quits (or crashes)
        #expect(acquired(InstanceLock.acquire(in: dir)) != nil)
        _ = first
    }

    @Test func anotherDataFolderIsAnotherClew() {
        let a = acquired(InstanceLock.acquire(in: folder()))
        let b = acquired(InstanceLock.acquire(in: folder()))
        #expect(a != nil && b != nil)
    }

    @Test func aLockFileThatCannotBeOpenedStillLetsClewStart() throws {
        let dir = folder()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // A folder where the lock file should be: it cannot be opened as a file.
        try FileManager.default.createDirectory(at: dir.appendingPathComponent(InstanceLock.fileName),
                                                withIntermediateDirectories: true)
        guard case .unavailable = InstanceLock.acquire(in: dir) else {
            Issue.record("expected unavailable"); return
        }
    }
}

import Foundation

/// One Clew per data folder (SPEC 2026-12-08): two copies of the app (a Homebrew one and a
/// local build, say) would both schedule notifications, both answer the browser and both
/// write backups. The first to start holds an exclusive lock on a file beside the
/// database for as long as it runs; the system releases it when the process ends, even
/// by a crash, so a stale lock never keeps Clew from starting.
public final class InstanceLock: @unchecked Sendable {
    public enum Outcome {
        case acquired(InstanceLock)
        /// Another running Clew holds it.
        case heldElsewhere
        /// The file could not be opened: Clew starts anyway rather than not at all.
        case unavailable
    }

    private let fd: Int32

    private init(fd: Int32) { self.fd = fd }

    deinit { close(fd) }

    public static let fileName = "clew.lock"

    public static func acquire(in folder: URL) -> Outcome {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent(fileName).path
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return .unavailable }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let held = errno == EWOULDBLOCK
            close(fd)
            return held ? .heldElsewhere : .unavailable
        }
        return .acquired(InstanceLock(fd: fd))
    }
}

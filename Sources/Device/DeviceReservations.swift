import Darwin
import Foundation

/// One kernel lock per paired device. The OS reports the holder's PID and
/// releases the lock on exit, even after a crash. Files contain no PID or data.
/// POSIX locks end when *any* descriptor for that inode closes in this process,
/// so all pickers must use the same registry and reuse its open descriptors.
@MainActor
final class DeviceReservations {
    static let shared = DeviceReservations()
    private var held: [String: Int32] = [:]
    private let directory = FileManager.default.temporaryDirectory
    private let handoffKey = "IPADMIRROR_RESERVATION"
    private init() {}

    private func path(_ id: String) -> String {
        directory.appendingPathComponent("dev.localfirst.iPadMirror.\(id).lock").path
    }

    /// Returns a competing process, or nil if available (and optionally reserved).
    func otherOwner(_ rawID: String, reserve: Bool = false) throws -> pid_t? {
        guard let id = UUID(uuidString: rawID)?.uuidString else { throw POSIXError(.EINVAL) }
        if held[id] != nil { return nil }
        let fd = open(path(id), O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        defer { if held[id] == nil { close(fd) } }
        var record = flock()
        record.l_whence = Int16(SEEK_SET)
        record.l_type = Int16(F_WRLCK)
        if reserve {
            if fcntl(fd, F_SETLK, &record) == 0 {
                held[id] = fd
                return nil
            }
            guard errno == EAGAIN || errno == EACCES else { throw POSIXError(.EIO) }
        }
        guard fcntl(fd, F_GETLK, &record) == 0 else { throw POSIXError(.EIO) }
        if record.l_type != Int16(F_UNLCK), record.l_pid > 0 { return record.l_pid }
        // A competing window quit between SETLK and GETLK. Never treat an
        // unlocked observation as a successful acquisition.
        if reserve { throw POSIXError(.EAGAIN) }
        return nil
    }

    func release(_ id: String) {
        if let fd = held.removeValue(forKey: id) { close(fd) }
    }

    // Carry only the selected lock through execv. Never pass it to devicectl,
    // a USB helper, or a separately launched mirror.
    func prepareRestart(_ target: String?) {
        guard let target, let fd = held[target],
              setenv(handoffKey, "\(getpid()):\(target):\(fd)", 1) == 0 else { return }
        _ = fcntl(fd, F_SETFD, 0)
    }

    func restoreAfterRestart(_ target: String?) {
        guard let value = getenv(handoffKey) else { return }
        let parts = String(cString: value).split(separator: ":")
        unsetenv(handoffKey)
        guard parts.count == 3, Int32(parts[0]) == getpid(),
              let id = UUID(uuidString: String(parts[1]))?.uuidString,
              let fd = Int32(parts[2]), fd > 2 else { return }
        var expected = stat(), actual = stat()
        guard lstat(path(id), &expected) == 0, fstat(fd, &actual) == 0,
              expected.st_dev == actual.st_dev, expected.st_ino == actual.st_ino else { return }
        var record = flock()
        record.l_whence = Int16(SEEK_SET)
        record.l_type = Int16(F_WRLCK)
        guard target == id, fcntl(fd, F_SETFD, FD_CLOEXEC) == 0,
              fcntl(fd, F_SETLK, &record) == 0 else { close(fd); return }
        held[id] = fd
    }
}

import Darwin
import Foundation

@main @MainActor
struct DeviceReservationsTests {
    static let leases = DeviceReservations.shared
    static let binary = Bundle.main.executableURL!

    static func check(_ device: String, _ owner: pid_t?, reserve: Bool = false) throws {
        let observed = try leases.otherOwner(device, reserve: reserve)
        precondition(observed == owner, "unexpected device owner")
    }

    static func handshake() {
        FileHandle.standardOutput.write(Data([1]))
        precondition(FileHandle.standardInput.readData(ofLength: 1) == Data([1]))
    }

    static func main() throws {
        alarm(15)
        let args = CommandLine.arguments
        if args.count == 5 {
            let first = args[2], next = args[3], independent = args[4]
            if args[1] == "start" {
                try check(independent, getppid(), reserve: true)
                try check(first, nil, reserve: true)
                try check(first.lowercased(), nil)
                try check(next, nil, reserve: true)
                handshake()
                let argv = ([binary.path, "restart", first, next, independent]).map { strdup($0) } + [nil]
                leases.prepareRestart(next)
                _ = execv(binary.path, argv)
                fatalError("execv failed")
            }
            // Pause before Swift adopts the fd. There must be no unlocked
            // interval between the old and new sessions.
            handshake()
            leases.restoreAfterRestart(next)
            try check(next, nil)
            try check(independent, getppid())
            handshake()
            leases.release(next)
            handshake()
            try check(next, nil, reserve: true)
            handshake()
            return
        }
        let first = UUID().uuidString, next = UUID().uuidString, independent = UUID().uuidString
        try check(independent, nil, reserve: true)
        let child = Process(), output = Pipe(), input = Pipe()
        child.executableURL = binary
        child.arguments = ["start", first, next, independent]
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        let pid = child.processIdentifier
        func awaitStep() { precondition(output.fileHandleForReading.readData(ofLength: 1) == Data([1])) }
        func proceed() { input.fileHandleForWriting.write(Data([1])) }
        awaitStep()
        try check(first, pid, reserve: true)
        try check(next, pid)
        proceed()
        awaitStep()
        try check(first, nil, reserve: true)
        try check(next, pid, reserve: true)
        proceed()
        awaitStep()
        try check(next, pid, reserve: true)
        proceed()
        awaitStep()
        try check(next, nil)
        proceed()
        awaitStep()
        try check(next, pid)
        child.terminate()
        child.waitUntilExit()
        try check(next, nil, reserve: true)
        for id in [first, next, independent] { leases.release(id) }
        print("多进程设备独占、切换、跨重启保留、正常释放和进程终止后恢复通过")
    }
}

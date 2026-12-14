import Foundation

/// Opens the app again once this process is gone. Started only when the quit is certain
/// (`applicationWillTerminate`), so that a quit the user cancels leaves no second instance behind.
enum Relaunch {
    /// Arguments for `/bin/sh`: wait for `pid` to exit, for 10 seconds at most, then open the app.
    /// `-n`, because Launch Services may still take the dying process for a running instance and only bring it to the front.
    static func arguments(waitingFor pid: Int32, thenOpening appPath: String, using opener: String = "/usr/bin/open") -> [String] {
        let script = #"for i in $(seq 100); do kill -0 "$1" 2>/dev/null || exec "$3" -n "$2"; sleep 0.1; done"#
        return ["-c", script, "sh", String(pid), appPath, opener]
    }

    /// The shell outlives this process. If it can't be started the app just quits, and the user opens it again.
    static func start(opening appPath: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = arguments(waitingFor: ProcessInfo.processInfo.processIdentifier, thenOpening: appPath)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}

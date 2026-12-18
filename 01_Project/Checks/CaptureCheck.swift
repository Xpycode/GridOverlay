import Foundation

@main
struct CaptureCheck {
    @MainActor
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GridOverlayCaptureCheck-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stub = directory.appendingPathComponent("picker-stub")
        let capture = NativeCapture(executableURL: stub)
        precondition(NativeCapture.systemExecutable.path == "/usr/sbin/screencapture")

        func installStub(_ body: String) throws {
            let script = """
            #!/bin/sh
            test "$#" = 3 && test "$1" = -i && test "$2" = -S && test "$3" = -c || exit 78
            \(body)
            """
            try script.write(to: stub, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stub.path)
        }

        // The script holds the first call open until this test releases it.
        try installStub("""
            cd "$(dirname "$0")" || exit 79
            for attempt in 1 2 3 4 5 6 7 8 9 10; do
                test -f release && exit 0
                sleep 0.1
            done
            exit 80
            """)
        let first = Task { await capture.capture() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !capture.isRunning && ContinuousClock.now < deadline { await Task.yield() }
        precondition(capture.isRunning)
        let duplicate = await capture.capture()
        precondition(duplicate == .alreadyRunning && capture.isRunning)
        try Data().write(to: directory.appendingPathComponent("release"))
        let finished = await first.value
        precondition(finished == .pickerClosed && !capture.isRunning)

        try installStub("""
            cd "$(dirname "$0")" || exit 79
            trap 'echo terminated > stopped; exit 0' TERM
            touch ready
            for attempt in 1 2 3 4 5 6 7 8 9 10; do sleep 0.1; done
            exit 80
            """)
        let ownedPicker = Task { await capture.capture() }
        let ready = directory.appendingPathComponent("ready").path
        let startupDeadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !FileManager.default.fileExists(atPath: ready) && ContinuousClock.now < startupDeadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        precondition(FileManager.default.fileExists(atPath: ready) && capture.isRunning)
        capture.cancel()
        capture.cancel()
        let stopped = await ownedPicker.value
        precondition(stopped == .cancelled && !capture.isRunning)
        precondition(FileManager.default.fileExists(atPath: directory.appendingPathComponent("stopped").path))
        capture.cancel() // An idle cancellation must not affect the next picker.

        try installStub("echo 'No selection to capture. Cancelling' >&2; exit 1")
        let cancelled = await capture.capture()
        precondition(cancelled == .cancelled && !capture.isRunning)
        try installStub("exit 1")
        let silent = await capture.capture()
        precondition(silent == .pickerClosed && !capture.isRunning)

        try installStub("echo 'could not create image from window' >&2; exit 1")
        guard case let .failed(access) = await capture.capture() else {
            preconditionFailure("Missing capture failure")
        }
        precondition(access.contains("Screen & System Audio Recording") && !capture.isRunning)
        try installStub("echo 'could not write image to pasteboard' >&2; exit 1")
        guard case let .failed(destination) = await capture.capture() else {
            preconditionFailure("Missing clipboard failure")
        }
        precondition(destination.contains("clipboard") && destination.contains("pasteboard") && !capture.isRunning)

        try installStub("exit 17")
        guard case let .failed(unexpected) = await capture.capture() else {
            preconditionFailure("Missing unexpected exit status")
        }
        precondition(unexpected.contains("17") && !capture.isRunning)
        try installStub("kill -TERM $$")
        guard case let .failed(interrupted) = await capture.capture() else {
            preconditionFailure("Missing process interruption")
        }
        precondition(interrupted.contains("interrupted") && !capture.isRunning)
        try FileManager.default.removeItem(at: stub)
        guard case .failed = await capture.capture() else {
            preconditionFailure("Missing launch error")
        }
        precondition(!capture.isRunning)
        print("Capture checks passed (clipboard picker arguments, reentry, owned picker termination, dismissal, capture, clipboard and launch failures).")
    }
}

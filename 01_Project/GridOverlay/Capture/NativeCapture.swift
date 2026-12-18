import Foundation

@MainActor
final class NativeCapture {
    enum Outcome: Equatable, Sendable {
        case pickerClosed
        case cancelled
        case alreadyRunning
        case failed(String)
    }

    static let systemExecutable = URL(fileURLWithPath: "/usr/sbin/screencapture")
    private let executableURL: URL
    private var activePicker: Process?
    private var cancellationRequested = false
    var isRunning: Bool { activePicker != nil }

    init(executableURL: URL = NativeCapture.systemExecutable) {
        self.executableURL = executableURL
    }

    func cancel() {
        guard let activePicker, activePicker.isRunning, !cancellationRequested else { return }
        cancellationRequested = true
        activePicker.terminate()
    }

    func capture() async -> Outcome {
        guard !isRunning else { return .alreadyRunning }
        let process = Process()
        process.executableURL = executableURL
        // Copy visible screen pixels for both dragged regions and picked windows.
        process.arguments = ["-i", "-S", "-c"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
        } catch {
            return .failed("The macOS screenshot picker could not open. \(error.localizedDescription)")
        }

        // Publish the exact child before yielding the main actor to a Quit event.
        activePicker = process
        defer {
            activePicker = nil
            cancellationRequested = false
        }
        let reader = output.fileHandleForReading
        let outcome: Outcome = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Self.waitForPicker(process, reader: reader))
            }
        }
        return cancellationRequested ? .cancelled : outcome
    }

    nonisolated private static func waitForPicker(_ process: Process, reader: FileHandle) -> Outcome {
        // Drain while the child is running so diagnostics cannot fill the pipe and stall exit.
        let data = reader.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit else {
            return .failed("The macOS screenshot picker was interrupted. Try Capture with Grid again.")
        }
        let diagnostic = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let message = diagnostic.lowercased()
        if message == "canceled" || message == "cancelled" || message.contains("no selection to capture") {
            return .cancelled
        }
        if process.terminationStatus != 0 && (message.contains("clipboard") || message.contains("pasteboard")) {
            return .failed("macOS could not copy the screenshot to the clipboard.\n\n\(diagnostic)")
        }
        if message.contains("could not create image") || message.contains("unable to capture")
            || message.contains("permission") || message.contains("not authorized")
            || message.contains("operation not permitted") || message.contains("access denied") {
            return .failed("macOS could not capture the selection. If screen recording access is required, review GridOverlay in System Settings under Privacy & Security, then Screen & System Audio Recording.\n\n\(diagnostic)")
        }
        // Silent dismissal can also follow Escape.
        let status = process.terminationStatus
        if status == 0 || (status == 1 && diagnostic.isEmpty) { return .pickerClosed }
        if diagnostic.isEmpty {
            return .failed("The macOS screenshot picker exited with status \(status).")
        }
        return .failed("The macOS screenshot picker reported a problem.\n\n\(diagnostic)")
    }
}

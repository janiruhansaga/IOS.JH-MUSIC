import Foundation
import UIKit

/// Captures local uncaught exceptions & fatal signals to `Documents/last_crash.txt` for Settings Crash Diagnostics.
@MainActor
@Observable
final class CrashDiagnosticsService {
    static let shared = CrashDiagnosticsService()

    var lastCrashLog: String? = nil

    nonisolated static var crashLogURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("last_crash.txt")
    }

    private init() {
        loadLastCrash()
    }

    func installHandlers() {
        NSSetUncaughtExceptionHandler { exception in
            let report = """
            === JH Music Crash Diagnostic ===
            Date: \(ISO8601DateFormatter().string(from: Date()))
            Name: \(exception.name.rawValue)
            Reason: \(exception.reason ?? "Unknown")
            Stack:
            \(exception.callStackSymbols.joined(separator: "\n"))
            """
            try? report.write(to: CrashDiagnosticsService.crashLogURL, atomically: true, encoding: .utf8)
        }

        let signals: [Int32] = [SIGABRT, SIGSEGV, SIGBUS, SIGILL]
        for sig in signals {
            signal(sig) { caught in
                let report = """
                === JH Music Signal Crash ===
                Date: \(ISO8601DateFormatter().string(from: Date()))
                Signal: \(caught)
                Stack:
                \(Thread.callStackSymbols.joined(separator: "\n"))
                """
                try? report.write(to: CrashDiagnosticsService.crashLogURL, atomically: true, encoding: .utf8)
                exit(caught)
            }
        }
    }

    func loadLastCrash() {
        if let text = try? String(contentsOf: Self.crashLogURL, encoding: .utf8),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lastCrashLog = text
        } else {
            lastCrashLog = nil
        }
    }

    func copyCrashLog() {
        guard let log = lastCrashLog else { return }
        UIPasteboard.general.string = log
        Haptics.success()
    }

    func clearCrashLog() {
        try? FileManager.default.removeItem(at: Self.crashLogURL)
        lastCrashLog = nil
        Haptics.light()
    }
}

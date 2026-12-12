import AppKit
import Foundation

/// Delivers macOS banner notifications and sound cues safely from both `.app` bundles and CLI tools.
public enum AlertNotifier {
    public static func notify(title: String, body: String, playSound: Bool = true) {
        if playSound {
            Task { @MainActor in
                NSSound(named: "Glass")?.play()
            }
        }

        let safeTitle = escapeAppleScriptString(title)
        let safeBody = escapeAppleScriptString(body)
        let script = "display notification \"\(safeBody)\" with title \"\(safeTitle)\""

        DispatchQueue.global(qos: .utility).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
        }
    }

    private static func escapeAppleScriptString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }
}

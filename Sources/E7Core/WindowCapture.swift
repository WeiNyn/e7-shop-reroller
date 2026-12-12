import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

public struct WindowInfo: Equatable, Sendable {
    public let windowID: CGWindowID
    public let title: String
    public let ownerName: String
    public let pid: pid_t
    public let frame: CGRect

    public init(windowID: CGWindowID, title: String, ownerName: String, pid: pid_t, frame: CGRect) {
        self.windowID = windowID
        self.title = title
        self.ownerName = ownerName
        self.pid = pid
        self.frame = frame
    }

    public var displayName: String {
        if !title.isEmpty && !ownerName.isEmpty && title != ownerName {
            return "\(ownerName) — \(title)"
        }
        return title.isEmpty ? ownerName : title
    }
}

public enum WindowCaptureError: Error, LocalizedError {
    case permissionDenied
    case windowNotFound(String)
    case captureFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required."
        case .windowNotFound(let query):
            return "Could not find an on-screen window matching \"\(query)\"."
        case .captureFailed(let message):
            return "Window capture failed: \(message)"
        }
    }
}

/// Discovers and captures the Epic Seven macOS window via ScreenCaptureKit without window shadows.
public enum WindowCapture {
    public static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestScreenRecordingPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public static func findTargetWindow(titleContains: String) async throws -> WindowInfo? {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let scWindow = selectBestWindow(from: content.windows, titleContains: titleContains) else {
            return nil
        }
        return makeWindowInfo(from: scWindow)
    }

    @MainActor
    private static func ensureGraphicsInitialized() {
        _ = CGMainDisplayID()
        if NSApp == nil {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
        }
    }

    public static func captureWindow(
        windowID: CGWindowID,
        titleFallback: String
    ) async throws -> (image: CGImage, info: WindowInfo) {
        await ensureGraphicsInitialized()
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let scWindow = content.windows.first(where: { $0.windowID == windowID })
            ?? selectBestWindow(from: content.windows, titleContains: titleFallback)

        guard let scWindow else {
            throw WindowCaptureError.windowNotFound(titleFallback)
        }

        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let config = SCStreamConfiguration()
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.scalesToFit = true
        let scale = max(1.0, CGFloat(filter.pointPixelScale))
        config.width = max(1, Int((scWindow.frame.width * scale).rounded()))
        config.height = max(1, Int((scWindow.frame.height * scale).rounded()))

        do {
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
            return (image, makeWindowInfo(from: scWindow))
        } catch {
            throw WindowCaptureError.captureFailed(error.localizedDescription)
        }
    }

    private static func selectBestWindow(from windows: [SCWindow], titleContains: String) -> SCWindow? {
        let query = titleContains.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // Rank exact app/title matches above partial title matches (so an IDE/browser tab mentioning
        // "Epic Seven" won't shadow the actual Epic Seven game window).
        let candidates: [(score: Int, area: CGFloat, window: SCWindow)] = windows.compactMap { window in
            let ownerPID = window.owningApplication?.processID ?? 0
            if ownerPID == ownPID { return nil }
            guard window.frame.width >= 300, window.frame.height >= 200 else { return nil }

            let title = (window.title ?? "").lowercased()
            let appName = (window.owningApplication?.applicationName ?? "").lowercased()
            guard title.contains(query) || appName.contains(query) else { return nil }

            var score = 0
            if appName == query { score += 100 }
            else if appName.contains(query) { score += 60 }
            if title == query { score += 50 }
            else if title.contains(query) { score += 10 }

            let area = window.frame.width * window.frame.height
            return (score, area, window)
        }

        return candidates.max { a, b in
            if a.score != b.score { return a.score < b.score }
            return a.area < b.area
        }?.window
    }

    private static func makeWindowInfo(from window: SCWindow) -> WindowInfo {
        WindowInfo(
            windowID: window.windowID,
            title: window.title ?? "",
            ownerName: window.owningApplication?.applicationName ?? "",
            pid: window.owningApplication?.processID ?? 0,
            frame: window.frame
        )
    }
}

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public enum InputError: Error, LocalizedError {
    case accessibilityDenied
    case eventCreationFailed

    public var errorDescription: String? {
        switch self {
        case .accessibilityDenied:
            return "Accessibility permission is required to send clicks and drags."
        case .eventCreationFailed:
            return "Failed to construct CGEvent."
        }
    }
}

/// Sends CGEvent clicks and drags to the Epic Seven window and handles Accessibility / failsafe checks.
public enum InputController {
    public static func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    public static func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @MainActor
    public static func focusApp(pid: pid_t) {
        guard pid > 0 else { return }
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    }

    public static func screenPoint(for normalized: NormalizedPoint, in windowFrame: CGRect) -> CGPoint {
        CGPoint(
            x: windowFrame.origin.x + normalized.x * windowFrame.width,
            y: windowFrame.origin.y + normalized.y * windowFrame.height
        )
    }

    /// Top-left corner emergency failsafe (matches classic desktop automation failsafe).
    public static func isCursorInFailsafeCorner() -> Bool {
        guard let location = CGEvent(source: nil)?.location else { return false }
        return location.x < 12 && location.y < 12
    }

    public static func click(normalized: NormalizedPoint, in windowFrame: CGRect) async throws {
        let basePoint = screenPoint(for: normalized, in: windowFrame)
        let jitterX = Double.random(in: -2.0...2.0)
        let jitterY = Double.random(in: -2.0...2.0)
        let point = CGPoint(x: basePoint.x + jitterX, y: basePoint.y + jitterY)

        try postMouseEvent(type: .mouseMoved, point: point)
        try await Task.sleep(for: .milliseconds(30))
        try postMouseEvent(type: .leftMouseDown, point: point)
        try await Task.sleep(for: .milliseconds(45))
        try postMouseEvent(type: .leftMouseUp, point: point)
    }

    /// Smoothly drags upward inside the item-name column to reveal the bottom shop slots without inertia bounce.
    public static func dragScrollDown(in windowFrame: CGRect) async throws {
        try await drag(
            from: NormalizedPoint(x: 0.62, y: 0.78),
            to: NormalizedPoint(x: 0.62, y: 0.22),
            in: windowFrame,
            steps: 22
        )
    }

    /// Smoothly drags between two normalized coordinates inside `windowFrame`, holding briefly at the end
    /// so scrollable views settle without inertia bounce.
    public static func drag(
        from startNorm: NormalizedPoint,
        to endNorm: NormalizedPoint,
        in windowFrame: CGRect,
        steps: Int = 22
    ) async throws {
        let start = screenPoint(for: startNorm, in: windowFrame)
        let end = screenPoint(for: endNorm, in: windowFrame)
        let clampedSteps = max(4, steps)

        try postMouseEvent(type: .mouseMoved, point: start)
        try await Task.sleep(for: .milliseconds(40))
        try postMouseEvent(type: .leftMouseDown, point: start)
        try await Task.sleep(for: .milliseconds(30))

        for step in 1...clampedSteps {
            try Task.checkCancellation()
            let t = Double(step) / Double(clampedSteps)
            // Ease-out interpolation keeps drag natural and avoids flick momentum.
            let eased = 1.0 - pow(1.0 - t, 2.0)
            let p = CGPoint(
                x: start.x + (end.x - start.x) * eased,
                y: start.y + (end.y - start.y) * eased
            )
            try postMouseEvent(type: .leftMouseDragged, point: p)
            try await Task.sleep(for: .milliseconds(11))
        }

        // Hold briefly before mouseUp so the game's scroll view settles cleanly.
        try await Task.sleep(for: .milliseconds(100))
        try postMouseEvent(type: .leftMouseUp, point: end)
    }

    public static func wheelScrollDown(in windowFrame: CGRect) async throws {
        let anchor = screenPoint(for: NormalizedPoint(x: 0.62, y: 0.55), in: windowFrame)
        try postMouseEvent(type: .mouseMoved, point: anchor)
        try await Task.sleep(for: .milliseconds(30))

        for _ in 0..<10 {
            try Task.checkCancellation()
            guard let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 1,
                wheel1: -55,
                wheel2: 0,
                wheel3: 0
            ) else {
                throw InputError.eventCreationFailed
            }
            event.location = anchor
            event.post(tap: .cghidEventTap)
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    private static func postMouseEvent(type: CGEventType, point: CGPoint) throws {
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            throw InputError.eventCreationFailed
        }
        event.post(tap: .cghidEventTap)
    }
}

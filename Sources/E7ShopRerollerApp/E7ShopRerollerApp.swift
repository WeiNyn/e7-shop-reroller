import AppKit
import E7Core
import SwiftUI

@main
struct E7ShopRerollerApp: App {
    @StateObject private var engine = RerollEngine()
    @StateObject private var gearEngine = GearRollerEngine()

    var body: some Scene {
        WindowGroup("E7 Shop Reroller") {
            ContentView(engine: engine, gearEngine: gearEngine)
                .background(
                    FloatingWindowConfigurator(onEscape: {
                        Task { @MainActor in
                            if engine.isRunning {
                                engine.stop(reason: "Emergency stop (Esc)")
                            }
                            if gearEngine.isRunning {
                                gearEngine.stop(reason: "Emergency stop (Esc)")
                            }
                        }
                    })
                )
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 400, height: 670)
    }
}

/// Keeps the HUD window floating above Epic Seven and installs global/local Escape monitors for emergency stop.
private struct FloatingWindowConfigurator: NSViewRepresentable {
    let onEscape: @Sendable () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onEscape: onEscape)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                window.level = .floating
                window.collectionBehavior.insert(.moveToActiveSpace)
                window.isRestorable = true
            }
            context.coordinator.installMonitors()
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Coordinator {
        private let onEscape: @Sendable () -> Void
        private var globalMonitor: Any?
        private var localMonitor: Any?

        init(onEscape: @escaping @Sendable () -> Void) {
            self.onEscape = onEscape
        }

        func installMonitors() {
            if globalMonitor == nil {
                globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [onEscape] event in
                    if event.keyCode == 53 { // Escape
                        onEscape()
                    }
                }
            }
            if localMonitor == nil {
                localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [onEscape] event in
                    if event.keyCode == 53 {
                        onEscape()
                    }
                    return event
                }
            }
        }

        deinit {
            if let globalMonitor {
                NSEvent.removeMonitor(globalMonitor)
            }
            if let localMonitor {
                NSEvent.removeMonitor(localMonitor)
            }
        }
    }
}

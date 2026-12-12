import CoreGraphics
import E7Core
import Foundation

private enum CLIError: Error, LocalizedError {
    case usage(String)
    case readOnly(String)
    case failsafeActive
    case unsupportedScreen(String)
    case notFound(String)

    var errorDescription: String? {
        switch self {
        case .usage(let msg): return msg
        case .readOnly(let msg): return msg
        case .failsafeActive: return "Top-left corner mouse failsafe is active; move cursor out of corner to resume."
        case .unsupportedScreen(let msg): return msg
        case .notFound(let msg): return msg
        }
    }
}

@main
struct E7CLIMain {
    private static let destructiveKeywords: [String] = [
        "sell", "extract", "transmit", "transmission", "enhance",
        "unequip all", "modify", "confirm", "unlock", "delete", "reset",
    ]

    static func main() async {
        do {
            try await run(arguments: Array(CommandLine.arguments.dropFirst()))
        } catch {
            let msg = "Error: \(error.localizedDescription)\n"
            FileHandle.standardError.write(Data(msg.utf8))
            exit(1)
        }
    }

    private static func run(arguments: [String]) async throws {
        var windowTitle = "Epic Seven"
        var readOnly = false
        var positional: [String] = []

        var i = 0
        while i < arguments.count {
            let arg = arguments[i]
            switch arg {
            case "--window-title":
                i += 1
                guard i < arguments.count else {
                    throw CLIError.usage("Missing value for --window-title")
                }
                windowTitle = arguments[i]
            case "--read-only":
                readOnly = true
            case "-h", "--help":
                printHelp()
                return
            default:
                positional.append(arg)
            }
            i += 1
        }

        guard let command = positional.first else {
            printHelp()
            return
        }
        let rest = Array(positional.dropFirst())

        switch command {
        case "help":
            printHelp()
        case "status":
            try await handleStatus(windowTitle: windowTitle, readOnly: readOnly)
        case "inspect":
            try await handleInspect(args: rest, windowTitle: windowTitle)
        case "screenshot":
            try await handleScreenshot(args: rest, windowTitle: windowTitle)
        case "ocr":
            try await handleOCR(args: rest, windowTitle: windowTitle)
        case "read-hero":
            try await handleReadHero(windowTitle: windowTitle)
        case "read-equipment":
            try await handleReadEquipment(args: rest, windowTitle: windowTitle)
        case "read-swap-preview":
            try await handleReadSwapPreview(windowTitle: windowTitle)
        case "history":
            try handleHistory(args: rest)
        case "focus":
            try requireWriteAccess(readOnly: readOnly, command: "focus")
            try await handleFocus(windowTitle: windowTitle)
        case "click":
            try requireWriteAccess(readOnly: readOnly, command: "click")
            try await handleClick(args: rest, windowTitle: windowTitle)
        case "click-text":
            try requireWriteAccess(readOnly: readOnly, command: "click-text")
            try await handleClickText(args: rest, windowTitle: windowTitle)
        case "drag":
            try requireWriteAccess(readOnly: readOnly, command: "drag")
            try await handleDrag(args: rest, windowTitle: windowTitle)
        case "select-slot":
            try requireWriteAccess(readOnly: readOnly, command: "select-slot")
            try await handleSelectSlot(args: rest, windowTitle: windowTitle)
        case "enhance-once":
            try requireWriteAccess(readOnly: readOnly, command: "enhance-once")
            try await handleEnhanceOnce(args: rest, windowTitle: windowTitle)
        case "scan-inventory":
            try requireWriteAccess(readOnly: readOnly, command: "scan-inventory")
            try await handleScanInventory(args: rest, windowTitle: windowTitle)
        case "scan-heroes":
            try requireWriteAccess(readOnly: readOnly, command: "scan-heroes")
            try await handleScanHeroes(args: rest, windowTitle: windowTitle)
        case "roll-gear":
            try requireWriteAccess(readOnly: readOnly, command: "roll-gear")
            try await handleRollGear(args: rest, windowTitle: windowTitle)
        case "reroll-shop":
            try requireWriteAccess(readOnly: readOnly, command: "reroll-shop")
            try await handleRerollShop(args: rest, windowTitle: windowTitle)
        case "run-episode":
            try requireWriteAccess(readOnly: readOnly, command: "run-episode")
            try await handleRunEpisode(args: rest, windowTitle: windowTitle)
        default:
            throw CLIError.usage("Unknown command '\(command)'. Run 'e7ctl --help' for usage.")
        }
    }

    // MARK: - Read Commands

    private static func handleStatus(windowTitle: String, readOnly: Bool) async throws {
        struct WindowJSON: Encodable {
            let windowID: UInt32
            let title: String
            let ownerName: String
            let pid: Int32
            let x: Double
            let y: Double
            let width: Double
            let height: Double
        }
        struct StatusJSON: Encodable {
            let readOnlyMode: Bool
            let screenRecordingPermission: Bool
            let accessibilityPermission: Bool
            let windowQuery: String
            let windowFound: Bool
            let window: WindowJSON?
        }

        let hasScreen = WindowCapture.hasScreenRecordingPermission()
        let hasAccess = InputController.hasAccessibilityPermission()
        let win = try await WindowCapture.findTargetWindow(titleContains: windowTitle)

        let payload = StatusJSON(
            readOnlyMode: readOnly,
            screenRecordingPermission: hasScreen,
            accessibilityPermission: hasAccess,
            windowQuery: windowTitle,
            windowFound: win != nil,
            window: win.map {
                WindowJSON(
                    windowID: $0.windowID,
                    title: $0.title,
                    ownerName: $0.ownerName,
                    pid: $0.pid,
                    x: $0.frame.origin.x,
                    y: $0.frame.origin.y,
                    width: $0.frame.width,
                    height: $0.frame.height
                )
            }
        )
        try printJSON(payload)
    }

    private static func handleInspect(args: [String], windowTitle: String) async throws {
        var saveScreenshotPath: String?
        var maxWidth = 1280

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--save-screenshot":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing path for --save-screenshot") }
                saveScreenshotPath = args[i]
            case "--max-width":
                i += 1
                guard i < args.count, let w = Int(args[i]) else {
                    throw CLIError.usage("Invalid integer for --max-width")
                }
                maxWidth = w
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for inspect")
            }
            i += 1
        }

        let (image, _) = try await captureLatestWindow(windowTitle: windowTitle)
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)

        if let path = saveScreenshotPath {
            let encoded = try ImageEncoding.cropAndEncodeJPEG(cgImage: image, maxWidth: maxWidth)
            try encoded.data.write(to: URL(fileURLWithPath: path))
            struct InspectWithShot: Encodable {
                let screenshotPath: String
                let inspection: ScreenInspection
            }
            try printJSON(InspectWithShot(screenshotPath: path, inspection: inspection))
        } else {
            try printJSON(inspection)
        }
    }

    private static func handleScreenshot(args: [String], windowTitle: String) async throws {
        var outPath = "/tmp/e7-screen.jpg"
        var crop: NormalizedRect?
        var maxWidth = 1280

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--out":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing path for --out") }
                outPath = args[i]
            case "--crop":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing value for --crop x,y,w,h") }
                crop = try parseCrop(args[i])
            case "--max-width":
                i += 1
                guard i < args.count, let w = Int(args[i]) else {
                    throw CLIError.usage("Invalid integer for --max-width")
                }
                maxWidth = w
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for screenshot")
            }
            i += 1
        }

        let (image, info) = try await captureLatestWindow(windowTitle: windowTitle)
        let encoded = try ImageEncoding.cropAndEncodeJPEG(cgImage: image, crop: crop, maxWidth: maxWidth)
        try encoded.data.write(to: URL(fileURLWithPath: outPath))

        struct ShotJSON: Encodable {
            let path: String
            let width: Int
            let height: Int
            let window: String
        }
        try printJSON(ShotJSON(path: outPath, width: encoded.width, height: encoded.height, window: info.displayName))
    }

    private static func handleOCR(args: [String], windowTitle: String) async throws {
        var crop: NormalizedRect?
        var accurate = true

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--crop":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing value for --crop x,y,w,h") }
                crop = try parseCrop(args[i])
            case "--fast":
                accurate = false
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for ocr")
            }
            i += 1
        }

        let (image, _) = try await captureLatestWindow(windowTitle: windowTitle)
        let allTokens = try VisionOCR.recognizeText(in: image, accurate: accurate)
        let filtered: [OCRToken]
        if let crop {
            filtered = allTokens.filter {
                $0.rect.midX >= crop.minX && $0.rect.midX <= crop.maxX
                    && $0.rect.midY >= crop.minY && $0.rect.midY <= crop.maxY
            }
        } else {
            filtered = allTokens
        }
        try printJSON(filtered)
    }

    private static func handleReadHero(windowTitle: String) async throws {
        let (image, _) = try await captureLatestWindow(windowTitle: windowTitle)
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)
        guard let hero = inspection.heroStats else {
            throw CLIError.notFound("No Hero stats panel found on current screen (\(inspection.screen.rawValue)).")
        }
        try printJSON(hero)
    }

    private static func handleReadEquipment(args: [String], windowTitle: String) async throws {
        var saveCardPath: String?
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--save-card":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing path for --save-card") }
                saveCardPath = args[i]
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for read-equipment")
            }
            i += 1
        }

        let (image, _) = try await captureLatestWindow(windowTitle: windowTitle)
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)

        guard let card = inspection.equipmentCard else {
            throw CLIError.notFound("No equipment detail card detected on current screen (\(inspection.screen.rawValue)).")
        }

        if let path = saveCardPath, let crop = cardCropRect(for: inspection.screen) {
            let encoded = try ImageEncoding.cropAndEncodeJPEG(cgImage: image, crop: crop, maxWidth: 700)
            try encoded.data.write(to: URL(fileURLWithPath: path))
        }

        if let enhanceState = inspection.enhanceState {
            try printJSON(enhanceState)
        } else {
            try printJSON(card)
        }
    }

    // MARK: - Interactive Commands

    private static func handleFocus(windowTitle: String) async throws {
        guard let info = try await WindowCapture.findTargetWindow(titleContains: windowTitle) else {
            throw WindowCaptureError.windowNotFound(windowTitle)
        }
        await MainActor.run { InputController.focusApp(pid: info.pid) }
        struct FocusJSON: Encodable {
            let focused: String
            let pid: Int32
        }
        try printJSON(FocusJSON(focused: info.displayName, pid: info.pid))
    }

    private static func handleClick(args: [String], windowTitle: String) async throws {
        try requireInputPermissionsAndFailsafe()

        var positional: [String] = []
        var waitMs = 300
        var confirmDestructive = false
        var inspectAfter = true

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--wait-ms":
                i += 1
                guard i < args.count, let ms = Int(args[i]) else { throw CLIError.usage("Invalid --wait-ms") }
                waitMs = max(50, ms)
            case "--confirm-destructive":
                confirmDestructive = true
            case "--no-inspect":
                inspectAfter = false
            default:
                positional.append(args[i])
            }
            i += 1
        }

        guard positional.count == 2,
              let x = Double(positional[0]),
              let y = Double(positional[1]),
              x >= 0, x <= 1, y >= 0, y <= 1
        else {
            throw CLIError.usage("Usage: e7ctl click <x> <y> [--wait-ms <ms>] [--confirm-destructive] [--no-inspect]")
        }

        let (image, info) = try await captureLatestWindow(windowTitle: windowTitle)
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens)

        if !confirmDestructive {
            if let hitBtn = inspection.buttons.first(where: {
                abs($0.rect.midX - x) <= max(0.06, $0.rect.width * 0.7)
                    && abs($0.rect.midY - y) <= max(0.04, $0.rect.height * 0.9)
                    && isDestructiveLabel($0.label)
            }) {
                throw CLIError.readOnly("Refused to click destructive button '\(hitBtn.label)' without --confirm-destructive.")
            }
            if inspection.screen == .inventory && x >= 0.73 && x <= 0.88 && y >= 0.83 && y <= 0.91 {
                throw CLIError.readOnly("Refused to click Inventory delete/extract icon region without --confirm-destructive.")
            }
        }

        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.click(normalized: NormalizedPoint(x: x, y: y), in: info.frame)
        try await Task.sleep(for: .milliseconds(waitMs))

        if inspectAfter {
            let (afterImage, _) = try await captureLatestWindow(windowTitle: windowTitle)
            let afterTokens = try VisionOCR.recognizeText(in: afterImage, accurate: true)
            try printJSON(GameScreenParsers.inspect(tokens: afterTokens, image: afterImage))
        } else {
            struct ClickJSON: Encodable { let clickedX: Double; let clickedY: Double }
            try printJSON(ClickJSON(clickedX: x, clickedY: y))
        }
    }

    private static func handleClickText(args: [String], windowTitle: String) async throws {
        try requireInputPermissionsAndFailsafe()

        var queryParts: [String] = []
        var region: NormalizedRect?
        var waitMs = 350
        var confirmDestructive = false
        var inspectAfter = true

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--region":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing value for --region x,y,w,h") }
                region = try parseCrop(args[i])
            case "--wait-ms":
                i += 1
                guard i < args.count, let ms = Int(args[i]) else { throw CLIError.usage("Invalid --wait-ms") }
                waitMs = max(50, ms)
            case "--confirm-destructive":
                confirmDestructive = true
            case "--no-inspect":
                inspectAfter = false
            default:
                queryParts.append(args[i])
            }
            i += 1
        }

        let query = queryParts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            throw CLIError.usage("Usage: e7ctl click-text <label> [--region x,y,w,h] [--wait-ms <ms>] [--confirm-destructive] [--no-inspect]")
        }
        if !confirmDestructive && isDestructiveLabel(query) {
            throw CLIError.readOnly("Refused to click destructive label '\(query)' without --confirm-destructive.")
        }

        let (image, info) = try await captureLatestWindow(windowTitle: windowTitle)
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)

        let candidates = tokens.filter { token in
            if let region {
                guard token.rect.midX >= region.minX, token.rect.midX <= region.maxX,
                      token.rect.midY >= region.minY, token.rect.midY <= region.maxY
                else { return false }
            }
            return GameScreenParsers.normalizeOCRText(token.text)
                .localizedCaseInsensitiveContains(query)
        }

        guard let target = candidates.first(where: {
            GameScreenParsers.normalizeOCRText($0.text)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare(query) == .orderedSame
        }) ?? candidates.first else {
            throw CLIError.notFound("Text '\(query)' not found on current screen.")
        }

        if !confirmDestructive && isDestructiveLabel(target.text) {
            throw CLIError.readOnly("Refused to click matched destructive text '\(target.text)' without --confirm-destructive.")
        }

        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.click(normalized: target.rect.center, in: info.frame)
        try await Task.sleep(for: .milliseconds(waitMs))

        if inspectAfter {
            let (afterImage, _) = try await captureLatestWindow(windowTitle: windowTitle)
            let afterTokens = try VisionOCR.recognizeText(in: afterImage, accurate: true)
            try printJSON(GameScreenParsers.inspect(tokens: afterTokens, image: afterImage))
        } else {
            struct ClickedTextJSON: Encodable { let clickedText: String }
            try printJSON(ClickedTextJSON(clickedText: target.text))
        }
    }

    private static func handleDrag(args: [String], windowTitle: String) async throws {
        try requireInputPermissionsAndFailsafe()

        var positional: [String] = []
        var waitMs = 350

        var i = 0
        while i < args.count {
            if args[i] == "--wait-ms" {
                i += 1
                guard i < args.count, let ms = Int(args[i]) else { throw CLIError.usage("Invalid --wait-ms") }
                waitMs = max(50, ms)
            } else {
                positional.append(args[i])
            }
            i += 1
        }

        guard positional.count == 4,
              let fx = Double(positional[0]),
              let fy = Double(positional[1]),
              let tx = Double(positional[2]),
              let ty = Double(positional[3])
        else {
            throw CLIError.usage("Usage: e7ctl drag <fromX> <fromY> <toX> <toY> [--wait-ms <ms>]")
        }

        guard let info = try await WindowCapture.findTargetWindow(titleContains: windowTitle) else {
            throw WindowCaptureError.windowNotFound(windowTitle)
        }

        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.drag(
            from: NormalizedPoint(x: fx, y: fy),
            to: NormalizedPoint(x: tx, y: ty),
            in: info.frame
        )
        try await Task.sleep(for: .milliseconds(waitMs))

        struct DragJSON: Encodable { let fromX: Double; let fromY: Double; let toX: Double; let toY: Double }
        try printJSON(DragJSON(fromX: fx, fromY: fy, toX: tx, toY: ty))
    }

    private static func handleSelectSlot(args: [String], windowTitle: String) async throws {
        try requireInputPermissionsAndFailsafe()

        var positional: [String] = []
        var saveCardPath: String?

        var i = 0
        while i < args.count {
            if args[i] == "--save-card" {
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing path for --save-card") }
                saveCardPath = args[i]
            } else {
                positional.append(args[i])
            }
            i += 1
        }

        guard positional.count == 3,
              let row = Int(positional[1]),
              let col = Int(positional[2])
        else {
            throw CLIError.usage("Usage: e7ctl select-slot <inventory|manage> <row> <col> [--save-card <path>]")
        }

        let screenArg = positional[0]
        let point: NormalizedPoint
        let cropKind: GameScreenKind

        switch screenArg {
        case "inventory":
            guard (0..<4).contains(row), (0..<5).contains(col) else {
                throw CLIError.usage("Inventory slot out of bounds (row 0..3, col 0..4).")
            }
            point = NormalizedPoint(x: 0.155 + Double(col) * 0.1075, y: 0.335 + Double(row) * 0.165)
            cropKind = .inventory
        case "manage", "manageEquipment":
            guard (0..<3).contains(row), (0..<8).contains(col) else {
                throw CLIError.usage("Manage Equipment slot out of bounds (row 0..2, col 0..7).")
            }
            point = NormalizedPoint(x: 0.495 + Double(col) * 0.064, y: 0.475 + Double(row) * 0.175)
            cropKind = .manageEquipment
        default:
            throw CLIError.usage("Unknown grid screen '\(screenArg)'. Use 'inventory' or 'manage'.")
        }

        guard let info = try await WindowCapture.findTargetWindow(titleContains: windowTitle) else {
            throw WindowCaptureError.windowNotFound(windowTitle)
        }
        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.click(normalized: point, in: info.frame)
        try await Task.sleep(for: .milliseconds(250))

        let (afterImage, _) = try await captureLatestWindow(windowTitle: windowTitle)
        let tokens = try VisionOCR.recognizeText(in: afterImage, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: afterImage)

        if let path = saveCardPath, let crop = cardCropRect(for: cropKind) {
            let encoded = try ImageEncoding.cropAndEncodeJPEG(cgImage: afterImage, crop: crop, maxWidth: 700)
            try encoded.data.write(to: URL(fileURLWithPath: path))
        }

        try printJSON(inspection.equipmentCard ?? EquipmentCard(sourceScreen: cropKind))
    }

    private static func handleEnhanceOnce(args: [String], windowTitle: String) async throws {
        try requireInputPermissionsAndFailsafe()

        var confirm = false
        var waitMs = 1400

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--confirm":
                confirm = true
            case "--wait-ms":
                i += 1
                guard i < args.count, let ms = Int(args[i]) else { throw CLIError.usage("Invalid --wait-ms") }
                waitMs = max(400, ms)
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for enhance-once")
            }
            i += 1
        }

        guard confirm else {
            throw CLIError.readOnly("Refused: 'e7ctl enhance-once' requires --confirm.")
        }

        let (beforeImage, info) = try await captureLatestWindow(windowTitle: windowTitle)
        let beforeTokens = try VisionOCR.recognizeText(in: beforeImage, accurate: true)
        let beforeInspection = GameScreenParsers.inspect(tokens: beforeTokens, image: beforeImage)

        guard beforeInspection.screen == .enhanceEquipment,
              let beforeEnhance = beforeInspection.enhanceState
        else {
            throw CLIError.unsupportedScreen("Current screen is \(beforeInspection.screen.rawValue); open Enhance Equipment first.")
        }

        let autoSelectPt = beforeEnhance.autoSelectButton?.center ?? NormalizedPoint(x: 0.77, y: 0.92)
        let enhancePt = beforeEnhance.enhanceButton?.center ?? NormalizedPoint(x: 0.54, y: 0.92)

        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.click(normalized: autoSelectPt, in: info.frame)
        try await Task.sleep(for: .milliseconds(350))
        try await InputController.click(normalized: enhancePt, in: info.frame)
        try await Task.sleep(for: .milliseconds(waitMs))

        let (afterImage, _) = try await captureLatestWindow(windowTitle: windowTitle)
        let afterTokens = try VisionOCR.recognizeText(in: afterImage, accurate: true)
        let afterInspection = GameScreenParsers.inspect(tokens: afterTokens, image: afterImage)

        struct EnhanceDelta: Encodable {
            let before: EnhanceScreenState
            let after: EnhanceScreenState?
        }
        try printJSON(EnhanceDelta(before: beforeEnhance, after: afterInspection.enhanceState))
    }

    // MARK: - Swap Preview, History, Scanners, Roller, Shop Reroll

    private static func handleReadSwapPreview(windowTitle: String) async throws {
        let (image, _) = try await captureLatestWindow(windowTitle: windowTitle)
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)
        guard let preview = inspection.swapPreview else {
            throw CLIError.notFound("No Manage Equipment swap preview detected on screen (\(inspection.screen.rawValue)).")
        }
        try printJSON(preview)
    }

    private static func handleHistory(args: [String]) throws {
        var csvPath: String?
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--csv":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing path for --csv") }
                csvPath = args[i]
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for history")
            }
            i += 1
        }

        let summary = SessionHistoryStore.summary()
        if let csvPath {
            let csv = SessionHistoryStore.exportCSV(records: summary.sessions)
            try Data(csv.utf8).write(to: URL(fileURLWithPath: csvPath), options: .atomic)
            struct ExportJSON: Encodable { let csvPath: String; let sessionCount: Int }
            try printJSON(ExportJSON(csvPath: csvPath, sessionCount: summary.sessions.count))
        } else {
            try printJSON(summary)
        }
    }

    private static func handleScanInventory(args: [String], windowTitle: String) async throws {
        var maxCount = 20
        var screenKind: GameScreenKind?
        var outPath: String?

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--count":
                i += 1
                guard i < args.count, let c = Int(args[i]), c > 0 else { throw CLIError.usage("Invalid --count") }
                maxCount = c
            case "--screen":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing value for --screen") }
                if args[i] == "inventory" { screenKind = .inventory }
                else if args[i] == "manage" || args[i] == "manageEquipment" { screenKind = .manageEquipment }
                else { throw CLIError.usage("Unknown screen '\(args[i])' (use inventory|manage)") }
            case "--out":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing path for --out") }
                outPath = args[i]
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for scan-inventory")
            }
            i += 1
        }

        let report = try await InventoryScanner.scan(
            windowTitle: windowTitle,
            expectedScreen: screenKind,
            maxCount: maxCount,
            onProgress: { msg in FileHandle.standardError.write(Data("[e7ctl] \(msg)\n".utf8)) }
        )

        if let outPath {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(report).write(to: URL(fileURLWithPath: outPath), options: .atomic)
        }
        try printJSON(report)
    }

    private static func handleScanHeroes(args: [String], windowTitle: String) async throws {
        var maxCount = 20
        var outPath: String?

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--count":
                i += 1
                guard i < args.count, let c = Int(args[i]), c > 0 else { throw CLIError.usage("Invalid --count") }
                maxCount = c
            case "--out":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing path for --out") }
                outPath = args[i]
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for scan-heroes")
            }
            i += 1
        }

        let report = try await HeroRosterScanner.scan(
            windowTitle: windowTitle,
            maxCount: maxCount,
            onProgress: { msg in FileHandle.standardError.write(Data("[e7ctl] \(msg)\n".utf8)) }
        )

        if let outPath {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(report).write(to: URL(fileURLWithPath: outPath), options: .atomic)
        }
        try printJSON(report)
    }

    private static func handleRollGear(args: [String], windowTitle: String) async throws {
        var policy = GearRollPolicy()
        var confirm = false

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--mode":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing --mode (speed|score)") }
                policy.mode = args[i].lowercased().hasPrefix("score") ? .scoreCheck : .speedCheck
            case "--target":
                i += 1
                guard i < args.count, let lvl = Int(args[i]), (3...15).contains(lvl) else {
                    throw CLIError.usage("Invalid --target (3..15)")
                }
                policy.targetEnhanceLevel = lvl
            case "--max-steps":
                i += 1
                guard i < args.count, let s = Int(args[i]), s > 0 else { throw CLIError.usage("Invalid --max-steps") }
                policy.maxSteps = s
            case "--min-gold":
                i += 1
                guard i < args.count, let g = Int(args[i]) else { throw CLIError.usage("Invalid --min-gold") }
                policy.minGold = g
            case "--confirm":
                confirm = true
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for roll-gear")
            }
            i += 1
        }

        guard confirm else {
            throw CLIError.readOnly("Refused: 'e7ctl roll-gear' requires --confirm.")
        }

        let report = try await GearRoller.runLive(
            windowTitle: windowTitle,
            policy: policy,
            onLog: { msg in FileHandle.standardError.write(Data("[e7ctl] \(msg)\n".utf8)) }
        )
        try printJSON(report)
    }

    private static func handleRerollShop(args: [String], windowTitle: String) async throws {
        var cfg = RerollConfig(windowTitleContains: windowTitle)
        var confirm = false

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--max-skystones":
                i += 1
                guard i < args.count, let ss = Int(args[i]), ss >= 0 else { throw CLIError.usage("Invalid --max-skystones") }
                cfg.maxSkystones = ss
            case "--min-gold":
                i += 1
                guard i < args.count, let g = Int(args[i]) else { throw CLIError.usage("Invalid --min-gold") }
                cfg.minGold = g
            case "--no-covenant":
                cfg.buyCovenant = false
            case "--no-mystic":
                cfg.buyMystic = false
            case "--friendship":
                cfg.buyFriendship = true
            case "--scroll":
                i += 1
                guard i < args.count else { throw CLIError.usage("Missing --scroll (drag|wheel)") }
                cfg.scrollMethod = args[i] == "wheel" ? .wheel : .drag
            case "--confirm":
                confirm = true
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for reroll-shop")
            }
            i += 1
        }

        guard confirm else {
            throw CLIError.readOnly("Refused: 'e7ctl reroll-shop' requires --confirm.")
        }

        let record = try await RerollEngine.runHeadless(config: cfg) { msg in
            FileHandle.standardError.write(Data("[e7ctl] \(msg)\n".utf8))
        }
        try printJSON(record)
    }

    private static func handleRunEpisode(args: [String], windowTitle: String) async throws {
        var cfg = EpisodeRunConfig()
        var confirm = false

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--max-stages":
                i += 1
                guard i < args.count, let n = Int(args[i]), n > 0 else {
                    throw CLIError.usage("Invalid --max-stages")
                }
                cfg.maxStages = n
            case "--min-energy":
                i += 1
                guard i < args.count, let e = Int(args[i]), e >= 0 else {
                    throw CLIError.usage("Invalid --min-energy")
                }
                cfg.minEnergy = e
            case "--no-skip-story":
                cfg.skipStory = false
            case "--stage-timeout":
                i += 1
                guard i < args.count, let t = Double(args[i]), t > 10 else {
                    throw CLIError.usage("Invalid --stage-timeout")
                }
                cfg.stageTimeoutSeconds = t
            case "--confirm":
                confirm = true
            default:
                throw CLIError.usage("Unknown flag '\(args[i])' for run-episode")
            }
            i += 1
        }

        guard confirm else {
            throw CLIError.readOnly("Refused: 'e7ctl run-episode' requires --confirm.")
        }

        let report = try await EpisodeRunner.runLive(
            windowTitle: windowTitle,
            config: cfg,
            onLog: { msg in FileHandle.standardError.write(Data("[e7ctl] \(msg)\n".utf8)) }
        )
        try printJSON(report)
    }

    // MARK: - Helpers

    private static func captureLatestWindow(windowTitle: String) async throws -> (CGImage, WindowInfo) {
        guard WindowCapture.hasScreenRecordingPermission() else {
            throw WindowCaptureError.permissionDenied
        }
        guard let info = try await WindowCapture.findTargetWindow(titleContains: windowTitle) else {
            throw WindowCaptureError.windowNotFound(windowTitle)
        }
        return try await WindowCapture.captureWindow(windowID: info.windowID, titleFallback: windowTitle)
    }

    private static func requireWriteAccess(readOnly: Bool, command: String) throws {
        if readOnly {
            throw CLIError.readOnly("Command '\(command)' is disabled in --read-only mode.")
        }
    }

    private static func requireInputPermissionsAndFailsafe() throws {
        guard InputController.hasAccessibilityPermission() else {
            throw InputError.accessibilityDenied
        }
        if InputController.isCursorInFailsafeCorner() {
            throw CLIError.failsafeActive
        }
    }

    private static func isDestructiveLabel(_ label: String) -> Bool {
        let lower = GameScreenParsers.normalizeOCRText(label).lowercased()
        return destructiveKeywords.contains { lower.contains($0) }
    }

    private static func parseCrop(_ raw: String) throws -> NormalizedRect {
        let parts = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4 else {
            throw CLIError.usage("Crop must be four comma-separated numbers: x,y,w,h")
        }
        return NormalizedRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
    }

    private static func cardCropRect(for screen: GameScreenKind) -> NormalizedRect? {
        switch screen {
        case .inventory:
            return NormalizedRect(x: 0.72, y: 0.24, width: 0.27, height: 0.73)
        case .enhanceEquipment:
            return NormalizedRect(x: 0.09, y: 0.19, width: 0.27, height: 0.74)
        case .manageEquipment:
            return NormalizedRect(x: 0.02, y: 0.24, width: 0.23, height: 0.72)
        default:
            return nil
        }
    }

    private static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data([0x0A]))
    }

    private static func printHelp() {
        let text = """
        e7ctl - Native CLI bridge for Epic Seven screen inspection and gated automation

        Global flags:
          --window-title <title>   Window match string (default: "Epic Seven")
          --read-only              Disable all mouse/click/drag/enhance commands
          -h, --help               Show this help

        Read commands:
          e7ctl status
          e7ctl inspect [--save-screenshot <path>] [--max-width <int>]
          e7ctl screenshot [--out <path>] [--crop x,y,w,h] [--max-width <int>]
          e7ctl ocr [--crop x,y,w,h] [--fast]
          e7ctl read-hero
          e7ctl read-equipment [--save-card <path>]
          e7ctl read-swap-preview
          e7ctl history [--csv <path>]

        Interactive commands (disabled in --read-only):
          e7ctl focus
          e7ctl click <x> <y> [--wait-ms <ms>] [--confirm-destructive] [--no-inspect]
          e7ctl click-text <label> [--region x,y,w,h] [--wait-ms <ms>] [--confirm-destructive] [--no-inspect]
          e7ctl drag <fromX> <fromY> <toX> <toY> [--wait-ms <ms>]
          e7ctl select-slot <inventory|manage> <row> <col> [--save-card <path>]
          e7ctl scan-inventory [--count 20] [--screen inventory|manage] [--out <path>]
          e7ctl scan-heroes [--count 20] [--out <path>]
          e7ctl enhance-once --confirm [--wait-ms <ms>]
          e7ctl roll-gear --mode <speed|score> --target <3|6|9|12|15> [--max-steps 4] [--min-gold 500000] --confirm
          e7ctl reroll-shop --max-skystones <n> [--min-gold 500000] [--no-covenant] [--no-mystic] [--friendship] [--scroll drag|wheel] --confirm
          e7ctl run-episode [--max-stages 5] [--min-energy 8] [--no-skip-story] [--stage-timeout 240] --confirm

        """
        FileHandle.standardOutput.write(Data(text.utf8))
    }
}

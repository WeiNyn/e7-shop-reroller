import CoreGraphics
import E7Core
import Foundation

/// Executes Epic Seven MCP tools using `E7Core` with read-only and destructive-action guardrails.
final class E7ToolHandler: Sendable {
    let windowTitleContains: String
    let readOnly: Bool

    private static let destructiveKeywords: [String] = [
        "sell", "extract", "transmit", "transmission", "enhance",
        "unequip all", "modify", "confirm", "unlock", "delete", "reset",
    ]

    init(windowTitleContains: String, readOnly: Bool) {
        self.windowTitleContains = windowTitleContains
        self.readOnly = readOnly
    }

    var toolDefinitions: [MCPToolDefinition] {
        [
            MCPToolDefinition(
                name: "e7_window_status",
                description: "Check macOS Screen Recording/Accessibility permissions and find the Epic Seven window bounds.",
                inputSchema: MCPSchema.object()
            ),
            MCPToolDefinition(
                name: "e7_screenshot",
                description: "Capture the Epic Seven window (or a normalized crop) and return a resized JPEG image plus dimensions.",
                inputSchema: MCPSchema.object(properties: [
                    "crop": MCPSchema.cropRect(),
                    "maxWidth": MCPSchema.integer("Max pixel width for returned JPEG (default 1280)."),
                ])
            ),
            MCPToolDefinition(
                name: "e7_ocr",
                description: "Run Apple Vision OCR on the Epic Seven window (or crop) and return normalized text tokens.",
                inputSchema: MCPSchema.object(properties: [
                    "crop": MCPSchema.cropRect(),
                    "accurate": MCPSchema.boolean("Use accurate OCR mode (default true)."),
                ])
            ),
            MCPToolDefinition(
                name: "e7_inspect_screen",
                description: "Capture and parse the current Epic Seven screen into structured JSON (screen kind, currencies, hero stats, equipment card, enhance state, clickable buttons).",
                inputSchema: MCPSchema.object(properties: [
                    "includeScreenshot": MCPSchema.boolean("Also include a resized JPEG screenshot (default false)."),
                ])
            ),
            MCPToolDefinition(
                name: "e7_read_hero",
                description: "Read structured Hero details and stats from Hero Details or Manage Equipment.",
                inputSchema: MCPSchema.object()
            ),
            MCPToolDefinition(
                name: "e7_read_equipment",
                description: "Read the currently selected Equipment card (stats, Equipment Score, computed Fribbels Gear Score, set, and enhance ingredients if on Enhance screen).",
                inputSchema: MCPSchema.object(properties: [
                    "includeCardImage": MCPSchema.boolean("Include a cropped JPEG of the equipment card so you can inspect lock/rarity/set icons visually (default false)."),
                ])
            ),
            MCPToolDefinition(
                name: "e7_focus_window",
                description: "Bring the Epic Seven window to the foreground.",
                inputSchema: MCPSchema.object()
            ),
            MCPToolDefinition(
                name: "e7_click",
                description: "Click a normalized (x, y) coordinate inside the Epic Seven window. Blocked in --read-only mode.",
                inputSchema: MCPSchema.object(
                    properties: [
                        "x": MCPSchema.number("Normalized X [0, 1] from left."),
                        "y": MCPSchema.number("Normalized Y [0, 1] from top."),
                        "waitMs": MCPSchema.integer("Milliseconds to wait after clicking (default 300)."),
                        "confirmDestructive": MCPSchema.boolean("Required true if clicking near destructive controls (Enhance/Modify/Unequip All/Sell/Extract)."),
                        "inspectAfter": MCPSchema.boolean("Return fresh ScreenInspection JSON after clicking (default true)."),
                    ],
                    required: ["x", "y"]
                )
            ),
            MCPToolDefinition(
                name: "e7_click_text",
                description: "Find visible OCR text matching `text` and click its center. Refuses destructive button labels unless confirmDestructive=true.",
                inputSchema: MCPSchema.object(
                    properties: [
                        "text": MCPSchema.string("Case-insensitive text label to locate and click."),
                        "region": MCPSchema.cropRect("Optional normalized region to restrict the text search."),
                        "waitMs": MCPSchema.integer("Milliseconds to wait after clicking (default 350)."),
                        "confirmDestructive": MCPSchema.boolean("Required true for destructive labels (enhance, sell, extract, confirm, modify, etc.)."),
                        "inspectAfter": MCPSchema.boolean("Return fresh ScreenInspection JSON after clicking (default true)."),
                    ],
                    required: ["text"]
                )
            ),
            MCPToolDefinition(
                name: "e7_drag",
                description: "Smoothly drag from (fromX, fromY) to (toX, toY) in normalized window coordinates to scroll lists.",
                inputSchema: MCPSchema.object(
                    properties: [
                        "fromX": MCPSchema.number("Start normalized X [0, 1]."),
                        "fromY": MCPSchema.number("Start normalized Y [0, 1]."),
                        "toX": MCPSchema.number("End normalized X [0, 1]."),
                        "toY": MCPSchema.number("End normalized Y [0, 1]."),
                        "waitMs": MCPSchema.integer("Milliseconds to wait after drag settles (default 350)."),
                    ],
                    required: ["fromX", "fromY", "toX", "toY"]
                )
            ),
            MCPToolDefinition(
                name: "e7_select_grid_slot",
                description: "Click a gear tile at (row, col) in Inventory (5 cols x 4 rows) or Manage Equipment (8 cols x 3 rows) and return the newly selected EquipmentCard.",
                inputSchema: MCPSchema.object(
                    properties: [
                        "screen": MCPSchema.string("Grid layout screen.", enumValues: ["inventory", "manageEquipment"]),
                        "row": MCPSchema.integer("0-based row index."),
                        "col": MCPSchema.integer("0-based column index."),
                        "includeCardImage": MCPSchema.boolean("Include cropped JPEG of the selected card (default false)."),
                    ],
                    required: ["screen", "row", "col"]
                )
            ),
            MCPToolDefinition(
                name: "e7_enhance_once",
                description: "On Enhance Equipment screen, clicks Auto Select and Enhance once (with confirm=true) and returns {before, after} states so you can inspect substat rolls.",
                inputSchema: MCPSchema.object(
                    properties: [
                        "confirm": MCPSchema.boolean("Must be true to execute enhancement."),
                        "waitMs": MCPSchema.integer("Milliseconds to wait for enhance animation (default 1400)."),
                    ],
                    required: ["confirm"]
                )
            ),
            MCPToolDefinition(
                name: "e7_read_swap_preview",
                description: "On Manage Equipment when an unequipped item is selected, returns the middle comparison SwapPreview (new CP, CP delta, and all stat deltas).",
                inputSchema: MCPSchema.object()
            ),
            MCPToolDefinition(
                name: "e7_scan_inventory",
                description: "Sweep tiles across Inventory or Manage Equipment and return an InventoryScanReport with gear scores and keep/speedCheck/rollCandidate/extractOrSell tags.",
                inputSchema: MCPSchema.object(properties: [
                    "screen": MCPSchema.string("Optional screen lock: 'inventory' or 'manageEquipment'."),
                    "count": MCPSchema.integer("Maximum unique gear tiles to scan (default 20)."),
                ])
            ),
            MCPToolDefinition(
                name: "e7_scan_heroes",
                description: "Walk the right-hand Hero Details roster and export unique HeroStats entries into a HeroRosterReport.",
                inputSchema: MCPSchema.object(properties: [
                    "count": MCPSchema.integer("Maximum unique heroes to scan (default 20)."),
                ])
            ),
            MCPToolDefinition(
                name: "e7_roll_gear",
                description: "On Enhance Equipment, roll gear step-by-step until targetEnhanceLevel or until speedCheck/scoreCheck threshold misses (requires confirm=true).",
                inputSchema: MCPSchema.object(
                    properties: [
                        "confirm": MCPSchema.boolean("Must be true to execute enhancement."),
                        "mode": MCPSchema.string("Evaluation mode.", enumValues: ["speedCheck", "scoreCheck"]),
                        "targetEnhanceLevel": MCPSchema.integer("Stop target level (3, 6, 9, 12, or 15; default 9)."),
                        "maxSteps": MCPSchema.integer("Max enhancement steps in this run (default 4)."),
                        "minGold": MCPSchema.integer("Minimum Gold reserve (default 500000)."),
                    ],
                    required: ["confirm"]
                )
            ),
            MCPToolDefinition(
                name: "e7_shop_history",
                description: "Return lifetime Secret Shop reroll statistics (BM/Mystic drop rates) and recent session history.",
                inputSchema: MCPSchema.object()
            ),
        ]
    }

    func callTool(name: String, arguments: [String: JSONValue]) async -> MCPToolResult {
        do {
            switch name {
            case "e7_window_status":
                return try await handleWindowStatus()
            case "e7_screenshot":
                return try await handleScreenshot(args: arguments)
            case "e7_ocr":
                return try await handleOCR(args: arguments)
            case "e7_inspect_screen":
                return try await handleInspectScreen(args: arguments)
            case "e7_read_hero":
                return try await handleReadHero()
            case "e7_read_equipment":
                return try await handleReadEquipment(args: arguments)
            case "e7_read_swap_preview":
                return try await handleReadSwapPreview()
            case "e7_shop_history":
                return try handleShopHistory()
            case "e7_focus_window":
                return try await handleFocusWindow()
            case "e7_click":
                return try await handleClick(args: arguments)
            case "e7_click_text":
                return try await handleClickText(args: arguments)
            case "e7_drag":
                return try await handleDrag(args: arguments)
            case "e7_select_grid_slot":
                return try await handleSelectGridSlot(args: arguments)
            case "e7_enhance_once":
                return try await handleEnhanceOnce(args: arguments)
            case "e7_scan_inventory":
                return try await handleScanInventory(args: arguments)
            case "e7_scan_heroes":
                return try await handleScanHeroes(args: arguments)
            case "e7_roll_gear":
                return try await handleRollGear(args: arguments)
            default:
                return .text("Unknown tool: \(name)", isError: true)
            }
        } catch {
            return .text("Tool \(name) failed: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Read-only Tools

    private func handleWindowStatus() async throws -> MCPToolResult {
        let hasScreen = WindowCapture.hasScreenRecordingPermission()
        let hasAccess = InputController.hasAccessibilityPermission()
        let window = try await WindowCapture.findTargetWindow(titleContains: windowTitleContains)

        let payload: JSONValue = .object([
            "readOnlyMode": .bool(readOnly),
            "screenRecordingPermission": .bool(hasScreen),
            "accessibilityPermission": .bool(hasAccess),
            "windowQuery": .string(windowTitleContains),
            "windowFound": .bool(window != nil),
            "window": window.map { info in
                .object([
                    "windowID": .int(Int(info.windowID)),
                    "title": .string(info.title),
                    "ownerName": .string(info.ownerName),
                    "pid": .int(Int(info.pid)),
                    "x": .double(info.frame.origin.x),
                    "y": .double(info.frame.origin.y),
                    "width": .double(info.frame.width),
                    "height": .double(info.frame.height),
                ])
            } ?? .null,
        ])
        return .text(try encodePrettyJSONValue(payload))
    }

    private func handleScreenshot(args: [String: JSONValue]) async throws -> MCPToolResult {
        let (image, info) = try await captureLatestWindow()
        let crop = parseCropRect(args["crop"])
        let maxWidth = args["maxWidth"]?.intValue ?? 1280
        let jpeg = try ImageEncoding.cropAndEncodeJPEG(cgImage: image, crop: crop, maxWidth: maxWidth)

        let meta = try encodePrettyJSONValue(.object([
            "window": .string(info.displayName),
            "encodedWidth": .int(jpeg.width),
            "encodedHeight": .int(jpeg.height),
            "crop": crop.map {
                .object([
                    "x": .double($0.x), "y": .double($0.y),
                    "width": .double($0.width), "height": .double($0.height),
                ])
            } ?? .null,
        ]))

        return MCPToolResult(content: [
            .text(meta),
            .image(base64Data: jpeg.data.base64EncodedString(), mimeType: "image/jpeg"),
        ])
    }

    private func handleOCR(args: [String: JSONValue]) async throws -> MCPToolResult {
        let (image, _) = try await captureLatestWindow()
        let crop = parseCropRect(args["crop"])
        let accurate = args["accurate"]?.boolValue ?? true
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
        return .text(try encodePrettyJSON(filtered))
    }

    private func handleInspectScreen(args: [String: JSONValue]) async throws -> MCPToolResult {
        let (image, _) = try await captureLatestWindow()
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)
        let json = try encodePrettyJSON(inspection)

        if args["includeScreenshot"]?.boolValue == true {
            let jpeg = try ImageEncoding.cropAndEncodeJPEG(cgImage: image, maxWidth: 1100)
            return MCPToolResult(content: [
                .text(json),
                .image(base64Data: jpeg.data.base64EncodedString(), mimeType: "image/jpeg"),
            ])
        }
        return .text(json)
    }

    private func handleReadHero() async throws -> MCPToolResult {
        let (image, _) = try await captureLatestWindow()
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)

        guard let hero = inspection.heroStats else {
            return .text(
                "No Hero stats panel found on current screen (\(inspection.screen.rawValue)). Open a Hero Details screen or Manage Equipment (without a gear preview card open).",
                isError: true
            )
        }
        return .text(try encodePrettyJSON(hero))
    }

    private func handleReadEquipment(args: [String: JSONValue]) async throws -> MCPToolResult {
        let (image, _) = try await captureLatestWindow()
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)

        guard let card = inspection.equipmentCard else {
            return .text(
                "No equipment detail card detected on current screen (\(inspection.screen.rawValue)). Select a piece in Inventory, Manage Equipment, or Enhance Equipment.",
                isError: true
            )
        }

        let payloadText: String
        if let enhanceState = inspection.enhanceState {
            payloadText = try encodePrettyJSON(enhanceState)
        } else {
            payloadText = try encodePrettyJSON(card)
        }

        if args["includeCardImage"]?.boolValue == true,
           let crop = cardCropRect(for: inspection.screen)
        {
            let jpeg = try ImageEncoding.cropAndEncodeJPEG(cgImage: image, crop: crop, maxWidth: 700)
            return MCPToolResult(content: [
                .text(payloadText),
                .image(base64Data: jpeg.data.base64EncodedString(), mimeType: "image/jpeg"),
            ])
        }
        return .text(payloadText)
    }

    // MARK: - Interactive Tools (Guarded)

    private func handleFocusWindow() async throws -> MCPToolResult {
        try requireWriteAccess()
        guard let info = try await WindowCapture.findTargetWindow(titleContains: windowTitleContains) else {
            throw WindowCaptureError.windowNotFound(windowTitleContains)
        }
        await MainActor.run {
            InputController.focusApp(pid: info.pid)
        }
        return .text("Focused \(info.displayName)")
    }

    private func handleClick(args: [String: JSONValue]) async throws -> MCPToolResult {
        try requireWriteAccess()
        try requireInputPermissionsAndFailsafe()

        guard let x = args["x"]?.doubleValue, let y = args["y"]?.doubleValue,
              x >= 0, x <= 1, y >= 0, y <= 1
        else {
            return .text("`x` and `y` must be numbers in [0, 1].", isError: true)
        }

        let waitMs = max(50, args["waitMs"]?.intValue ?? 300)
        let confirmDestructive = args["confirmDestructive"]?.boolValue ?? false
        let inspectAfter = args["inspectAfter"]?.boolValue ?? true

        let (image, info) = try await captureLatestWindow()
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens)

        if !confirmDestructive {
            if let hitBtn = inspection.buttons.first(where: {
                abs($0.rect.midX - x) <= max(0.06, $0.rect.width * 0.7)
                    && abs($0.rect.midY - y) <= max(0.04, $0.rect.height * 0.9)
                    && isDestructiveLabel($0.label)
            }) {
                return .text(
                    "Refused to click destructive button '\(hitBtn.label)' without confirmDestructive=true.",
                    isError: true
                )
            }
            // Also guard the Inventory trash/extract icons at bottom-right even when icon-only.
            if inspection.screen == .inventory && x >= 0.73 && x <= 0.88 && y >= 0.83 && y <= 0.91 {
                return .text(
                    "Refused to click Inventory delete/extract icon region without confirmDestructive=true.",
                    isError: true
                )
            }
        }

        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.click(normalized: NormalizedPoint(x: x, y: y), in: info.frame)
        try await Task.sleep(for: .milliseconds(waitMs))

        if inspectAfter {
            let (afterImage, _) = try await captureLatestWindow()
            let afterTokens = try VisionOCR.recognizeText(in: afterImage, accurate: true)
            let afterState = GameScreenParsers.inspect(tokens: afterTokens, image: afterImage)
            return .text(try encodePrettyJSON(afterState))
        }
        return .text("Clicked (\(String(format: "%.3f", x)), \(String(format: "%.3f", y)))")
    }

    private func handleClickText(args: [String: JSONValue]) async throws -> MCPToolResult {
        try requireWriteAccess()
        try requireInputPermissionsAndFailsafe()

        guard let query = args["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !query.isEmpty
        else {
            return .text("`text` must be a non-empty string.", isError: true)
        }

        let confirmDestructive = args["confirmDestructive"]?.boolValue ?? false
        if !confirmDestructive && isDestructiveLabel(query) {
            return .text(
                "Refused to click destructive label '\(query)' without confirmDestructive=true.",
                isError: true
            )
        }

        let region = parseCropRect(args["region"])
        let waitMs = max(50, args["waitMs"]?.intValue ?? 350)
        let inspectAfter = args["inspectAfter"]?.boolValue ?? true

        let (image, info) = try await captureLatestWindow()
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
            return .text("Text '\(query)' not found on current screen.", isError: true)
        }

        if !confirmDestructive && isDestructiveLabel(target.text) {
            return .text(
                "Refused to click matched destructive text '\(target.text)' without confirmDestructive=true.",
                isError: true
            )
        }

        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.click(normalized: target.rect.center, in: info.frame)
        try await Task.sleep(for: .milliseconds(waitMs))

        if inspectAfter {
            let (afterImage, _) = try await captureLatestWindow()
            let afterTokens = try VisionOCR.recognizeText(in: afterImage, accurate: true)
            let afterState = GameScreenParsers.inspect(tokens: afterTokens, image: afterImage)
            return .text(try encodePrettyJSON(afterState))
        }
        return .text("Clicked '\(target.text)'")
    }

    private func handleDrag(args: [String: JSONValue]) async throws -> MCPToolResult {
        try requireWriteAccess()
        try requireInputPermissionsAndFailsafe()

        guard let fx = args["fromX"]?.doubleValue,
              let fy = args["fromY"]?.doubleValue,
              let tx = args["toX"]?.doubleValue,
              let ty = args["toY"]?.doubleValue
        else {
            return .text("`fromX`, `fromY`, `toX`, `toY` are required numbers in [0, 1].", isError: true)
        }

        let waitMs = max(50, args["waitMs"]?.intValue ?? 350)
        guard let info = try await WindowCapture.findTargetWindow(titleContains: windowTitleContains) else {
            throw WindowCaptureError.windowNotFound(windowTitleContains)
        }

        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.drag(
            from: NormalizedPoint(x: fx, y: fy),
            to: NormalizedPoint(x: tx, y: ty),
            in: info.frame
        )
        try await Task.sleep(for: .milliseconds(waitMs))
        return .text("Dragged from (\(fx), \(fy)) to (\(tx), \(ty))")
    }

    private func handleSelectGridSlot(args: [String: JSONValue]) async throws -> MCPToolResult {
        try requireWriteAccess()
        try requireInputPermissionsAndFailsafe()

        guard let screen = args["screen"]?.stringValue,
              let row = args["row"]?.intValue,
              let col = args["col"]?.intValue
        else {
            return .text("`screen`, `row`, and `col` are required.", isError: true)
        }

        let point: NormalizedPoint
        let cropKind: GameScreenKind
        switch screen {
        case "inventory":
            guard (0..<4).contains(row), (0..<5).contains(col) else {
                return .text("Inventory slot out of bounds (row 0..3, col 0..4).", isError: true)
            }
            point = NormalizedPoint(x: 0.155 + Double(col) * 0.1075, y: 0.335 + Double(row) * 0.165)
            cropKind = .inventory
        case "manageEquipment":
            guard (0..<3).contains(row), (0..<8).contains(col) else {
                return .text("Manage Equipment slot out of bounds (row 0..2, col 0..7).", isError: true)
            }
            point = NormalizedPoint(x: 0.495 + Double(col) * 0.064, y: 0.475 + Double(row) * 0.175)
            cropKind = .manageEquipment
        default:
            return .text("Unsupported grid screen '\(screen)'. Use 'inventory' or 'manageEquipment'.", isError: true)
        }

        guard let info = try await WindowCapture.findTargetWindow(titleContains: windowTitleContains) else {
            throw WindowCaptureError.windowNotFound(windowTitleContains)
        }
        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.click(normalized: point, in: info.frame)
        try await Task.sleep(for: .milliseconds(250))

        let (afterImage, _) = try await captureLatestWindow()
        let tokens = try VisionOCR.recognizeText(in: afterImage, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: afterImage)

        let json = try encodePrettyJSON(inspection.equipmentCard ?? EquipmentCard(sourceScreen: cropKind))
        if args["includeCardImage"]?.boolValue == true,
           let crop = cardCropRect(for: cropKind)
        {
            let jpeg = try ImageEncoding.cropAndEncodeJPEG(cgImage: afterImage, crop: crop, maxWidth: 700)
            return MCPToolResult(content: [
                .text(json),
                .image(base64Data: jpeg.data.base64EncodedString(), mimeType: "image/jpeg"),
            ])
        }
        return .text(json)
    }

    private func handleEnhanceOnce(args: [String: JSONValue]) async throws -> MCPToolResult {
        try requireWriteAccess()
        try requireInputPermissionsAndFailsafe()

        guard args["confirm"]?.boolValue == true else {
            return .text("Refused: `e7_enhance_once` requires confirm=true.", isError: true)
        }

        let waitMs = max(400, args["waitMs"]?.intValue ?? 1400)
        let (beforeImage, info) = try await captureLatestWindow()
        let beforeTokens = try VisionOCR.recognizeText(in: beforeImage, accurate: true)
        let beforeInspection = GameScreenParsers.inspect(tokens: beforeTokens, image: beforeImage)

        guard beforeInspection.screen == .enhanceEquipment,
              let beforeEnhance = beforeInspection.enhanceState
        else {
            return .text("Current screen is \(beforeInspection.screen.rawValue); open Enhance Equipment first.", isError: true)
        }

        let autoSelectPt = beforeEnhance.autoSelectButton?.center ?? NormalizedPoint(x: 0.77, y: 0.92)
        let enhancePt = beforeEnhance.enhanceButton?.center ?? NormalizedPoint(x: 0.54, y: 0.92)

        await MainActor.run { InputController.focusApp(pid: info.pid) }
        try await InputController.click(normalized: autoSelectPt, in: info.frame)
        try await Task.sleep(for: .milliseconds(350))
        try await InputController.click(normalized: enhancePt, in: info.frame)
        try await Task.sleep(for: .milliseconds(waitMs))

        let (afterImage, _) = try await captureLatestWindow()
        let afterTokens = try VisionOCR.recognizeText(in: afterImage, accurate: true)
        let afterInspection = GameScreenParsers.inspect(tokens: afterTokens, image: afterImage)

        struct EnhanceDelta: Encodable {
            let before: EnhanceScreenState
            let after: EnhanceScreenState?
        }

        return .text(try encodePrettyJSON(EnhanceDelta(before: beforeEnhance, after: afterInspection.enhanceState)))
    }

    private func handleReadSwapPreview() async throws -> MCPToolResult {
        let (image, _) = try await captureLatestWindow()
        let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
        let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)
        guard let preview = inspection.swapPreview else {
            return .text("No Manage Equipment swap preview detected on screen (\(inspection.screen.rawValue)).", isError: true)
        }
        return .text(try encodePrettyJSON(preview))
    }

    private func handleShopHistory() throws -> MCPToolResult {
        .text(try encodePrettyJSON(SessionHistoryStore.summary()))
    }

    private func handleScanInventory(args: [String: JSONValue]) async throws -> MCPToolResult {
        try requireWriteAccess()
        try requireInputPermissionsAndFailsafe()
        let maxCount = max(1, args["count"]?.intValue ?? 20)
        var screenKind: GameScreenKind?
        if let s = args["screen"]?.stringValue {
            if s == "inventory" { screenKind = .inventory }
            else if s == "manageEquipment" || s == "manage" { screenKind = .manageEquipment }
        }
        let report = try await InventoryScanner.scan(
            windowTitle: windowTitleContains,
            expectedScreen: screenKind,
            maxCount: maxCount
        )
        return .text(try encodePrettyJSON(report))
    }

    private func handleScanHeroes(args: [String: JSONValue]) async throws -> MCPToolResult {
        try requireWriteAccess()
        try requireInputPermissionsAndFailsafe()
        let maxCount = max(1, args["count"]?.intValue ?? 20)
        let report = try await HeroRosterScanner.scan(
            windowTitle: windowTitleContains,
            maxCount: maxCount
        )
        return .text(try encodePrettyJSON(report))
    }

    private func handleRollGear(args: [String: JSONValue]) async throws -> MCPToolResult {
        try requireWriteAccess()
        try requireInputPermissionsAndFailsafe()
        guard args["confirm"]?.boolValue == true else {
            return .text("Refused: `e7_roll_gear` requires confirm=true.", isError: true)
        }

        var policy = GearRollPolicy()
        if let m = args["mode"]?.stringValue {
            policy.mode = m == "scoreCheck" ? .scoreCheck : .speedCheck
        }
        if let target = args["targetEnhanceLevel"]?.intValue {
            policy.targetEnhanceLevel = target
        }
        if let steps = args["maxSteps"]?.intValue {
            policy.maxSteps = max(1, steps)
        }
        if let gold = args["minGold"]?.intValue {
            policy.minGold = gold
        }

        let report = try await GearRoller.runLive(windowTitle: windowTitleContains, policy: policy)
        return .text(try encodePrettyJSON(report))
    }

    // MARK: - Helpers

    private func captureLatestWindow() async throws -> (CGImage, WindowInfo) {
        guard WindowCapture.hasScreenRecordingPermission() else {
            throw WindowCaptureError.permissionDenied
        }
        guard let info = try await WindowCapture.findTargetWindow(titleContains: windowTitleContains) else {
            throw WindowCaptureError.windowNotFound(windowTitleContains)
        }
        return try await WindowCapture.captureWindow(windowID: info.windowID, titleFallback: windowTitleContains)
    }

    private func requireWriteAccess() throws {
        if readOnly {
            throw NSError(
                domain: "E7MCPServer",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Server is running in --read-only mode; interactive actions are disabled."]
            )
        }
    }

    private func requireInputPermissionsAndFailsafe() throws {
        guard InputController.hasAccessibilityPermission() else {
            throw InputError.accessibilityDenied
        }
        if InputController.isCursorInFailsafeCorner() {
            throw NSError(
                domain: "E7MCPServer",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Top-left corner mouse failsafe is active; move cursor out of corner to resume."]
            )
        }
    }

    private func isDestructiveLabel(_ label: String) -> Bool {
        let lower = GameScreenParsers.normalizeOCRText(label).lowercased()
        return Self.destructiveKeywords.contains { lower.contains($0) }
    }

    private func parseCropRect(_ value: JSONValue?) -> NormalizedRect? {
        guard let obj = value?.objectValue,
              let x = obj["x"]?.doubleValue,
              let y = obj["y"]?.doubleValue,
              let w = obj["width"]?.doubleValue,
              let h = obj["height"]?.doubleValue
        else {
            return nil
        }
        return NormalizedRect(x: x, y: y, width: w, height: h)
    }

    private func cardCropRect(for screen: GameScreenKind) -> NormalizedRect? {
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

    private func encodePrettyJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }

    private func encodePrettyJSONValue(_ value: JSONValue) throws -> String {
        try encodePrettyJSON(value)
    }
}

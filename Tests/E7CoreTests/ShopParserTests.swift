import Foundation
import Testing
@testable import E7Core

struct ShopParserTests {
    private func token(_ text: String, x: Double, y: Double, w: Double = 0.06, h: Double = 0.03) -> OCRToken {
        OCRToken(
            text: text,
            rect: NormalizedRect(x: x - w * 0.5, y: y - h * 0.5, width: w, height: h)
        )
    }

    @Test func parsesEquipmentOnlyScreenshotGeometry() {
        let tokens: [OCRToken] = [
            token("Epic Seven", x: 0.132, y: 0.041),
            token("- Secret Shop", x: 0.079, y: 0.122),
            token("• 59m left until refresh", x: 0.189, y: 0.830),
            token("Refresh", x: 0.267, y: 0.923),
            token("76,540,447šźš", x: 0.686, y: 0.118),
            token("10,550", x: 0.769, y: 0.120),
            token("Dark Dragon Gem", x: 0.593, y: 0.258),
            token("1/1", x: 0.801, y: 0.288),
            token("Buy", x: 0.852, y: 0.285),
            token("Bright Essence Robe", x: 0.602, y: 0.444),
            token("1/1", x: 0.800, y: 0.474),
            token("Buy", x: 0.851, y: 0.474),
            token("Demon's Exquisite Helm", x: 0.614, y: 0.629),
            token("1/1", x: 0.800, y: 0.659),
            token("Buy", x: 0.852, y: 0.659),
            token("Dark Steel Gauntlet", x: 0.597, y: 0.815),
            token("1/1", x: 0.800, y: 0.848),
            token("Buy", x: 0.851, y: 0.845),
        ]

        let state = ShopParser.parse(tokens: tokens)
        #expect(state.isSecretShop)
        #expect(state.gold == 76_540_447)
        #expect(state.skystones == 10_550)
        #expect(state.refreshButtonRect != nil)
        #expect(abs((state.refreshButtonRect?.midX ?? 0) - 0.267) < 0.001)
        #expect(abs((state.refreshButtonRect?.midY ?? 0) - 0.923) < 0.001)
        #expect(state.detectedRows.isEmpty)
        #expect(state.modalBuyButtonRect == nil)
        #expect(state.modalConfirmButtonRect == nil)
    }

    @Test func matchesCovenantAndMysticToExactRowBuyButtons() {
        let tokens: [OCRToken] = [
            token("Secret Shop", x: 0.08, y: 0.12),
            token("Refresh", x: 0.27, y: 0.92),
            token("Dark Dragon Gem", x: 0.59, y: 0.258),
            token("Buy", x: 0.852, y: 0.285),
            token("Covenant Bookmarks", x: 0.60, y: 0.444),
            token("1/1", x: 0.800, y: 0.474),
            token("Buy", x: 0.851, y: 0.474),
            token("Mystic Medals", x: 0.59, y: 0.629),
            token("1/1", x: 0.800, y: 0.659),
            token("Buy", x: 0.852, y: 0.659),
            token("Dark Steel Gauntlet", x: 0.60, y: 0.815),
            token("Buy", x: 0.851, y: 0.845),
        ]

        let state = ShopParser.parse(tokens: tokens) { _ in true }
        #expect(state.detectedRows.count == 2)

        let cov = state.detectedRows[0]
        #expect(cov.target == .covenantBookmarks)
        #expect(cov.canBuy)
        #expect(abs((cov.buyButtonRect?.midY ?? -1) - 0.474) < 0.001)

        let mystic = state.detectedRows[1]
        #expect(mystic.target == .mysticMedals)
        #expect(mystic.canBuy)
        #expect(abs((mystic.buyButtonRect?.midY ?? -1) - 0.659) < 0.001)
    }

    @Test func skipsAlreadyBoughtRowByStockOrButtonColor() {
        let tokens: [OCRToken] = [
            token("Secret Shop", x: 0.08, y: 0.12),
            token("Refresh", x: 0.27, y: 0.92),
            token("Covenant Bookmarks", x: 0.60, y: 0.258),
            token("0/1", x: 0.800, y: 0.288),
            token("Buy", x: 0.852, y: 0.285),
            token("Covenant Bookmarks", x: 0.60, y: 0.444),
            token("1/1", x: 0.800, y: 0.474),
            token("Buy", x: 0.851, y: 0.474),
            token("Mystic Medals", x: 0.59, y: 0.629),
            token("1/1", x: 0.800, y: 0.659),
            token("Buy", x: 0.852, y: 0.659),
        ]

        let state = ShopParser.parse(tokens: tokens) { rect in
            // Pretend row 3 (Mystic) button is grayed out even if OCR read 1/1.
            abs(rect.midY - 0.659) > 0.02
        }

        #expect(state.detectedRows.count == 3)
        #expect(!state.detectedRows[0].canBuy)
        #expect(state.detectedRows[1].canBuy)
        #expect(!state.detectedRows[2].canBuy)
    }

    @Test func detectsBuyModalSeparatelyFromRowBuyButtons() {
        let tokens: [OCRToken] = [
            token("Secret Shop", x: 0.08, y: 0.12),
            token("Buy", x: 0.852, y: 0.285),
            token("Cancel", x: 0.40, y: 0.68),
            token("Buy", x: 0.59, y: 0.68),
        ]

        let state = ShopParser.parse(tokens: tokens)
        #expect(state.modalCancelButtonRect != nil)
        #expect(state.modalBuyButtonRect != nil)
        #expect(abs((state.modalBuyButtonRect?.midX ?? 0) - 0.59) < 0.001)
        #expect(state.modalConfirmButtonRect == nil)
    }

    @Test func detectsRefreshConfirmModal() {
        let tokens: [OCRToken] = [
            token("Secret Shop", x: 0.08, y: 0.12),
            token("Cancel", x: 0.41, y: 0.66),
            token("Confirm", x: 0.59, y: 0.66),
        ]

        let state = ShopParser.parse(tokens: tokens)
        #expect(state.modalCancelButtonRect != nil)
        #expect(state.modalConfirmButtonRect != nil)
        #expect(state.modalBuyButtonRect == nil)
    }

    @Test func extractIntegerHandlesCommaAndNoise() {
        #expect(ShopParser.extractInteger(from: "76,540,447šźš") == 76_540_447)
        #expect(ShopParser.extractInteger(from: "10,550") == 10_550)
        #expect(ShopParser.extractInteger(from: "520") == 520)
        #expect(ShopParser.extractInteger(from: "Refresh") == nil)
    }
}

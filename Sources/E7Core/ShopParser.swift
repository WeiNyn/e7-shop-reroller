import Foundation

/// Pure, unit-testable parser that converts normalized Vision OCR tokens into a structured `ShopScreenState`.
public enum ShopParser {
    /// Parses OCR tokens from an Epic Seven Secret Shop capture.
    /// - Parameters:
    ///   - tokens: Normalized top-left OCR tokens.
    ///   - buttonGreenChecker: Optional pixel color check for row Buy buttons.
    public static func parse(
        tokens: [OCRToken],
        buttonGreenChecker: ((NormalizedRect) -> Bool)? = nil
    ) -> ShopScreenState {
        let refreshButton = findRefreshButton(in: tokens)
        let isSecretShop = detectSecretShopHeader(in: tokens) || refreshButton != nil
        let (gold, skystones) = parseCurrencies(in: tokens)

        let modalConfirm = findModalConfirmButton(in: tokens)
        let modalBuy = findModalBuyButton(in: tokens)
        let modalCancel = findModalCancelButton(in: tokens)

        let detectedRows = parseTargetRows(
            in: tokens,
            buttonGreenChecker: buttonGreenChecker
        )
        let itemLikeTitles = collectItemLikeTitles(in: tokens)

        return ShopScreenState(
            isSecretShop: isSecretShop,
            gold: gold,
            skystones: skystones,
            refreshButtonRect: refreshButton,
            modalBuyButtonRect: modalBuy,
            modalConfirmButtonRect: modalConfirm,
            modalCancelButtonRect: modalCancel,
            detectedRows: detectedRows,
            allItemLikeTitles: itemLikeTitles
        )
    }

    // MARK: - Screen & Currency

    private static func detectSecretShopHeader(in tokens: [OCRToken]) -> Bool {
        tokens.contains { token in
            let r = token.rect
            guard r.midX < 0.35, r.midY < 0.22 else { return false }
            let lower = token.text.lowercased()
            return lower.contains("secret shop")
        }
    }

    private static func findRefreshButton(in tokens: [OCRToken]) -> NormalizedRect? {
        tokens
            .filter { token in
                let r = token.rect
                guard r.midX >= 0.12, r.midX <= 0.42, r.midY >= 0.84, r.midY <= 0.98 else {
                    return false
                }
                let lower = token.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return lower.contains("refresh")
                    && !lower.contains("until")
                    && !lower.contains("secret")
            }
            .sorted { $0.rect.midX > $1.rect.midX }
            .first?
            .rect
    }

    private static func parseCurrencies(in tokens: [OCRToken]) -> (gold: Int?, skystones: Int?) {
        let candidates: [(midX: Double, value: Int)] = tokens.compactMap { token in
            let r = token.rect
            guard r.midY >= 0.07, r.midY <= 0.18, r.midX >= 0.55, r.midX <= 0.86 else {
                return nil
            }
            guard let value = extractInteger(from: token.text) else { return nil }
            return (r.midX, value)
        }
        .sorted { $0.midX < $1.midX }

        if candidates.count >= 2 {
            return (candidates[0].value, candidates[1].value)
        } else if let only = candidates.first {
            if only.midX < 0.73 {
                return (only.value, nil)
            } else {
                return (nil, only.value)
            }
        }
        return (nil, nil)
    }

    /// Extracts an integer like `76,540,447` or `10,550` even with trailing OCR noise (e.g., `76,540,447šźš`).
    public static func extractInteger(from text: String) -> Int? {
        let pattern = #"\d{1,3}(?:,\d{3})+|\d+"#
        guard let range = text.range(of: pattern, options: .regularExpression) else {
            return nil
        }
        let digitsOnly = text[range].replacingOccurrences(of: ",", with: "")
        return Int(digitsOnly)
    }

    // MARK: - Confirmation Modals

    private static func findModalConfirmButton(in tokens: [OCRToken]) -> NormalizedRect? {
        tokens.first { token in
            let r = token.rect
            guard r.midX >= 0.45, r.midX <= 0.78, r.midY >= 0.50, r.midY <= 0.84 else {
                return false
            }
            let lower = token.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lower == "confirm" || lower.contains("confirm")
        }?.rect
    }

    private static func findModalBuyButton(in tokens: [OCRToken]) -> NormalizedRect? {
        tokens.first { token in
            let r = token.rect
            // Centered modal Buy button sits cleanly left of the right-hand row Buy column (x >= 0.78).
            guard r.midX >= 0.46, r.midX <= 0.74, r.midY >= 0.52, r.midY <= 0.84 else {
                return false
            }
            let lower = token.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lower == "buy"
        }?.rect
    }

    private static func findModalCancelButton(in tokens: [OCRToken]) -> NormalizedRect? {
        tokens.first { token in
            let r = token.rect
            guard r.midX >= 0.22, r.midX <= 0.54, r.midY >= 0.50, r.midY <= 0.84 else {
                return false
            }
            let lower = token.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lower == "cancel"
        }?.rect
    }

    // MARK: - Shop Item Rows

    private static func matchTargetItem(_ text: String) -> TargetItem? {
        let lower = text.lowercased()
        if lower.contains("covenant") && (lower.contains("bookmark") || lower.contains("book")) {
            return .covenantBookmarks
        }
        if lower.contains("mystic") && (lower.contains("medal") || lower.contains("med")) {
            return .mysticMedals
        }
        if lower.contains("friendship") && (lower.contains("bookmark") || lower.contains("book")) {
            return .friendshipBookmarks
        }
        return nil
    }

    private static func parseTargetRows(
        in tokens: [OCRToken],
        buttonGreenChecker: ((NormalizedRect) -> Bool)?
    ) -> [DetectedItemRow] {
        let rowBuyTokens = tokens.filter { token in
            let r = token.rect
            guard r.midX >= 0.78, r.midX <= 0.94, r.midY >= 0.16, r.midY <= 0.98 else {
                return false
            }
            let lower = token.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lower == "buy"
        }

        let titleMatches: [(target: TargetItem, token: OCRToken)] = tokens.compactMap { token in
            let r = token.rect
            guard r.midX >= 0.46, r.midX <= 0.76, r.midY >= 0.16, r.midY <= 0.94 else {
                return nil
            }
            guard let target = matchTargetItem(token.text) else { return nil }
            return (target, token)
        }
        .sorted { $0.token.rect.midY < $1.token.rect.midY }

        var rows: [DetectedItemRow] = []
        for match in titleMatches {
            let titleY = match.token.rect.midY
            // Deduplicate overlapping detections for the same row.
            if rows.contains(where: { $0.target == match.target && abs($0.titleRect.midY - titleY) < 0.05 }) {
                continue
            }

            // Verified layout offset: row Buy button sits ~0.028 below item title center.
            let matchedBuy = rowBuyTokens
                .filter { buyToken in
                    let dy = buyToken.rect.midY - titleY
                    return dy >= -0.025 && dy <= 0.085
                }
                .min { a, b in
                    abs((a.rect.midY - titleY) - 0.030) < abs((b.rect.midY - titleY) - 0.030)
                }

            let referenceY = matchedBuy?.rect.midY ?? (titleY + 0.030)
            let stockToken = tokens.first { token in
                let r = token.rect
                guard r.midX >= 0.74, r.midX <= 0.94, abs(r.midY - referenceY) <= 0.035 else {
                    return false
                }
                let lower = token.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return lower.contains("/1") || lower.contains("sold") || lower.contains("purchased")
            }

            let stockLower = stockToken?.text.lowercased() ?? ""
            let isBoughtByStock = stockLower.contains("0/1")
                || stockLower.contains("o/1")
                || stockLower.contains("sold")
                || stockLower.contains("purchased")

            let isGreen: Bool? = matchedBuy.flatMap { buy in
                buttonGreenChecker?(buy.rect)
            }

            rows.append(
                DetectedItemRow(
                    target: match.target,
                    matchedText: match.token.text,
                    titleRect: match.token.rect,
                    buyButtonRect: matchedBuy?.rect,
                    stockText: stockToken?.text,
                    isAlreadyBought: isBoughtByStock,
                    isButtonGreen: isGreen
                )
            )
        }

        return rows
    }

    private static func collectItemLikeTitles(in tokens: [OCRToken]) -> [String] {
        let ignoredExact: Set<String> = [
            "equipment",
            "consumable",
            "only 1 available",
            "1/1",
            "0/1",
            "buy",
        ]

        return tokens
            .filter { token in
                let r = token.rect
                guard r.midX >= 0.50, r.midX <= 0.75, r.midY >= 0.18, r.midY <= 0.95 else {
                    return false
                }
                let trimmed = token.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = trimmed.lowercased()
                if trimmed.count < 3 || ignoredExact.contains(lower) {
                    return false
                }
                if lower.hasPrefix("only ") && lower.contains("available") {
                    return false
                }
                return true
            }
            .sorted { $0.rect.midY < $1.rect.midY }
            .map(\.text)
    }
}

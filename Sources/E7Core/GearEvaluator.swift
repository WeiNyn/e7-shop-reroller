import Foundation

/// Rule-based triage evaluator for Epic Seven equipment cards.
public enum GearEvaluator {
    public static func evaluate(_ card: EquipmentCard, rules: GearAuditRules = GearAuditRules()) -> GearEvaluation {
        var reasons: [String] = []

        if card.isLocked == true {
            reasons.append("Item is locked")
            return GearEvaluation(tag: .keep, reasons: reasons)
        }
        if card.isEquipped == true {
            reasons.append("Currently equipped on a hero")
            return GearEvaluation(tag: .keep, reasons: reasons)
        }

        let enh = card.enhanceLevel ?? (card.substats.contains(where: { $0.rollCount != nil }) ? 3 : 0)
        let speedVal = card.substats.first(where: { $0.name == "Speed" })?.numericValue ?? 0
        let es = card.equipmentScore
        let gs = card.estimatedGearScore

        if enh >= 12 {
            if let es, es >= rules.keepEnhancedMinScore {
                reasons.append("Enhanced +\(enh) with Equipment Score \(es) (>= \(rules.keepEnhancedMinScore))")
                return GearEvaluation(tag: .keep, reasons: reasons)
            }
            if gs >= 60 {
                reasons.append(String(format: "Enhanced +%d with Gear Score %.1f (>= 60.0)", enh, gs))
                return GearEvaluation(tag: .keep, reasons: reasons)
            }
            reasons.append("Enhanced +\(enh) but low final score (ES \(es.map(String.init) ?? "?"), GS \(String(format: "%.1f", gs)))")
            return GearEvaluation(tag: .extractOrSell, reasons: reasons)
        }

        if enh <= 3 {
            if speedVal >= rules.speedCheckMinSpeed {
                reasons.append("Has Speed \(Int(speedVal)) at +\(enh) — worth speed-checking")
                return GearEvaluation(tag: .speedCheck, reasons: reasons)
            }
            if card.rarity == "Epic" {
                if let es, es >= rules.rollCandidateMinScore {
                    reasons.append("Epic +\(enh) with Equipment Score \(es) (>= \(rules.rollCandidateMinScore))")
                    return GearEvaluation(tag: .rollCandidate, reasons: reasons)
                }
                if gs >= 26 {
                    reasons.append(String(format: "Epic +%d with Gear Score %.1f (>= 26.0)", enh, gs))
                    return GearEvaluation(tag: .rollCandidate, reasons: reasons)
                }
            }
            reasons.append("Low base potential at +\(enh) (no Speed >= \(Int(rules.speedCheckMinSpeed)), ES \(es.map(String.init) ?? "?"))")
            return GearEvaluation(tag: .extractOrSell, reasons: reasons)
        }

        // Mid-enhanced (+4..+11)
        if speedVal >= 10 {
            reasons.append("Mid-enhanced +\(enh) with Speed \(Int(speedVal))")
            return GearEvaluation(tag: .speedCheck, reasons: reasons)
        }
        if let es, es < 55, gs < 42 {
            reasons.append("Mid-enhanced +\(enh) lagging behind (ES \(es), GS \(String(format: "%.1f", gs)))")
            return GearEvaluation(tag: .extractOrSell, reasons: reasons)
        }
        reasons.append("Mid-enhanced +\(enh) still viable to finish rolling")
        return GearEvaluation(tag: .rollCandidate, reasons: reasons)
    }
}

import Foundation
import Testing
@testable import E7Core

struct GameScreenParsersTests {
    private func token(_ text: String, x: Double, y: Double, w: Double = 0.06, h: Double = 0.03) -> OCRToken {
        OCRToken(
            text: text,
            rect: NormalizedRect(x: x - w * 0.5, y: y - h * 0.5, width: w, height: h)
        )
    }

    @Test func parsesInventoryAndSelectedEquipmentCard() {
        let tokens: [OCRToken] = [
            token("Epic Seven", x: 0.128, y: 0.039),
            token("Inventory", x: 0.078, y: 0.121),
            token("64,947,254", x: 0.690, y: 0.118),
            token("5,295", x: 0.770, y: 0.116),
            token("353/400", x: 0.868, y: 0.210),
            token("415 Epic Helmet", x: 0.819, y: 0.319),
            token("Ancient Drake", x: 0.837, y: 0.350),
            token("Mask", x: 0.814, y: 0.376),
            token("A helm decorated with a giant gem infused with an", x: 0.847, y: 0.423),
            token("ancient Dragon's mana.", x: 0.792, y: 0.444),
            token("Health", x: 0.762, y: 0.513),
            token("2,835", x: 0.938, y: 0.515),
            token("Health", x: 0.761, y: 0.562),
            token("17%", x: 0.942, y: 0.564),
            token("Speed", x: 0.761, y: 0.592),
            token("14", x: 0.948, y: 0.592),
            token("Defense", x: 0.766, y: 0.620),
            token("18%", x: 0.943, y: 0.619),
            token("Effectiveness", x: 0.779, y: 0.648),
            token("18%", x: 0.943, y: 0.648),
            token("Equipment Score", x: 0.790, y: 0.691),
            token("107", x: 0.946, y: 0.693),
            token("• Speed Set (0/4)", x: 0.796, y: 0.800),
            token("Unequip", x: 0.774, y: 0.944),
            token("Change", x: 0.838, y: 0.942),
            token("Modify", x: 0.915, y: 0.940),
        ]

        let inspection = GameScreenParsers.inspect(tokens: tokens)
        #expect(inspection.screen == .inventory)
        #expect(inspection.gold == 64_947_254)
        #expect(inspection.skystones == 5_295)
        #expect(inspection.inventoryUsage == "353/400")

        let card = inspection.equipmentCard
        #expect(card != nil)
        #expect(card?.rarity == "Epic")
        #expect(card?.slot == "Helmet")
        #expect(card?.name == "Ancient Drake Mask")
        #expect(card?.mainStat?.name == "Health")
        #expect(card?.mainStat?.numericValue == 2835)
        #expect(card?.substats.count == 4)
        #expect(card?.substats[1].name == "Speed")
        #expect(card?.substats[1].numericValue == 14)
        #expect(card?.equipmentScore == 107)
        #expect(card?.setName == "Speed Set")
        #expect(card?.setProgress == "0/4")
        #expect(card?.isEquipped == true)
        // 17 + 14*2 + 18 + 18 = 81.0 Fribbels-style GS
        #expect(card?.estimatedGearScore == 81.0)
    }

    @Test func parsesEnhanceEquipmentPlus3WithRollsAndIngredients() {
        let tokens: [OCRToken] = [
            token("< Enhance Equipment", x: 0.106, y: 0.123),
            token("64,915,254", x: 0.683, y: 0.123),
            token("5,295", x: 0.767, y: 0.123),
            token("Epic Weapon", x: 0.218, y: 0.230),
            token("Abyss Drake Bonesword", x: 0.259, y: 0.270),
            token("x Attack", x: 0.153, y: 0.374),
            token("160", x: 0.273, y: 0.374),
            token("Attack", x: 0.141, y: 0.443),
            token("8%", x: 0.279, y: 0.443),
            token("Critical Hit Damage (1)", x: 0.183, y: 0.474),
            token("12% (+5%)", x: 0.291, y: 0.477),
            token("Health", x: 0.141, y: 0.506),
            token("7%", x: 0.279, y: 0.506),
            token("Effectiveness", x: 0.161, y: 0.540),
            token("8%", x: 0.279, y: 0.538),
            token("exp 71 / 1,050", x: 0.479, y: 0.594),
            token("Equipment Score", x: 0.169, y: 0.606),
            token("44 (+9)", x: 0.291, y: 0.604),
            token("(* Hit Set (0/2)", x: 0.164, y: 0.655),
            token("Enhancement Powden", x: 0.771, y: 0.287),
            token("290", x: 0.852, y: 0.315),
            token("Lesser Equipment", x: 0.762, y: 0.383),
            token("101", x: 0.852, y: 0.438),
            token("Greater Equipment", x: 0.763, y: 0.506),
            token("177", x: 0.851, y: 0.560),
            token("Epic Equipment Charm", x: 0.772, y: 0.638),
            token("0", x: 0.852, y: 0.675),
            token("Empty", x: 0.406, y: 0.921),
            token("Enhance", x: 0.578, y: 0.919),
            token("Auto Select", x: 0.769, y: 0.921),
        ]

        let inspection = GameScreenParsers.inspect(tokens: tokens)
        #expect(inspection.screen == .enhanceEquipment)

        let enhance = inspection.enhanceState
        #expect(enhance != nil)
        #expect(enhance?.expCurrent == 71)
        #expect(enhance?.expNeeded == 1050)
        #expect(enhance?.ingredients.powderOwned == 290)
        #expect(enhance?.ingredients.lesserCharmOwned == 101)
        #expect(enhance?.ingredients.greaterCharmOwned == 177)
        #expect(enhance?.ingredients.epicCharmOwned == 0)
        #expect(enhance?.autoSelectButton != nil)
        #expect(enhance?.enhanceButton != nil)

        let card = enhance?.equipment
        #expect(card?.rarity == "Epic")
        #expect(card?.slot == "Weapon")
        #expect(card?.name == "Abyss Drake Bonesword")
        #expect(card?.equipmentScore == 44)
        #expect(card?.equipmentScoreDelta == "+9")
        #expect(card?.substats[1].name == "Critical Hit Damage")
        #expect(card?.substats[1].rollCount == 1)
        #expect(card?.substats[1].delta == "+5%")
        #expect(card?.substats[1].numericValue == 12)
    }

    @Test func parsesHeroDetailsAndAllNineStats() {
        let tokens: [OCRToken] = [
            token("< Tamarinne", x: 0.073, y: 0.116),
            token("266/320", x: 0.593, y: 0.112),
            token("64,915,254", x: 0.682, y: 0.114),
            token("5,295", x: 0.762, y: 0.112),
            token("+ 216/250", x: 0.953, y: 0.190),
            token("• Fire P Soul Weaver x Sagittarius", x: 0.178, y: 0.197),
            token("Lv. Max /60", x: 0.121, y: 0.341),
            token("* 107,781", x: 0.113, y: 0.573),
            token("Attack", x: 0.089, y: 0.614),
            token("1703 * 746ł", x: 0.212, y: 0.616),
            token("Defense", x: 0.092, y: 0.644),
            token("1294 ^ 642ł", x: 0.212, y: 0.642),
            token("Health", x: 0.088, y: 0.672),
            token("16947 • 12577", x: 0.214, y: 0.672),
            token("Speed", x: 0.088, y: 0.705),
            token("208 - 97", x: 0.211, y: 0.703),
            token("Critical Hit Chance", x: 0.116, y: 0.733),
            token("29.0% + 14.0%", x: 0.213, y: 0.733),
            token("Critical Hit Damage 150.0%", x: 0.138, y: 0.763),
            token("Effectiveness", x: 0.107, y: 0.789),
            token("81.0%", x: 0.191, y: 0.791),
            token("~ 69.0śąłą", x: 0.232, y: 0.789),
            token("Effect Resistance", x: 0.116, y: 0.819),
            token("97.0%", x: 0.190, y: 0.817),
            token("• 79.0%", x: 0.232, y: 0.817),
            token("Dual Attack Chance", x: 0.115, y: 0.849),
            token("3.0%", x: 0.194, y: 0.849),
            token("• Health Set", x: 0.113, y: 0.890),
            token("Warfare Set", x: 0.127, y: 0.922),
            token("No set effect", x: 0.129, y: 0.953),
            token("Equip All", x: 0.522, y: 0.953),
            token("Unequip All", x: 0.591, y: 0.950),
        ]

        let inspection = GameScreenParsers.inspect(tokens: tokens)
        #expect(inspection.screen == .heroDetails)
        #expect(inspection.energy == "266/320")
        #expect(inspection.heroRosterUsage == "216/250")

        let hero = inspection.heroStats
        #expect(hero?.name == "Tamarinne")
        #expect(hero?.element == "Fire")
        #expect(hero?.heroClass == "Soul Weaver")
        #expect(hero?.zodiac == "Sagittarius")
        #expect(hero?.cp == 107_781)
        #expect(hero?.attack == HeroStatValue(total: 1703, bonus: 746, isPercent: false))
        #expect(hero?.speed == HeroStatValue(total: 208, bonus: 97, isPercent: false))
        #expect(hero?.effectiveness == HeroStatValue(total: 81.0, bonus: 69.0, isPercent: true))
        #expect(hero?.effectResistance == HeroStatValue(total: 97.0, bonus: 79.0, isPercent: true))
        #expect(hero?.activeSets == ["Health Set", "Warfare Set"])
    }

    @Test func parsesManageEquipmentWithCyrillicAndMergedCurrencies() {
        let tokens: [OCRToken] = [
            token("- Manage Equipment", x: 0.103, y: 0.132),
            token("64,915,254 5,295", x: 0.720, y: 0.124),
            token("Еpic", x: 0.127, y: 0.283),
            token("Weapon", x: 0.137, y: 0.310),
            token("Ancient Drake", x: 0.154, y: 0.339),
            token("Bonesword", x: 0.146, y: 0.368),
            token("* Attack", x: 0.084, y: 0.451),
            token("525", x: 0.206, y: 0.451),
            token("Health", x: 0.070, y: 0.511),
            token("8%", x: 0.209, y: 0.511),
            token("Speed", x: 0.070, y: 0.547),
            token("9", x: 0.216, y: 0.543),
            token("Effectiveness", x: 0.091, y: 0.578),
            token("14%", x: 0.205, y: 0.577),
            token("Effect Resistance", x: 0.100, y: 0.609),
            token("29%", x: 0.205, y: 0.609),
            token("Equipment Score", x: 0.100, y: 0.657),
            token("95", x: 0.212, y: 0.657),
            token("* Speed Set (1/4)", x: 0.111, y: 0.723),
            token("Speed increases by 25%.", x: 0.119, y: 0.762),
            token("This item is not equipped.", x: 0.136, y: 0.931),
        ]

        let inspection = GameScreenParsers.inspect(tokens: tokens)
        #expect(inspection.screen == .manageEquipment)
        #expect(inspection.gold == 64_915_254)
        #expect(inspection.skystones == 5_295)
        #expect(inspection.heroStats == nil)

        let card = inspection.equipmentCard
        #expect(card?.rarity == "Epic")
        #expect(card?.slot == "Weapon")
        #expect(card?.name == "Ancient Drake Bonesword")
        #expect(card?.substats.count == 4)
        #expect(card?.estimatedGearScore == 69.0)
        #expect(card?.equipmentScore == 95)
        #expect(card?.setName == "Speed Set")
        #expect(card?.setProgress == "1/4")
        #expect(card?.isEquipped == false)
    }

    @Test func normalizesCyrillicHomoglyphs() {
        #expect(GameScreenParsers.normalizeOCRText("Еpic") == "Epic")
        #expect(GameScreenParsers.normalizeOCRText("CР") == "CP")
    }

    @Test func detectsEpisodeSelectAndSelectSupporterAndTeamPrep() {
        let episodeTokens = [
            token("< Episode 4", x: 0.06, y: 0.11),
            token("Chapter 3. On the Prairie", x: 0.09, y: 0.21),
            token("7. Shadow of Fear", x: 0.11, y: 0.37),
            token("$ 18", x: 0.57, y: 0.11),
            token("56,573,033", x: 0.69, y: 0.11),
            token("5,220", x: 0.77, y: 0.11),
            token("Ready", x: 0.89, y: 0.93),
        ]
        let epInspection = GameScreenParsers.inspect(tokens: episodeTokens)
        #expect(epInspection.screen == .episodeSelect)
        #expect(epInspection.episodeState?.episodeLabel == "Episode 4")
        #expect(epInspection.episodeState?.chapterLabel == "Chapter 3. On the Prairie")
        #expect(epInspection.episodeState?.stageLabel == "7. Shadow of Fear")
        #expect(epInspection.episodeState?.currentEnergy == 18)
        #expect(epInspection.buttons.contains(where: { $0.label == "Ready" }))

        let supporterTokens = [
            token("- Ready", x: 0.05, y: 0.11),
            token("Select Supporter", x: 0.21, y: 0.20),
            token("$ 191/322", x: 0.59, y: 0.11),
            token("Select Team", x: 0.87, y: 0.93),
        ]
        let supInspection = GameScreenParsers.inspect(tokens: supporterTokens)
        #expect(supInspection.screen == .selectSupporter)
        #expect(supInspection.episodeState?.currentEnergy == 191)
        #expect(supInspection.buttons.contains(where: { $0.label == "Select Team" }))

        let teamTokens = [
            token("< Ready", x: 0.05, y: 0.11),
            token("• Team CP", x: 0.19, y: 0.90),
            token("+8/191", x: 0.82, y: 0.93),
            token("Start Quest", x: 0.91, y: 0.93),
        ]
        let teamInspection = GameScreenParsers.inspect(tokens: teamTokens)
        #expect(teamInspection.screen == .teamPrep)
        #expect(teamInspection.episodeState?.energyCost == 8)
        #expect(teamInspection.episodeState?.currentEnergy == 191)
        #expect(teamInspection.buttons.contains(where: { $0.label == "Start Quest" }))
    }

    @Test func detectsStoryBattleClearAndResultsScreens() {
        let storyTokens = [
            token("Sand Wind Plain", x: 0.09, y: 0.12),
            token("Skip >", x: 0.96, y: 0.12),
            token("Are you sure you want to skip the story?", x: 0.50, y: 0.49),
            token("Confirm", x: 0.57, y: 0.66),
        ]
        let storyInspection = GameScreenParsers.inspect(tokens: storyTokens)
        #expect(storyInspection.screen == .storyDialogue)
        #expect(storyInspection.episodeState?.isStorySkipConfirmVisible == true)
        #expect(storyInspection.buttons.contains(where: { $0.label == "Skip" }))
        #expect(storyInspection.buttons.contains(where: { $0.label == "Confirm" }))

        let battleTokens = [
            token("* 1/3", x: 0.10, y: 0.09),
            token("req.", x: 0.66, y: 0.96),
        ]
        let battleInspection = GameScreenParsers.inspect(tokens: battleTokens)
        #expect(battleInspection.screen == .battle)
        #expect(battleInspection.episodeState?.wave == "1/3")
        #expect(battleInspection.episodeState?.isAutoBattlePromptingInput == true)

        let clearTokens = [
            token("* 3/3", x: 0.10, y: 0.09),
            token("CLEAR", x: 0.50, y: 0.65),
            token("Stage Mission", x: 0.50, y: 0.81),
        ]
        let clearInspection = GameScreenParsers.inspect(tokens: clearTokens)
        #expect(clearInspection.screen == .stageClear)

        let resultsTokens = [
            token("Acquired Items", x: 0.92, y: 0.13),
            token("Battle Results", x: 0.82, y: 0.92),
            token("Confirm", x: 0.92, y: 0.92),
        ]
        let resultsInspection = GameScreenParsers.inspect(tokens: resultsTokens)
        #expect(resultsInspection.screen == .battleResults)
        #expect(resultsInspection.buttons.contains(where: { $0.label == "Confirm" }))
    }
}

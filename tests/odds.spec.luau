--!strict
-- Pure-logic spec for rarity data + luck/pity/effective-odds math
-- (T3, agent-board #415; numbers pinned to docs/DESIGN.md #406 s2-s4).
-- Runs headless under Lune; no DataModel dependencies.

local Odds = require("../src/shared/Odds")
local RarityData = require("../src/shared/RarityData")

local NO_PITY = { sinceEpic = 0, sinceLegendary = 0 }

local function approx(actual: number, expected: number, tolerance: number?): boolean
	return math.abs(actual - expected) < (tolerance or 1e-9)
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- RarityData: structural validation + derived income/visuals.
	local valid, problem = RarityData.validate()
	check(valid, "RarityData.validate: " .. tostring(problem))
	check(#RarityData.Bodies == 30, "30 bodies")
	check(RarityData.tierIndex("Common") == 0, "Common index 0")
	check(RarityData.tierIndex("Epic") == 3, "Epic index 3")
	check(RarityData.tierIndex("EventHorizon") == 8, "EventHorizon index 8")
	local eventHorizon = RarityData.bodyById("event-horizon")
	check(eventHorizon ~= nil and eventHorizon.incomePerSecond == 150_000, "Event Horizon income 150k/s")
	check(eventHorizon ~= nil and eventHorizon.diameterStuds == 6, "Event Horizon diameter 6 studs")
	local pebble = RarityData.bodyById("pebble-asteroid")
	check(pebble ~= nil and approx(pebble.incomePerSecond, 0.8), "Pebble Asteroid income 0.8/s")
	check(pebble ~= nil and pebble.diameterStuds == 1.2, "Common diameter 1.2 studs")
	local ringed = RarityData.bodyById("ringed-giant")
	check(ringed ~= nil and ringed.hasRing, "Ringed Giant has ring")
	local ice = RarityData.bodyById("ice-chunk")
	check(ice ~= nil and ice.material == "Glass", "Ice Chunk is Glass")
	check(RarityData.bodyById("nope") == nil, "unknown body is nil")
	check(#RarityData.bodiesInTier("Cosmic") == 3, "3 Cosmic bodies")
	check(RarityData.visualForTier("Epic").material == "Neon", "Epic+ is Neon")
	check(RarityData.visualForTier("Rare").material ~= "Neon", "below Epic is not Neon")

	-- Genre aura language (#498): rings/orbs only grow with rarity and
	-- stay capped, floating titles start at Rare, every accent is bright
	-- enough to read (near-black top-tier bodies included), particles
	-- stay under the 40/s cap. validate() pins the same invariants.
	local previousRings, previousOrbs = 0, 0
	for _, visual in ipairs(RarityData.TierVisuals) do
		check(
			visual.auraRings >= previousRings and visual.auraRings <= 3,
			"aura rings monotonic/capped: " .. visual.tier
		)
		check(visual.orbCount >= previousOrbs and visual.orbCount <= 3, "orbs monotonic/capped: " .. visual.tier)
		check(visual.showFloatingTitle == (visual.index >= 2), "floating title from Rare: " .. visual.tier)
		check(
			math.max(visual.accentColor.r, visual.accentColor.g, visual.accentColor.b) >= 200,
			"accent readable: " .. visual.tier
		)
		check(visual.particleRatePerSecond <= 40, "particle cap: " .. visual.tier)
		previousRings, previousOrbs = visual.auraRings, visual.orbCount
	end
	check(RarityData.visualForTier("Common").auraRings == 0, "common has no aura")
	check(RarityData.visualForTier("EventHorizon").orbCount == 3, "event horizon has three orbs")
	local horizonBody = RarityData.bodyById("event-horizon")
	check(horizonBody ~= nil and horizonBody.accentColor.r >= 200, "event horizon accent is bright, body stays dark")
	check(horizonBody ~= nil and horizonBody.showFloatingTitle, "event horizon carries its title params")

	-- Luck multiplier: 2^(points/10), clamped [0, 40] (#406 s3).
	check(Odds.luckMultiplier(0) == 1, "0 luck = 1x")
	check(Odds.luckMultiplier(10) == 2, "10 luck = 2x")
	check(Odds.luckMultiplier(40) == 16, "40 luck = 16x")
	check(Odds.luckMultiplier(99) == 16, "luck clamps at cap")
	check(Odds.luckMultiplier(-5) == 1, "negative luck clamps to 0")

	-- Base odds (0 luck, no pity): Epic+ 6%, Legendary+ 1.8%, Mythic+ 0.4%.
	check(approx(Odds.chanceAtLeast("Epic", 0, NO_PITY), 6), "base Epic+ 6%")
	check(approx(Odds.chanceAtLeast("Legendary", 0, NO_PITY), 1.8), "base Legendary+ 1.8%")
	check(approx(Odds.chanceAtLeast("Mythic", 0, NO_PITY), 0.4), "base Mythic+ 0.4%")
	check(approx(Odds.chanceAtLeast("Common", 0, NO_PITY), 100), "Common+ is 100%")

	-- Luck table from #406 s3 (Epic+ / Mythic+ at 10/20/40 points).
	check(approx(Odds.chanceAtLeast("Epic", 10, NO_PITY), 7.55, 0.01), "10 luck Epic+ ~7.55%")
	check(approx(Odds.chanceAtLeast("Mythic", 10, NO_PITY), 0.69, 0.01), "10 luck Mythic+ ~0.69%")
	check(approx(Odds.chanceAtLeast("Epic", 20, NO_PITY), 9.6, 0.01), "20 luck Epic+ ~9.60%")
	check(approx(Odds.chanceAtLeast("Mythic", 20, NO_PITY), 1.194, 0.01), "20 luck Mythic+ ~1.194%")
	check(approx(Odds.chanceAtLeast("Epic", 40, NO_PITY), 16.07, 0.01), "40 luck Epic+ ~16.07%")
	check(approx(Odds.chanceAtLeast("Mythic", 40, NO_PITY), 3.574, 0.01), "40 luck Mythic+ ~3.574%")
	local ehAtCap = Odds.chanceAtLeast("EventHorizon", 40, NO_PITY)
	check(approx(100 / ehAtCap, 17_500, 5), "40 luck Event Horizon ~1-in-17,500")
	-- Common-Rare never scale: their relative weights stay base at max luck.
	local capped = Odds.effectiveWeights(40, NO_PITY)
	check(capped[1] == 550_000 and capped[2] == 270_000 and capped[3] == 120_000, "Common-Rare unscaled")

	-- Effective odds: percents and 4-decimal display sum to exactly 100.
	for _, luck in ipairs({ 0, 7, 10, 25, 40 }) do
		local percentTotal = 0
		local displayTotal = 0
		for _, odds in ipairs(Odds.effectiveOdds(luck, NO_PITY)) do
			percentTotal += odds.percent
			displayTotal += odds.displayPercent
		end
		check(approx(percentTotal, 100, 1e-9), "percents sum to 100 at luck " .. luck)
		check(approx(displayTotal, 100, 1e-9), "display percents sum to 100.0000 at luck " .. luck)
	end
	local baseOdds = Odds.effectiveOdds(0, NO_PITY)
	check(approx(baseOdds[9].displayPercent, 0.0001), "Event Horizon displays 0.0001%")
	check(approx(baseOdds[1].displayPercent, 55), "Common displays 55.0000%")

	-- Strike-odds range (#619): disclosed effective odds include the
	-- conditional timing-strike bonus as a no-bonus -> max-bonus
	-- (+5 luck) range from the same effectiveOdds math; each column
	-- sums to exactly 100.0000 and Epic+ rises / Common falls at the
	-- max-bonus end. At the 40-point cap both ends coincide.
	local range = Odds.strikeOddsRange(0, NO_PITY)
	check(range.maxBonusPoints == 5, "strike range max bonus is +5 luck")
	local noBonusTotal = 0
	local maxBonusTotal = 0
	for index, odds in ipairs(range.noBonus) do
		noBonusTotal += odds.displayPercent
		maxBonusTotal += range.maxBonus[index].displayPercent
		check(
			approx(range.maxBonus[index].percent, Odds.effectiveOdds(5, NO_PITY)[index].percent),
			"max-bonus column is effectiveOdds(luck + 5) at tier " .. index
		)
	end
	check(approx(noBonusTotal, 100, 1e-9), "no-bonus column sums to 100.0000")
	check(approx(maxBonusTotal, 100, 1e-9), "max-bonus column sums to 100.0000")
	check(range.maxBonus[4].percent > range.noBonus[4].percent, "perfect strike raises Epic odds")
	check(range.maxBonus[1].percent < range.noBonus[1].percent, "perfect strike lowers Common odds")
	check(range.maxBonus[9].percent > range.noBonus[9].percent, "perfect strike raises Event Horizon odds")
	local cappedRange = Odds.strikeOddsRange(40, NO_PITY)
	check(approx(cappedRange.maxBonus[4].percent, cappedRange.noBonus[4].percent), "at the 40 cap the range collapses")

	-- Soft pity: next roll 29 (sinceEpic 28) no factor; roll 30 factor
	-- 1.25 on Epic+ only; roll 40 factor 1 + 0.25*11 = 3.75.
	local beforeSoft = Odds.effectiveWeights(0, { sinceEpic = 28, sinceLegendary = 28 })
	check(beforeSoft[4] == 42_000, "no soft pity before roll 30")
	local softStart = Odds.effectiveWeights(0, { sinceEpic = 29, sinceLegendary = 29 })
	check(approx(softStart[4], 42_000 * 1.25), "soft pity roll 30 is 1.25x Epic")
	check(softStart[1] == 550_000, "soft pity leaves Common alone")
	local softLate = Odds.effectiveWeights(0, { sinceEpic = 39, sinceLegendary = 39 })
	check(approx(softLate[4], 42_000 * 3.75), "soft pity roll 40 is 3.75x Epic")
	check(
		Odds.chanceAtLeast("Epic", 0, { sinceEpic = 39, sinceLegendary = 39 }) > 6,
		"soft pity raises disclosed Epic+ odds"
	)

	-- Hard pity boundaries: roll 49 not guaranteed, roll 50 guaranteed
	-- Epic+; roll 300 guaranteed Legendary+ (wins over Epic guarantee).
	local epic49 = Odds.effectiveWeights(0, { sinceEpic = 48, sinceLegendary = 48 })
	check(epic49[1] > 0, "roll 49 since Epic is not guaranteed")
	local epic50 = { sinceEpic = 49, sinceLegendary = 49 }
	check(approx(Odds.chanceAtLeast("Epic", 0, epic50), 100), "roll 50 guarantees Epic+")
	check(Odds.effectiveWeights(0, epic50)[3] == 0, "hard pity zeroes Rare")
	check(Odds.rollTier(0, 0, epic50) == "Epic", "guaranteed draw starts at Epic")
	local legendary300 = { sinceEpic = 0, sinceLegendary = 299 }
	check(approx(Odds.chanceAtLeast("Legendary", 0, legendary300), 100), "roll 300 guarantees Legendary+")
	check(Odds.rollTier(0, 0, legendary300) == "Legendary", "guaranteed draw starts at Legendary")
	local both = { sinceEpic = 49, sinceLegendary = 299 }
	check(Odds.rollTier(0, 0, both) == "Legendary", "Legendary guarantee wins over Epic")
	-- DM node EpicPity40: guarantee at roll 40 instead of 50.
	local dm: Odds.OddsOptions = { epicHardPityRolls = 40 }
	check(approx(Odds.chanceAtLeast("Epic", 0, { sinceEpic = 39, sinceLegendary = 39 }, dm), 100), "EpicPity40 at 40")
	check(Odds.effectiveWeights(0, { sinceEpic = 38, sinceLegendary = 38 }, dm)[1] > 0, "EpicPity40 not at 39")

	-- rollTier boundaries at base weights (per 1,000,000).
	check(Odds.rollTier(0, 0, NO_PITY) == "Common", "roll 0 is Common")
	check(Odds.rollTier(0.549999, 0, NO_PITY) == "Common", "roll just under 55% is Common")
	check(Odds.rollTier(0.55, 0, NO_PITY) == "Uncommon", "roll at 55% is Uncommon")
	check(Odds.rollTier(0.94, 0, NO_PITY) == "Epic", "roll at 94% is Epic")
	check(Odds.rollTier(0.9999995, 0, NO_PITY) == "EventHorizon", "top roll is Event Horizon")

	-- pickBody: equal split within tier, boundaries included.
	check(Odds.pickBody("Common", 0).id == "pebble-asteroid", "first Common body")
	check(Odds.pickBody("Common", 0.25).id == "dust-comet", "second Common body at 0.25")
	check(Odds.pickBody("Common", 0.999).id == "rusty-meteoroid", "last Common body")
	check(Odds.pickBody("EventHorizon", 0.5).id == "event-horizon", "only Event Horizon body")

	-- Pity counter transitions.
	local afterCommon = Odds.nextPity({ sinceEpic = 5, sinceLegendary = 9 }, "Common")
	check(afterCommon.sinceEpic == 6 and afterCommon.sinceLegendary == 10, "Common increments both")
	local afterEpic = Odds.nextPity({ sinceEpic = 5, sinceLegendary = 9 }, "Epic")
	check(afterEpic.sinceEpic == 0 and afterEpic.sinceLegendary == 10, "Epic resets Epic only")
	local afterLegendary = Odds.nextPity({ sinceEpic = 5, sinceLegendary = 9 }, "Legendary")
	check(afterLegendary.sinceEpic == 0 and afterLegendary.sinceLegendary == 0, "Legendary resets both")

	-- Guarantee countdowns for the pity bars.
	check(Odds.rollsUntilEpicGuarantee(NO_PITY) == 50, "Epic guarantee in 50 from fresh")
	check(Odds.rollsUntilEpicGuarantee({ sinceEpic = 49, sinceLegendary = 0 }) == 1, "Epic guarantee next roll")
	check(Odds.rollsUntilEpicGuarantee(NO_PITY, dm) == 40, "EpicPity40 countdown is 40")
	check(Odds.rollsUntilLegendaryGuarantee(NO_PITY) == 300, "Legendary guarantee in 300 from fresh")
	check(Odds.rollsUntilLegendaryGuarantee({ sinceEpic = 0, sinceLegendary = 299 }) == 1, "Legendary next roll")

	return checks
end

return run

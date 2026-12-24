--!strict
-- Pure-logic spec for HUD display math (T11, agent-board #417): mock
-- states only. Pins odds disclosure (base = effective at no luck/pity,
-- sums to 100, luck/soft-pity/hard-pity shifts), luck points, income,
-- cooldown floor, and number formatting.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local HudMath = require("../src/gui/HudMath")

local function sumEffective(odds: { HudMath.TierOdds }): number
	local total = 0
	for _, tier in ipairs(odds) do
		total += tier.effectivePercent
	end
	return total
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end
	local function approx(actual: number, expected: number): boolean
		return math.abs(actual - expected) < 1e-6
	end

	-- Fresh state: effective odds equal base odds and sum to 100.
	local state = Types.defaultPlayerState()
	local odds = HudMath.tierOdds(state, Config)
	check(#odds == 9, "nine tiers in odds panel")
	check(approx(sumEffective(odds), 100), "effective odds sum to 100")
	check(approx(odds[1].basePercent, 55) and approx(odds[1].effectivePercent, 55), "Common 55% at base")
	check(approx(odds[9].effectivePercent, 0.0001), "Event Horizon 0.0001% at base")
	check(HudMath.luckPoints(state, Config) == 0, "no luck points fresh")
	check(HudMath.incomePerSecond(state, Config) == 0, "no income with nothing slotted")
	check(HudMath.cooldownSeconds(state, Config) == 1, "base cooldown 1s")

	-- Luck: Telescope 10 = 10 points = 2x multiplier; Epic+ share rises,
	-- Common share falls after renormalization, sum stays 100.
	state.upgrades.telescope = 10
	check(HudMath.luckPoints(state, Config) == 10, "telescope levels are luck points")
	local lucky = HudMath.tierOdds(state, Config)
	check(approx(sumEffective(lucky), 100), "lucky odds sum to 100")
	check(lucky[4].effectivePercent > lucky[4].basePercent, "Epic effective above base with luck")
	check(lucky[1].effectivePercent < lucky[1].basePercent, "Common renormalized down with luck")
	state.upgrades.telescope = 20
	state.lifetime.prestiges = 99
	check(HudMath.luckPoints(state, Config) == 25, "prestige luck capped at +5")
	state.dmTree.LuckPlus2 = 2
	check(HudMath.luckPoints(state, Config) == 29, "DM tree LuckPlus2 ranks add 2 each")

	-- Soft pity from roll 30, hard pity guarantees at 49 / 299.
	local pity = Types.defaultPlayerState()
	pity.pity.sinceEpic = 30
	local soft = HudMath.tierOdds(pity, Config)
	check(soft[4].effectivePercent > soft[4].basePercent, "soft pity lifts Epic")
	pity.pity.sinceEpic = Config.EpicHardPityRolls - 1
	local hardEpic = HudMath.tierOdds(pity, Config)
	check(approx(hardEpic[1].effectivePercent, 0), "hard pity zeroes Common")
	check(approx(hardEpic[3].effectivePercent, 0), "hard pity zeroes Rare")
	check(hardEpic[4].effectivePercent > 0 and approx(sumEffective(hardEpic), 100), "hard pity Epic+ sums to 100")
	pity.pity.sinceLegendary = Config.LegendaryHardPityRolls - 1
	local hardLegendary = HudMath.tierOdds(pity, Config)
	check(approx(hardLegendary[4].effectivePercent, 0), "legendary guarantee zeroes Epic")
	check(hardLegendary[5].effectivePercent > 0, "Legendary guaranteed band nonzero")
	check(approx(sumEffective(hardLegendary), 100), "Legendary+ sums to 100")

	-- Income: slotted pulsar (120 x 1.25) Ringed (x2), Forge 0, DM 0.
	local earner = Types.defaultPlayerState()
	earner.ownedBodies["pulsar"] = { bestMutation = "Ringed", timesRolled = 1 }
	earner.ownedBodies["pebble-asteroid"] = { bestMutation = "None", timesRolled = 1 }
	earner.slottedBodyIds = { "pulsar", "not-a-body" }
	check(approx(HudMath.incomePerSecond(earner, Config), 300), "slotted income with mutation, unknown skipped")
	earner.darkMatter = 1
	check(approx(HudMath.incomePerSecond(earner, Config), 360), "unspent DM adds 20% income")

	-- Cooldown floor and formatting.
	earner.upgrades.rollSpeed = 10
	check(approx(HudMath.cooldownSeconds(earner, Config), Config.MinRollCooldownSeconds), "cooldown floor")
	check(HudMath.formatNumber(999) == "999", "format hundreds")
	check(HudMath.formatNumber(1250) == "1.25K", "format thousands")
	check(HudMath.formatNumber(3400000) == "3.40M", "format millions")

	return checks
end

return run

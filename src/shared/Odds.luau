--!strict
-- Luck / pity / effective-odds math (T3, agent-board #415; numbers from
-- docs/DESIGN.md #406 sections 3-4 via Config.luau). Pure logic shared
-- by the server roll (T5, authoritative) and the client odds panel
-- (display only): both compute from the same functions so disclosed
-- odds are the odds actually rolled. No paid luck or pity, ever.

-- Roblox requires siblings by instance; Lune has no `script` global and
-- requires by relative path. Same modules either way.
local Config = (
	if script then require(script.Parent.Config) else require("./Config")
) :: typeof(require(script.Parent.Config))
local RarityData = (
	if script then require(script.Parent.RarityData) else require("./RarityData")
) :: typeof(require(script.Parent.RarityData))

-- Mirrors Types.RarityTier / Config.TierName (exported module types do
-- not resolve through the conditional require above; keep in sync).
type RarityTier =
	"Common"
	| "Uncommon"
	| "Rare"
	| "Epic"
	| "Legendary"
	| "Mythic"
	| "Cosmic"
	| "Singularity"
	| "EventHorizon"

export type PityState = {
	-- Completed rolls since the last Epic-or-better / Legendary-or-better.
	-- The next roll is number sinceEpic + 1 / sinceLegendary + 1.
	sinceEpic: number,
	sinceLegendary: number,
}

export type OddsOptions = {
	-- Dark Matter node EpicPity40 lowers Epic hard pity 50 -> 40 (#406 s8).
	epicHardPityRolls: number?,
}

export type TierOdds = {
	tier: RarityTier,
	index: number,
	weight: number,
	percent: number,
	-- Rounded to 4 decimals for the odds panel; displayPercents across
	-- tiers sum to exactly 100.0000 (#406 section 3).
	displayPercent: number,
}

local EPIC_INDEX = 3
local LEGENDARY_INDEX = 4

local Odds = {}

-- Luck multiplier 2^(points/10), points clamped to [0, 40] (#406 s3).
-- Sources may sum past the cap late-game; the cap still applies.
function Odds.luckMultiplier(luckPoints: number): number
	local points = math.clamp(luckPoints, 0, Config.MaxLuckPoints)
	return 2 ^ (points / Config.LuckPointsPerDoubling)
end

local function epicHardPity(options: OddsOptions?): number
	if options and options.epicHardPityRolls then
		return options.epicHardPityRolls
	end
	return Config.EpicHardPityRolls
end

-- Effective tier weights for the next roll: base weights, luck scaling
-- for Epic+ (Common-Rare never scale), Epic soft pity from roll 30,
-- then hard pity zeroing tiers below the guarantee. Guaranteed tiers
-- keep their current effective proportions (#406 section 4).
function Odds.effectiveWeights(luckPoints: number, pity: PityState, options: OddsOptions?): { number }
	local multiplier = Odds.luckMultiplier(luckPoints)
	local nextEpicRoll = pity.sinceEpic + 1
	local softPityFactor = 1
	if nextEpicRoll >= Config.EpicSoftPityStartRoll then
		softPityFactor = 1 + Config.EpicSoftPityWeightPerRoll * (nextEpicRoll - (Config.EpicSoftPityStartRoll - 1))
	end

	local weights: { number } = {}
	for index, tier in ipairs(Config.RarityTiers) do
		local tierIndex = index - 1
		local weight = tier.weight
		if tierIndex >= EPIC_INDEX then
			weight *= multiplier ^ ((tierIndex - Config.LuckExponentTierOffset) / Config.LuckExponentDivisor)
			weight *= softPityFactor
		end
		weights[index] = weight
	end

	-- Hard pity: Legendary guarantee is stricter and wins over Epic.
	local guaranteeIndex: number? = nil
	if pity.sinceLegendary + 1 >= Config.LegendaryHardPityRolls then
		guaranteeIndex = LEGENDARY_INDEX
	elseif nextEpicRoll >= epicHardPity(options) then
		guaranteeIndex = EPIC_INDEX
	end
	if guaranteeIndex ~= nil then
		local guarantee = guaranteeIndex
		for index = 1, #weights do
			if index - 1 < guarantee then
				weights[index] = 0
			end
		end
	end
	return weights
end

-- Effective odds per tier for disclosure. displayPercent uses
-- largest-remainder rounding in 0.0001% units so the panel sums to
-- exactly 100.0000% even when Event Horizon is 0.0001%.
function Odds.effectiveOdds(luckPoints: number, pity: PityState, options: OddsOptions?): { TierOdds }
	local weights = Odds.effectiveWeights(luckPoints, pity, options)
	local total = 0
	for _, weight in ipairs(weights) do
		total += weight
	end
	assert(total > 0, "effective weights sum to zero")

	local result: { TierOdds } = {}
	local remainders: { { index: number, remainder: number } } = {}
	local assignedUnits = 0
	for index, tier in ipairs(Config.RarityTiers) do
		local percent = weights[index] / total * 100
		local units = math.floor(percent * 10_000)
		assignedUnits += units
		remainders[index] = { index = index, remainder = percent * 10_000 - units }
		result[index] = {
			tier = tier.name,
			index = index - 1,
			weight = weights[index],
			percent = percent,
			displayPercent = units / 10_000,
		}
	end
	table.sort(remainders, function(a: { index: number, remainder: number }, b: { index: number, remainder: number })
		return a.remainder > b.remainder
	end)
	local leftover = 1_000_000 - assignedUnits
	for i = 1, leftover do
		local entry = result[remainders[i].index]
		entry.displayPercent += 0.0001
	end
	return result
end

export type StrikeOddsRange = {
	-- Effective odds with no timing-strike bonus (MISS / timeout).
	noBonus: { TierOdds },
	-- Effective odds at the maximum strike bonus (perfect centre
	-- strike, +Config.ForgeMaxLuckBonusPoints one-roll luck, the
	-- 40-point cap still applying inside effectiveOdds).
	maxBonus: { TierOdds },
	maxBonusPoints: number,
}

-- True effective-odds range for the next roll including the
-- conditional timing-strike bonus (agent-board #619; AGENTS.md
-- disclosure): the strike adds 0..maxBonusPoints one-roll luck
-- depending on accuracy, so the odds actually rolled lie between
-- noBonus and maxBonus (in-between strikes scale between them).
-- Both ends come from effectiveOdds -- the same math the server
-- rolls with -- so each column's displayPercents sum to exactly
-- 100.0000 and the panel/Index can disclose both ends.
function Odds.strikeOddsRange(luckPoints: number, pity: PityState, options: OddsOptions?): StrikeOddsRange
	return {
		noBonus = Odds.effectiveOdds(luckPoints, pity, options),
		maxBonus = Odds.effectiveOdds(luckPoints + Config.ForgeMaxLuckBonusPoints, pity, options),
		maxBonusPoints = Config.ForgeMaxLuckBonusPoints,
	}
end

-- Percent chance the next roll is `tier` or better.
function Odds.chanceAtLeast(tier: RarityTier, luckPoints: number, pity: PityState, options: OddsOptions?): number
	local minIndex = RarityData.tierIndex(tier)
	local total = 0
	for _, odds in ipairs(Odds.effectiveOdds(luckPoints, pity, options)) do
		if odds.index >= minIndex then
			total += odds.percent
		end
	end
	return total
end

-- Draw a tier from effective weights. `random01` is server-supplied in
-- [0, 1); injected so tests pin exact boundaries.
function Odds.rollTier(random01: number, luckPoints: number, pity: PityState, options: OddsOptions?): RarityTier
	assert(random01 >= 0 and random01 < 1, "random01 must be in [0, 1)")
	local weights = Odds.effectiveWeights(luckPoints, pity, options)
	local total = 0
	for _, weight in ipairs(weights) do
		total += weight
	end
	local target = random01 * total
	local cumulative = 0
	for index, tier in ipairs(Config.RarityTiers) do
		cumulative += weights[index]
		if target < cumulative then
			return tier.name
		end
	end
	return Config.RarityTiers[#Config.RarityTiers].name
end

-- Draw a body within a tier: equally likely (#406 section 2).
function Odds.pickBody(tier: RarityTier, random01: number)
	assert(random01 >= 0 and random01 < 1, "random01 must be in [0, 1)")
	local bodies = RarityData.bodiesInTier(tier)
	local index = math.floor(random01 * #bodies) + 1
	return bodies[index]
end

-- Pity counters after a roll. Counters reset only by hitting their
-- tier — never by prestige, events, or logout (#406 section 4).
function Odds.nextPity(pity: PityState, rolledTier: RarityTier): PityState
	local index = RarityData.tierIndex(rolledTier)
	return {
		sinceEpic = if index >= EPIC_INDEX then 0 else pity.sinceEpic + 1,
		sinceLegendary = if index >= LEGENDARY_INDEX then 0 else pity.sinceLegendary + 1,
	}
end

-- Rolls remaining until the guarantee, counting the guaranteed roll
-- itself: 1 means the next roll is guaranteed.
function Odds.rollsUntilEpicGuarantee(pity: PityState, options: OddsOptions?): number
	return math.max(1, epicHardPity(options) - pity.sinceEpic)
end

function Odds.rollsUntilLegendaryGuarantee(pity: PityState): number
	return math.max(1, Config.LegendaryHardPityRolls - pity.sinceLegendary)
end

return Odds

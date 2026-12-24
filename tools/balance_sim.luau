--!strict
-- Headless balance simulation (agent-board #484; targets docs/DESIGN.md
-- #406 section 1 + appendix). Greedy bot over the real pure modules --
-- RollCore.performRoll, Economy.tick, Upgrades.purchase,
-- Prestige.preview -- so the simulated pacing is the shipped pacing,
-- Config numbers included. Bot: auto-roll at cooldown, always buy the
-- cheapest affordable upgrade, auto-slot as the server does; no
-- prestige, offline, events, DM tree, passes, or shard crafting (not
-- implemented yet), so real pacing with those is slightly faster.
-- Run: lune run tools/balance_sim.luau
-- Re-run whenever Config rarity/economy numbers change and update the
-- DESIGN appendix table in the same PR.

local Config = require("../src/shared/Config")
local RarityData = require("../src/shared/RarityData")
local Types = require("../src/shared/Types")
local RollCore = require("../src/server/RollCore")
local Economy = require("../src/server/Economy")
local Upgrades = require("../src/server/Upgrades")
local Prestige = require("../src/server/Prestige")

local process = require("@lune/process")
-- Optional seed count: lune run tools/balance_sim.luau 100
local SEEDS = tonumber(process.args[1]) or 20
local HOURS = 2
local TRACKS: { Upgrades.TrackName } = { "RollSpeed", "Telescope", "Forge", "OrbitSlots" }
local MARKS_MINUTES = { 10, 20, 30, 45, 60, 90, 120 }

type Result = {
	firstMinutes: { [string]: number },
	snapshotLifetime: { [number]: number },
	snapshotIncome: { [number]: number },
	lifetime: number,
	rolls: number,
	bodies: number,
	shards: number,
	hardEpicPity: number,
	hardLegendaryPity: number,
	softPityRolls: number,
}

-- xorshift32: deterministic across Lune versions, unlike math.random.
local function rng(seed: number): () -> number
	local state = bit32.band(seed * 2654435761, 0xFFFFFFFF)
	if state == 0 then
		state = 1
	end
	return function(): number
		state = bit32.bxor(state, bit32.lshift(state, 13))
		state = bit32.bxor(state, bit32.rshift(state, 17))
		state = bit32.bxor(state, bit32.lshift(state, 5))
		return state / 4294967296
	end
end

local function simulate(seed: number, pityEnabled: boolean): Result
	local random01 = rng(seed)
	local state = Types.defaultPlayerState()
	local result: Result = {
		firstMinutes = {},
		snapshotLifetime = {},
		snapshotIncome = {},
		lifetime = 0,
		rolls = 0,
		bodies = 0,
		shards = 0,
		hardEpicPity = 0,
		hardLegendaryPity = 0,
		softPityRolls = 0,
	}
	local elapsed = 0
	local endSeconds = HOURS * 3600
	while elapsed < endSeconds do
		local cooldown = RollCore.cooldownSeconds(state)
		Economy.tick(state, Config, cooldown)
		elapsed += cooldown
		if not pityEnabled then
			-- Ablation: zeroing the counters before every roll disables
			-- soft and hard pity without touching the roll code.
			state.pity = { sinceEpic = 0, sinceLegendary = 0 }
		end
		if state.pity.sinceLegendary + 1 >= Config.LegendaryHardPityRolls then
			result.hardLegendaryPity += 1
		elseif state.pity.sinceEpic + 1 >= Config.EpicHardPityRolls then
			result.hardEpicPity += 1
		end
		if state.pity.sinceEpic + 1 >= Config.EpicSoftPityStartRoll then
			result.softPityRolls += 1
		end
		local outcome = RollCore.performRoll(state, {
			tier = random01(),
			body = random01(),
			mutation = random01(),
		})
		-- outcome.tier is plain string in RollCore.RollOutcome; the
		-- roll only ever produces a RarityData.RarityTier name.
		local tierIndex = RarityData.tierIndex(outcome.tier :: RarityData.RarityTier)
		for _, tier in ipairs(Config.RarityTiers) do
			if tierIndex >= RarityData.tierIndex(tier.name) and result.firstMinutes[tier.name] == nil then
				result.firstMinutes[tier.name] = elapsed / 60
			end
		end
		-- Cheapest affordable upgrade, repeatedly (appendix greedy bot).
		while true do
			local cheapestTrack: Upgrades.TrackName? = nil
			local cheapestCost = math.huge
			for _, track in ipairs(TRACKS) do
				local cost = Upgrades.costForNextLevel(state, Config, track)
				if cost ~= nil and cost <= state.stardust and cost < cheapestCost then
					cheapestTrack = track
					cheapestCost = cost
				end
			end
			if cheapestTrack == nil then
				break
			end
			local bought = Upgrades.purchase(state, Config, cheapestTrack)
			assert(bought.ok, "greedy purchase failed")
		end
		if result.firstMinutes.Prestige == nil and Prestige.preview(state, Config).canPrestige then
			result.firstMinutes.Prestige = elapsed / 60
		end
		for _, mark in ipairs(MARKS_MINUTES) do
			if result.snapshotLifetime[mark] == nil and elapsed >= mark * 60 then
				result.snapshotLifetime[mark] = state.lifetime.stardustThisRun
				result.snapshotIncome[mark] = Economy.incomePerSecond(state, Config)
			end
		end
	end
	result.lifetime = state.lifetime.stardustThisRun
	result.rolls = state.lifetime.rolls
	result.shards = state.shards
	for _ in pairs(state.indexDiscoveries) do
		result.bodies += 1
	end
	return result
end

local function median(values: { number }): number
	local sorted = table.clone(values)
	table.sort(sorted)
	local mid = #sorted // 2
	if #sorted % 2 == 1 then
		return sorted[mid + 1]
	end
	return (sorted[mid] + sorted[mid + 1]) / 2
end

local function collect(results: { Result }, pick: (Result) -> number?): { number }
	local values: { number } = {}
	for _, result in ipairs(results) do
		local value = pick(result)
		if value ~= nil then
			table.insert(values, value)
		end
	end
	return values
end

local function report(label: string, results: { Result })
	print(string.format("### %s (%d seeds x %dh, medians)", label, SEEDS, HOURS))
	print("| Metric | Median |")
	print("|---|---:|")
	for _, tier in ipairs({ "Epic", "Legendary", "Mythic", "Cosmic", "Singularity", "Prestige" }) do
		local values = collect(results, function(r)
			return r.firstMinutes[tier]
		end)
		if #values > 0 then
			print(string.format("| First %s | %.2f min (%d/%d seeds) |", tier, median(values), #values, SEEDS))
		else
			print(string.format("| First %s | not reached |", tier))
		end
	end
	print(string.format("| 2h run-lifetime Stardust | %.0fM |", median(collect(results, function(r)
		return r.lifetime
	end)) / 1e6))
	print(string.format(
		"| 2h rolls | %.0f |",
		median(collect(results, function(r)
			return r.rolls
		end))
	))
	print(string.format(
		"| 2h bodies discovered | %.0f/30 |",
		median(collect(results, function(r)
			return r.bodies
		end))
	))
	print(string.format(
		"| 2h Star Shards (unspent) | %.0f |",
		median(collect(results, function(r)
			return r.shards
		end))
	))
	print(
		string.format(
			"| Pity triggers | hard Epic %.0f, hard Legendary %.0f, soft-pity rolls %.0f |",
			median(collect(results, function(r)
				return r.hardEpicPity
			end)),
			median(collect(results, function(r)
				return r.hardLegendaryPity
			end)),
			median(collect(results, function(r)
				return r.softPityRolls
			end))
		)
	)
	print("")
	print("| Minute | Run-lifetime Stardust | Income/s |")
	print("|---:|---:|---:|")
	for _, mark in ipairs(MARKS_MINUTES) do
		print(string.format(
			"| %d | %.2fM | %.0f |",
			mark,
			median(collect(results, function(r)
				return r.snapshotLifetime[mark]
			end)) / 1e6,
			median(collect(results, function(r)
				return r.snapshotIncome[mark]
			end))
		))
	end
	print("")
end

local withPity: { Result } = {}
local withoutPity: { Result } = {}
for seed = 1, SEEDS do
	table.insert(withPity, simulate(seed, true))
	table.insert(withoutPity, simulate(seed, false))
end
report("Greedy bot, pity on (shipped)", withPity)
report("Greedy bot, pity off (ablation)", withoutPity)

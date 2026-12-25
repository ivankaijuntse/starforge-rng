--!strict
-- Roll system (T5, agent-board #436; design docs/DESIGN.md #406
-- sections 3-6, breakdown #408). Server-authoritative: the client sends
-- empty roll intent only, the server validates shape, cooldown and
-- invoke rate, then draws tier/body/mutation itself via the shared
-- Odds math the odds panel discloses. Client-supplied rarities,
-- amounts or timestamps are rejected by Types.isEmptyRequest before
-- any state is touched.
--
-- This ModuleScript is the pure core (cooldown/luck/slots/mutation/
-- dupe handling and the attempt gate) with injected random01 values
-- and clock times so tests/roll.spec.luau pins it headless under Lune
-- (a .server Script cannot be required). RollService.server.luau is
-- the Roblox wiring: it creates the StarforgeRoll remote,
-- get-or-creates the shared StarforgeGetState / StarforgeStateSync
-- remotes, and reads/mutates the one PlayerStates registry state the
-- economy tick and upgrades use (fix round, agent-board #458). Until
-- T8 (DataService) lands persistence a rejoin starts fresh; once a
-- DataService module is present, rolls gate on its isLoaded so a
-- pre-load default is never mutated.

-- Roblox requires shared modules from ReplicatedStorage; Lune has no
-- `script` global and requires by relative path. Same modules either way.
local Config = (
	if script then require(game:GetService("ReplicatedStorage"):WaitForChild("Config")) else require("../shared/Config")
) :: typeof(require("../shared/Config"))
local Odds = (
	if script then require(game:GetService("ReplicatedStorage"):WaitForChild("Odds")) else require("../shared/Odds")
) :: typeof(require("../shared/Odds"))
local RarityData = (
	if script
		then require(game:GetService("ReplicatedStorage"):WaitForChild("RarityData"))
		else require("../shared/RarityData")
) :: typeof(require("../shared/RarityData"))

-- Mirrors Types.PlayerState / Types.RollOutcome (exported module types
-- do not resolve through the conditional requires above; keep in sync).
export type Mutation = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

export type DmTreeNode =
	"StartSlots8"
	| "LuckPlus2"
	| "AutoRollStart"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

export type PlayerState = {
	version: number,
	stardust: number,
	shards: number,
	darkMatter: number,
	dmTree: { [DmTreeNode]: number },
	ownedBodies: { [string]: { bestMutation: Mutation, timesRolled: number } },
	slottedBodyIds: { string },
	upgrades: { rollSpeed: number, telescope: number, forge: number, orbitSlots: number },
	pity: { sinceEpic: number, sinceLegendary: number },
	indexDiscoveries: { [string]: boolean },
	mutationDiscoveries: { [Mutation]: boolean },
	lifetime: { rolls: number, stardustThisRun: number, stardustAllTime: number, prestiges: number },
	lastSeenAt: number,
	settings: { autoRoll: boolean, quality: "High" | "Low" },
}

export type RollOutcome = {
	bodyId: string,
	tier: string,
	mutation: Mutation,
	isNewDiscovery: boolean,
	isMutationUpgrade: boolean,
	duplicateStardust: number,
	shardsGained: number,
	slotted: boolean,
}

-- Per-player invoke gate. lastInvokeAt is the last invoke that was not
-- rate-limited (valid or not); lastRollAt is the last accepted roll.
export type Gate = {
	lastInvokeAt: number?,
	lastRollAt: number?,
}

export type AttemptResult = {
	ok: boolean,
	error: string?,
	outcome: RollOutcome?,
	-- Full cooldown after an accepted roll, seconds remaining otherwise
	-- (what the HUD counts down from).
	cooldownSeconds: number,
}

-- Spam ceiling on top of the roll cooldown: at most 20 invokes/sec
-- per player reach validation; the rest return RateLimited untouched.
local MIN_INVOKE_INTERVAL_SECONDS = 0.05
local EPIC_TIER_INDEX = 3

local RollCore = {
	MinInvokeIntervalSeconds = MIN_INVOKE_INTERVAL_SECONDS,
}

local function clampLevel(level: number, maxLevel: number): number
	-- NaN level (corrupt state) clamps to 0, never a NaN cooldown that
	-- remaining > 0 would wave through as no cooldown (#483).
	if level ~= level then
		return 0
	end
	return math.clamp(math.floor(level), 0, maxLevel)
end

local function trackMaxLevel(trackId: string): number
	for _, track in ipairs(Config.UpgradeTracks) do
		if track.id == trackId then
			return track.maxLevel
		end
	end
	return 0
end

-- Roll cooldown from the RollSpeed track (#406 section 6): 1.00s base,
-- -0.075s/level, 0.25s floor. Levels clamp to the track maximum so a
-- corrupt state can never roll faster than the design allows.
function RollCore.cooldownSeconds(state: PlayerState): number
	local level = clampLevel(state.upgrades.rollSpeed, trackMaxLevel("RollSpeed"))
	local cooldown = Config.BaseRollCooldownSeconds - level * Config.RollCooldownReductionPerLevel
	return math.max(cooldown, Config.MinRollCooldownSeconds)
end

-- Earned luck points (#406 section 3), mirroring HudMath.luckPoints so
-- disclosed odds are the odds rolled: Telescope levels, Index
-- milestones (known bodies only), DM-tree LuckPlus2 ranks, Big Bangs.
-- Temporary Supernova luck is event state and not applied yet; the
-- odds panel already says it is excluded. Capped at MaxLuckPoints.
function RollCore.luckPoints(state: PlayerState): number
	local points = clampLevel(state.upgrades.telescope, trackMaxLevel("Telescope"))
	local discovered = 0
	for bodyId, found in pairs(state.indexDiscoveries) do
		if found and RarityData.bodyById(bodyId) ~= nil then
			discovered += 1
		end
	end
	local completion = discovered / #RarityData.Bodies * 100
	for _, milestone in ipairs(Config.IndexMilestonePercents) do
		if completion >= milestone then
			points += Config.IndexMilestoneLuckPoints
		end
	end
	points += clampLevel(state.dmTree.LuckPlus2 or 0, 2) * 2
	local prestiges = math.max(math.floor(state.lifetime.prestiges), 0)
	points += math.min(prestiges * Config.PrestigeLuckPointsPerBigBang, Config.PrestigeLuckPointsMax)
	return math.min(points, Config.MaxLuckPoints)
end

-- Epic hard pity: 50, or 40 with the EpicPity40 Dark Matter node.
function RollCore.epicHardPityRolls(state: PlayerState): number
	if (state.dmTree.EpicPity40 or 0) > 0 then
		return 40
	end
	return Config.EpicHardPityRolls
end

-- Orbit slot capacity: 6 starting (8 with the StartSlots8 node, +1
-- with SlotAndTelescopeStart) plus OrbitSlots levels, capped at the
-- free maximum. The +2 pass slots are not in the state schema yet.
function RollCore.slotCapacity(state: PlayerState): number
	local capacity = Config.StartingOrbitSlots
	if (state.dmTree.StartSlots8 or 0) > 0 then
		capacity = math.max(capacity, 8)
	end
	if (state.dmTree.SlotAndTelescopeStart or 0) > 0 then
		capacity += 1
	end
	capacity += clampLevel(state.upgrades.orbitSlots, trackMaxLevel("OrbitSlots"))
	return math.min(capacity, Config.MaxFreeOrbitSlots)
end

local function mutationMultiplier(mutation: Mutation): number
	for _, config in ipairs(Config.Mutations) do
		if config.id == mutation then
			return config.incomeMultiplier
		end
	end
	return 1
end

-- Independent mutation draw (#406 section 5); does not affect rarity.
function RollCore.mutationFor(random01: number): Mutation
	assert(random01 >= 0 and random01 < 1, "random01 must be in [0, 1)")
	local cumulative = 0
	for _, config in ipairs(Config.Mutations) do
		cumulative += config.oddsPercent / 100
		-- Epsilon: 0.90 + 0.05 accumulates above 0.95 in binary float,
		-- which would move the exact boundary into the previous tier.
		if random01 < cumulative - 1e-9 then
			return config.id :: Mutation
		end
	end
	return "VoidTouched"
end

local function bodyValue(bodyId: string, mutation: Mutation): number
	local body = RarityData.bodyById(bodyId)
	if body == nil then
		return 0
	end
	return body.incomePerSecond * mutationMultiplier(mutation)
end

-- Auto-slot (#406 section 1): free slot first, otherwise replace the
-- weakest slotted body only when the new body strictly beats it.
-- Returns whether the body is slotted after the roll. Exported so
-- shard crafting (#585) slots a crafted body by the same rule.
function RollCore.autoSlot(state: PlayerState, bodyId: string): boolean
	for _, slottedId in ipairs(state.slottedBodyIds) do
		if slottedId == bodyId then
			return true
		end
	end
	local capacity = RollCore.slotCapacity(state)
	if #state.slottedBodyIds < capacity then
		table.insert(state.slottedBodyIds, bodyId)
		return true
	end
	if #state.slottedBodyIds > capacity then
		return false
	end
	local owned = state.ownedBodies[bodyId]
	local newValue = bodyValue(bodyId, if owned then owned.bestMutation else "None")
	local weakestIndex: number? = nil
	local weakestValue = math.huge
	for index, slottedId in ipairs(state.slottedBodyIds) do
		local slottedOwned = state.ownedBodies[slottedId]
		local value = bodyValue(slottedId, if slottedOwned then slottedOwned.bestMutation else "None")
		if value < weakestValue then
			weakestValue = value
			weakestIndex = index
		end
	end
	if weakestIndex ~= nil and newValue > weakestValue then
		state.slottedBodyIds[weakestIndex :: number] = bodyId
		return true
	end
	return false
end

-- One accepted roll: draw tier (luck + pity via Odds), body within the
-- tier, and mutation, then apply discovery / ownership / duplicate
-- handling to state. Duplicates (mutation not better than owned)
-- convert to Stardust salvage plus Star Shards for Epic+ (#406
-- section 5); a better mutation upgrades the body in place and never
-- downgrades. Pity counters update via Odds.nextPity.
function RollCore.performRoll(
	state: PlayerState,
	randoms: { tier: number, body: number, mutation: number }
): RollOutcome
	local tier = Odds.rollTier(randoms.tier, RollCore.luckPoints(state), state.pity, {
		epicHardPityRolls = RollCore.epicHardPityRolls(state),
	})
	local body = Odds.pickBody(tier, randoms.body)
	local mutation = RollCore.mutationFor(randoms.mutation)

	state.pity = Odds.nextPity(state.pity, tier)
	state.lifetime.rolls += 1

	local isNewDiscovery = state.indexDiscoveries[body.id] ~= true
	state.indexDiscoveries[body.id] = true
	-- Every rolled mutation counts, including None, so the Mutation
	-- Index can reach all 5 entries (board #448 triage).
	state.mutationDiscoveries[mutation] = true

	local isMutationUpgrade = false
	local duplicateStardust = 0
	local shardsGained = 0
	local owned = state.ownedBodies[body.id]
	if owned == nil then
		state.ownedBodies[body.id] = { bestMutation = mutation, timesRolled = 1 }
	else
		owned.timesRolled += 1
		if mutationMultiplier(mutation) > mutationMultiplier(owned.bestMutation) then
			owned.bestMutation = mutation
			isMutationUpgrade = true
		else
			local salvageMultiplier = if body.tierIndex >= EPIC_TIER_INDEX
				then Config.DuplicateSalvageIncomeMultiplierHighTier
				else Config.DuplicateSalvageIncomeMultiplierLowTier
			duplicateStardust = salvageMultiplier * body.incomePerSecond * mutationMultiplier(mutation)
			state.stardust += duplicateStardust
			state.lifetime.stardustThisRun += duplicateStardust
			state.lifetime.stardustAllTime += duplicateStardust
			shardsGained = (Config.ShardsByTier :: { [string]: number })[tier] or 0
			state.shards += shardsGained
		end
	end

	return {
		bodyId = body.id,
		tier = tier,
		mutation = mutation,
		isNewDiscovery = isNewDiscovery,
		isMutationUpgrade = isMutationUpgrade,
		duplicateStardust = duplicateStardust,
		shardsGained = shardsGained,
		slotted = RollCore.autoSlot(state, body.id),
	}
end

-- Full invoke gate, in order: loaded check, spam rate limit, request
-- shape, roll cooldown. Rejected attempts never mutate state or
-- consume the cooldown; invalid invokes still count toward the rate
-- limit. loaded is nil/true when no DataService gates the roll
-- (pre-T8); false returns NotLoaded before the gate is touched, so
-- neither the rate limit nor the cooldown is consumed.
function RollCore.attemptRoll(
	state: PlayerState,
	gate: Gate,
	requestValid: boolean,
	randoms: { tier: number, body: number, mutation: number },
	now: number,
	loaded: boolean?
): AttemptResult
	local cooldown = RollCore.cooldownSeconds(state)
	if loaded == false then
		return { ok = false, error = "NotLoaded", cooldownSeconds = cooldown }
	end
	local remaining = 0
	if gate.lastRollAt ~= nil then
		remaining = math.max(cooldown - (now - gate.lastRollAt), 0)
	end
	if gate.lastInvokeAt ~= nil and now - gate.lastInvokeAt < MIN_INVOKE_INTERVAL_SECONDS then
		return { ok = false, error = "RateLimited", cooldownSeconds = remaining }
	end
	gate.lastInvokeAt = now
	if not requestValid then
		return { ok = false, error = "InvalidRequest", cooldownSeconds = remaining }
	end
	if remaining > 0 then
		return { ok = false, error = "Cooldown", cooldownSeconds = remaining }
	end
	gate.lastRollAt = now
	return { ok = true, outcome = RollCore.performRoll(state, randoms), cooldownSeconds = cooldown }
end

return RollCore

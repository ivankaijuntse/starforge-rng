--!strict
-- Roll system (T5, agent-board #436; design docs/DESIGN.md #406
-- sections 3-6, breakdown #408; timing-slider forge roll agent-board
-- #606). Server-authoritative and two-phase: "start" begins a
-- server-owned timing slider (server-chosen green-zone centre and
-- start time), "strike" has the server score the marker position
-- from its own elapsed time (ForgeMath, with the stated latency
-- tolerance) and draw tier/body/mutation itself via the shared Odds
-- math the odds panel discloses, plus the strike's one-roll luck
-- bonus. Client-supplied positions, accuracies, rarities, amounts or
-- timestamps are rejected by Types.isRollRequest before any state is
-- touched. The grant is applied exactly once at strike time, before
-- the client plays the anvil reveal, so disconnecting or resetting
-- mid-animation can neither lose nor duplicate it; the roll lock
-- (max of cooldown and animation seconds) is enforced here, not by
-- the client. A slider left unstuck past its window completes as a
-- no-bonus strike (completeExpiredRoll, driven by RollService).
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
local ForgeMath = (
	if script
		then require(game:GetService("ReplicatedStorage"):WaitForChild("ForgeMath"))
		else require("../shared/ForgeMath")
) :: typeof(require("../shared/ForgeMath"))

-- Mirrors Types.PlayerState / Types.RollOutcome (exported module types
-- do not resolve through the conditional requires above; keep in sync).
export type Mutation = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

export type DmTreeNode =
	"StartSlots8"
	| "LuckPlus2"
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
	settings: { quality: "High" | "Low" },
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
	strikeGrade: string,
	luckBonusPoints: number,
	animationStrikes: number,
	animationSeconds: number,
}

-- A slider the server has started and not yet scored (#606). Held
-- only in the gate (never persisted): disconnecting before the
-- strike abandons the roll with nothing granted and no cooldown
-- consumed, exactly like never pressing ROLL.
export type PendingSlider = {
	startedAt: number,
	zoneCenter: number,
	expiresAt: number,
}

-- Slider parameters handed to the client on "start" for display.
export type SliderInfo = {
	zoneCenter: number,
	zoneHalfWidth: number,
	periodSeconds: number,
	windowSeconds: number,
	maxLuckBonusPoints: number,
	-- Replicated-server-time stamp of the slider start (#619), for
	-- client display phasing only; scoring uses the gate's own
	-- startedAt clock, never anything the client sends back.
	startedAtServerTime: number,
}

-- Per-player invoke gate. lastInvokeAt is the last invoke that was not
-- rate-limited (valid or not); lastRollAt is the last completed roll
-- (strike) and lockSeconds how long rolling stays locked after it
-- (max of the roll cooldown and the anvil animation, #606); pending
-- is the unscored slider, if any; timedOutOutcome is a roll the
-- timeout backstop already granted (#619), retained so the client's
-- strike invoke -- sent when its window ends, possibly after the
-- backstop fired -- returns that same outcome for the reveal
-- instead of NoPendingRoll. It is consumed by that strike (or
-- cleared when a newer slider starts / the gate is dropped on
-- leave) and never grants again.
export type Gate = {
	lastInvokeAt: number?,
	lastRollAt: number?,
	lockSeconds: number?,
	pending: PendingSlider?,
	timedOutOutcome: RollOutcome?,
}

export type AttemptResult = {
	ok: boolean,
	error: string?,
	slider: SliderInfo?,
	outcome: RollOutcome?,
	-- Full lock after a completed roll, seconds remaining otherwise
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
	randoms: { tier: number, body: number, mutation: number },
	strike: { grade: string, luckBonusPoints: number }?
): RollOutcome
	-- The strike bonus is one-roll luck on top of earned points; the
	-- 40-point cap in Odds.luckMultiplier still applies to the sum.
	local bonus = if strike ~= nil then math.max(strike.luckBonusPoints, 0) else 0
	local tier = Odds.rollTier(randoms.tier, RollCore.luckPoints(state) + bonus, state.pity, {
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

	local tierIndex = RarityData.tierIndex(tier)
	return {
		bodyId = body.id,
		tier = tier,
		mutation = mutation,
		isNewDiscovery = isNewDiscovery,
		isMutationUpgrade = isMutationUpgrade,
		duplicateStardust = duplicateStardust,
		shardsGained = shardsGained,
		slotted = RollCore.autoSlot(state, body.id),
		strikeGrade = if strike ~= nil then strike.grade else "MISS",
		luckBonusPoints = bonus,
		animationStrikes = #ForgeMath.tierSequence(tierIndex),
		animationSeconds = ForgeMath.animationSeconds(tierIndex),
	}
end

-- Seconds rolling stays locked at `now` (cooldown/animation lock
-- from the last completed roll; 0 when free to start a slider).
local function lockRemaining(state: PlayerState, gate: Gate, now: number): number
	if gate.lastRollAt == nil then
		return 0
	end
	local lock = gate.lockSeconds or RollCore.cooldownSeconds(state)
	return math.max(lock - (now - gate.lastRollAt), 0)
end

-- Shared invoke gate for both phases, in order: loaded check, spam
-- rate limit, request shape. Returns an error result, or nil when
-- the invoke may proceed (and records it for the rate limit).
-- Rejected invokes never mutate state, consume the cooldown, or
-- touch a pending slider; invalid invokes still count toward the
-- rate limit. loaded=false returns NotLoaded before the gate is
-- touched, so neither limit is consumed.
local function invokeGate(
	state: PlayerState,
	gate: Gate,
	requestValid: boolean,
	now: number,
	loaded: boolean?
): AttemptResult?
	if loaded == false then
		return { ok = false, error = "NotLoaded", cooldownSeconds = RollCore.cooldownSeconds(state) }
	end
	local remaining = lockRemaining(state, gate, now)
	if gate.lastInvokeAt ~= nil and now - gate.lastInvokeAt < MIN_INVOKE_INTERVAL_SECONDS then
		return { ok = false, error = "RateLimited", cooldownSeconds = remaining }
	end
	gate.lastInvokeAt = now
	if not requestValid then
		return { ok = false, error = "InvalidRequest", cooldownSeconds = remaining }
	end
	return nil
end

-- Phase 1 (#606): start the timing slider. The server picks the
-- green-zone centre from its own random01 and stamps the start time;
-- nothing is granted and no cooldown is consumed until the strike.
-- Starting while a slider is pending or the lock is running is
-- rejected without touching the pending slider.
function RollCore.beginRoll(
	state: PlayerState,
	gate: Gate,
	requestValid: boolean,
	zoneRandom01: number,
	now: number,
	loaded: boolean?,
	startedAtServerTime: number?
): AttemptResult
	local rejected = invokeGate(state, gate, requestValid, now, loaded)
	if rejected ~= nil then
		return rejected
	end
	if gate.pending ~= nil then
		return { ok = false, error = "RollInProgress", cooldownSeconds = lockRemaining(state, gate, now) }
	end
	local remaining = lockRemaining(state, gate, now)
	if remaining > 0 then
		return { ok = false, error = "Cooldown", cooldownSeconds = remaining }
	end
	local zoneCenter = ForgeMath.zoneCenterFor(zoneRandom01)
	-- A newer slider supersedes any retained timeout outcome the
	-- client never collected (#619); its grant is already in state.
	gate.timedOutOutcome = nil
	gate.pending = {
		startedAt = now,
		zoneCenter = zoneCenter,
		expiresAt = now + Config.ForgeSliderWindowSeconds,
	}
	return {
		ok = true,
		slider = {
			zoneCenter = zoneCenter,
			zoneHalfWidth = Config.ForgeGreenZoneHalfWidth,
			periodSeconds = Config.ForgeSliderPeriodSeconds,
			windowSeconds = Config.ForgeSliderWindowSeconds,
			maxLuckBonusPoints = Config.ForgeMaxLuckBonusPoints,
			startedAtServerTime = startedAtServerTime or now,
		},
		cooldownSeconds = 0,
	}
end

-- Complete a pending slider exactly once: clear it BEFORE granting,
-- so a duplicate strike, a racing timeout, or a disconnect during
-- the reveal can never grant twice. `bonus`/`grade` are the scored
-- strike (0/MISS on timeout). Sets the post-roll lock to the longer
-- of the roll cooldown and the anvil animation.
local function completeRoll(
	state: PlayerState,
	gate: Gate,
	randoms: { tier: number, body: number, mutation: number },
	grade: string,
	bonus: number,
	now: number,
	retainOutcome: boolean?
): AttemptResult
	gate.pending = nil
	local outcome = RollCore.performRoll(state, randoms, { grade = grade, luckBonusPoints = bonus })
	if retainOutcome then
		-- Timeout backstop (#619): keep the granted outcome for the
		-- client's strike invoke so it can play the reveal; the
		-- grant itself already happened exactly once, above.
		gate.timedOutOutcome = outcome
	end
	gate.lastRollAt = now
	local lock = math.max(RollCore.cooldownSeconds(state), outcome.animationSeconds)
	gate.lockSeconds = lock
	return { ok = true, outcome = outcome, cooldownSeconds = lock }
end

-- Phase 2 (#606): score the strike from server elapsed time and
-- roll. A strike arriving after the window still completes the roll
-- exactly once, as a no-bonus MISS (timeout). Striking with no
-- pending slider (never started, already struck, or timed out and
-- completed by the server) is rejected and grants nothing.
function RollCore.strikeRoll(
	state: PlayerState,
	gate: Gate,
	requestValid: boolean,
	randoms: { tier: number, body: number, mutation: number },
	now: number,
	loaded: boolean?
): AttemptResult
	local rejected = invokeGate(state, gate, requestValid, now, loaded)
	if rejected ~= nil then
		return rejected
	end
	local pending = gate.pending
	if pending == nil then
		local retained = gate.timedOutOutcome
		if retained ~= nil then
			-- The timeout backstop already granted this roll (#619):
			-- hand the retained outcome to the reveal controller
			-- exactly once, granting nothing again.
			gate.timedOutOutcome = nil
			return { ok = true, outcome = retained, cooldownSeconds = lockRemaining(state, gate, now) }
		end
		return { ok = false, error = "NoPendingRoll", cooldownSeconds = lockRemaining(state, gate, now) }
	end
	if now > pending.expiresAt then
		return completeRoll(state, gate, randoms, "MISS", 0, now)
	end
	local scored = ForgeMath.evaluateStrike(now - pending.startedAt, pending.zoneCenter)
	return completeRoll(state, gate, randoms, scored.grade, scored.luckBonusPoints, now)
end

-- Timeout backstop (#606), driven by RollService when the slider
-- window expires: completes the pending roll as a no-bonus strike
-- exactly once, so an idle-but-connected player still gets their
-- roll. Not an invoke: no rate limit, and a slider that is not yet
-- expired (or already completed) is left untouched.
function RollCore.completeExpiredRoll(
	state: PlayerState,
	gate: Gate,
	randoms: { tier: number, body: number, mutation: number },
	now: number
): AttemptResult
	local pending = gate.pending
	if pending == nil then
		return { ok = false, error = "NoPendingRoll", cooldownSeconds = lockRemaining(state, gate, now) }
	end
	if now < pending.expiresAt then
		return { ok = false, error = "RollInProgress", cooldownSeconds = lockRemaining(state, gate, now) }
	end
	-- Retain the outcome (#619): the client's strike invoke returns
	-- it for the reveal instead of failing with NoPendingRoll.
	return completeRoll(state, gate, randoms, "MISS", 0, now, true)
end

return RollCore

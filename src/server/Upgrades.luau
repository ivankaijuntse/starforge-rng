--!strict
-- Upgrade purchase + effect logic (T7, agent-board #437; tracks and
-- costs from docs/DESIGN.md #406 section 6 via Config.luau). Pure
-- functions over a player state + Config, injected like Economy/HudMath
-- so Lune tests pin them headless; UpgradeService.server.luau owns the
-- remote, validation, and rate limit. Server-authoritative: the client
-- names a track only (Types.UpgradeRequest) and the server computes
-- cost and level from its own state -- client-supplied amounts are
-- never read. Effects are read by the roll (cooldown, Telescope luck),
-- economy (Forge, in Economy.incomePerSecond), and slotting (orbit
-- slots) code from the same state fields this module mutates.

-- Mirrors Types.UpgradeTrack (keep in sync). Auto-Roll is a
-- lifetime-rolls milestone / gamepass, not a Stardust track.
export type TrackName = "RollSpeed" | "Telescope" | "Forge" | "OrbitSlots"

export type TrackConfigLike = {
	id: string,
	maxLevel: number,
	baseCost: number?,
	costGrowth: number?,
	explicitCosts: { number }?,
}

export type ConfigLike = {
	UpgradeTracks: { TrackConfigLike },
	BaseRollCooldownSeconds: number,
	RollCooldownReductionPerLevel: number,
	MinRollCooldownSeconds: number,
	StartingOrbitSlots: number,
	MaxFreeOrbitSlots: number,
	MaxOrbitSlotsWithPass: number,
}

-- Mirrors Types.DmTreeNode exactly (keep in sync): a string indexer
-- here would reject a real PlayerState under strict typechecking of
-- tests/ (CI since board #424).
export type DmTreeNodeName =
	"StartSlots8"
	| "LuckPlus2"
	| "AutoRollStart"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

-- Structural subset of Types.PlayerState (schema v1) this module reads
-- and mutates. The full state table is passed in and mutated in place,
-- and only on a successful purchase.
export type StateLike = {
	stardust: number,
	dmTree: { [DmTreeNodeName]: number },
	upgrades: { rollSpeed: number, telescope: number, forge: number, orbitSlots: number },
}

export type PurchaseResult = {
	ok: boolean,
	-- Types.ErrorCode values: "InvalidRequest" | "MaxLevel" |
	-- "InsufficientStardust". Rate limiting / not-loaded are the
	-- service layer's errors, not this module's.
	error: string?,
	costPaid: number?,
	newLevel: number?,
}

local LEVEL_FIELD: { [TrackName]: string } = {
	RollSpeed = "rollSpeed",
	Telescope = "telescope",
	Forge = "forge",
	OrbitSlots = "orbitSlots",
}

local Upgrades = {}

local function trackConfig(config: ConfigLike, track: TrackName): TrackConfigLike?
	for _, candidate in ipairs(config.UpgradeTracks) do
		if candidate.id == track then
			return candidate
		end
	end
	return nil
end

function Upgrades.isTrack(value: any): boolean
	return typeof(value) == "string" and LEVEL_FIELD[value :: TrackName] ~= nil
end

function Upgrades.levelOf(state: StateLike, track: TrackName): number
	local field = LEVEL_FIELD[track]
	if field == nil then
		return 0
	end
	local level = (state.upgrades :: any)[field] or 0
	-- NaN level (corrupt state) reads as 0: math.max(NaN, 0) is NaN in
	-- Luau, which would poison cost/cooldown math downstream (#483).
	if level ~= level then
		return 0
	end
	return math.max(level, 0)
end

function Upgrades.maxLevel(config: ConfigLike, track: TrackName): number?
	local candidate = trackConfig(config, track)
	return if candidate then candidate.maxLevel else nil
end

-- Cost of the next level, or nil at/over max level (or unknown track).
-- Formula tracks: baseCost * costGrowth^currentLevel, i.e. level L
-- costs baseCost * costGrowth^(L-1) (#406 section 6). OrbitSlots lists
-- explicit per-slot costs in Config.
function Upgrades.costForNextLevel(state: StateLike, config: ConfigLike, track: TrackName): number?
	local candidate = trackConfig(config, track)
	if candidate == nil then
		return nil
	end
	local level = Upgrades.levelOf(state, track)
	if level >= candidate.maxLevel then
		return nil
	end
	if candidate.explicitCosts ~= nil then
		return candidate.explicitCosts[level + 1]
	end
	if candidate.baseCost ~= nil and candidate.costGrowth ~= nil then
		return candidate.baseCost * candidate.costGrowth ^ level
	end
	return nil
end

-- Buy one level. Mutates state (deduct + level up) only on success;
-- every failure path leaves the state untouched.
function Upgrades.purchase(state: StateLike, config: ConfigLike, track: TrackName): PurchaseResult
	if not Upgrades.isTrack(track) or trackConfig(config, track) == nil then
		return { ok = false, error = "InvalidRequest" }
	end
	local cost = Upgrades.costForNextLevel(state, config, track)
	if cost == nil then
		return { ok = false, error = "MaxLevel" }
	end
	-- Non-finite balance/cost never purchases: NaN < cost is false, so
	-- a NaN balance would otherwise buy for free (#483).
	if state.stardust ~= state.stardust or state.stardust == math.huge or cost ~= cost or state.stardust < cost then
		return { ok = false, error = "InsufficientStardust" }
	end
	state.stardust -= cost
	local field = LEVEL_FIELD[track]
	local newLevel = Upgrades.levelOf(state, track) + 1
	(state.upgrades :: any)[field] = newLevel
	return { ok = true, costPaid = cost, newLevel = newLevel }
end

-- Roll cooldown effect (#406 section 6): 1.00s - 0.075s/level, floored
-- at the 0.25s minimum (4 rolls/s max, manual and auto alike). The roll
-- service (T5) enforces this server-side; HudMath mirrors it for the
-- countdown display and tests pin the agreement.
function Upgrades.rollCooldownSeconds(state: StateLike, config: ConfigLike): number
	local cooldown = config.BaseRollCooldownSeconds
		- Upgrades.levelOf(state, "RollSpeed") * config.RollCooldownReductionPerLevel
	return math.max(cooldown, config.MinRollCooldownSeconds)
end

-- Telescope luck effect: +1 Luck Point per level (#406 sections 3/6).
-- The 40-point total cap is applied where sources sum (Odds/HudMath),
-- not here, so the UI can say when sources exceed the cap.
function Upgrades.telescopeLuckPoints(state: StateLike): number
	return Upgrades.levelOf(state, "Telescope")
end

-- Orbit slot count: starting slots (8 with the StartSlots8 Dark Matter
-- node instead of 6, +1 with SlotAndTelescopeStart, #406 section 8)
-- plus purchased OrbitSlots levels, capped at the free cap (12). The
-- +2 Orbit Slots pass (#406 section 9: 12 to 14) adds its two slots
-- before the pass cap (14), so a maxed player reaches 14 with the pass
-- even without DM starting-slot bonuses. Pass ownership is checked by
-- the caller (monetization lands later). Note the cap means late slot
-- purchases add nothing once DM starting bonuses fill the free cap;
-- whether those purchases should then be blocked is a T9/T15 balance
-- call -- purchase() still allows them up to the track max.
function Upgrades.orbitSlotCount(state: StateLike, config: ConfigLike, hasPlusTwoSlotsPass: boolean?): number
	local slots = config.StartingOrbitSlots
	if (state.dmTree.StartSlots8 or 0) > 0 then
		slots = math.max(slots, 8)
	end
	if (state.dmTree.SlotAndTelescopeStart or 0) > 0 then
		slots += 1
	end
	slots += Upgrades.levelOf(state, "OrbitSlots")
	if hasPlusTwoSlotsPass then
		slots += 2
		return math.min(slots, config.MaxOrbitSlotsWithPass)
	end
	return math.min(slots, config.MaxFreeOrbitSlots)
end

return Upgrades

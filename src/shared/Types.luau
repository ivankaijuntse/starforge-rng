--!strict
-- Shared contracts (T2, agent-board #413): player-state schema v2 and the
-- remote payload types for roll / upgrade / prestige / state-sync.
-- Balance values live in Config.luau (from docs/DESIGN.md, #406); this file
-- pins shapes only. Server-authoritative: clients send intent, never
-- amounts, rarities, or timestamps the server would trust. The is*Request
-- validators below are the first check every remote handler runs on
-- untrusted client arguments: exact shape, known enum values, no extras.
-- isStateSync is the client-side mirror for server pushes (#586).

export type RarityTier =
	"Common"
	| "Uncommon"
	| "Rare"
	| "Epic"
	| "Legendary"
	| "Mythic"
	| "Cosmic"
	| "Singularity"
	| "EventHorizon"

export type Mutation = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

-- Purchasable upgrade tracks (#406 section 6). Rolling is manual only
-- (agent-board #607); there is no roll-automation track or pass.
export type UpgradeTrack = "RollSpeed" | "Telescope" | "Forge" | "OrbitSlots"

-- Dark Matter tree nodes (#406 section 8). Costs/max ranks live in Config.
export type DmTreeNode =
	"StartSlots8"
	| "LuckPlus2"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

export type OwnedBody = {
	bestMutation: Mutation,
	timesRolled: number,
}

export type UpgradeLevels = {
	rollSpeed: number,
	telescope: number,
	forge: number,
	orbitSlots: number,
}

export type PityCounters = {
	sinceEpic: number,
	sinceLegendary: number,
}

export type LifetimeStats = {
	rolls: number,
	stardustThisRun: number,
	stardustAllTime: number,
	prestiges: number,
}

export type PlayerSettings = {
	quality: "High" | "Low",
}

-- PlayerState schema v2 (#406 section 11; v2 drops the removed
-- auto-roll setting/node, agent-board #607 -- v1 saves migrate in
-- DataSchema, which refunds the removed node's Dark Matter). Persisted server-side via
-- DataStore with session locking; the same shape is sent to the owning
-- client in state-sync. Index discoveries are separate from owned bodies
-- because prestige resets bodies but keeps the Index. `lastSeenAt` is a
-- server timestamp (0 = never seen); clients never supply it.
export type PlayerState = {
	version: number,
	stardust: number,
	shards: number,
	darkMatter: number,
	dmTree: { [DmTreeNode]: number },
	ownedBodies: { [string]: OwnedBody },
	slottedBodyIds: { string },
	upgrades: UpgradeLevels,
	pity: PityCounters,
	indexDiscoveries: { [string]: boolean },
	mutationDiscoveries: { [Mutation]: boolean },
	lifetime: LifetimeStats,
	lastSeenAt: number,
	settings: PlayerSettings,
}

export type ErrorCode =
	"Cooldown"
	| "InsufficientStardust"
	| "InsufficientDarkMatter"
	| "InsufficientShards"
	| "AlreadyOwned"
	| "NotCraftable"
	| "MaxLevel"
	| "PrestigeLocked"
	| "InvalidRequest"
	| "RateLimited"
	| "NotLoaded"
	| "RollInProgress"
	| "NoPendingRoll"
	| "NotOwned"
	| "InvalidFuse"
	| "TopTier"
	| "ForgeInProgress"

-- Roll (agent-board #606): two-phase timing-slider intent. "start"
-- asks the server to begin a slider (it chooses the green-zone centre
-- and start time); "strike" asks it to score the strike from its own
-- elapsed time and roll. The client never sends a marker position,
-- accuracy, rarity, or amount -- any extra field fails validation.
export type RollAction = "start" | "strike"

export type RollRequest = {
	action: RollAction,
}

-- Server-chosen slider parameters returned on "start" (display only;
-- the server re-derives the score from its own copy at strike time).
export type RollSlider = {
	zoneCenter: number,
	zoneHalfWidth: number,
	periodSeconds: number,
	windowSeconds: number,
	maxLuckBonusPoints: number,
	-- Server stamp of the slider start in replicated server time
	-- (workspace:GetServerTimeNow(), agent-board #619): the client
	-- phases the displayed marker from this stamp so start-response
	-- latency does not shift it behind the server-scored phase.
	-- Display only; the server scores from its own clock and the
	-- client still sends no position/accuracy/timestamp back.
	startedAtServerTime: number,
}

export type RollOutcome = {
	bodyId: string,
	tier: RarityTier,
	mutation: Mutation,
	isNewDiscovery: boolean,
	isMutationUpgrade: boolean,
	duplicateStardust: number,
	shardsGained: number,
	slotted: boolean,
	-- Timing-strike result (#606): server-scored grade, the one-roll
	-- luck bonus it granted (0 on MISS/timeout), and the anvil
	-- sequence the client plays (strikes = tier index + 1, total
	-- seconds capped in Config). The grant is already applied when
	-- this returns; the animation is reveal-only.
	strikeGrade: "PERFECT" | "GREAT" | "GOOD" | "MISS",
	luckBonusPoints: number,
	animationStrikes: number,
	animationSeconds: number,
}

export type RollResponse = {
	ok: boolean,
	error: ErrorCode?,
	-- Present on a successful "start": the slider to display.
	slider: RollSlider?,
	outcome: RollOutcome?,
	state: PlayerState?,
	serverTime: number,
	cooldownSeconds: number?,
}

-- Upgrade: the client names a track only; the server computes the cost and
-- new level from Config and its own copy of the state.
export type UpgradeRequest = {
	track: UpgradeTrack,
}

export type UpgradeResponse = {
	ok: boolean,
	error: ErrorCode?,
	track: UpgradeTrack?,
	newLevel: number?,
	costPaid: number?,
	state: PlayerState?,
	serverTime: number,
}

-- Dark Matter tree purchase (agent-board #584, DESIGN section 8): the
-- client names a node only; the server computes cost/rank from Config
-- and its own state. Costs confirmed by owner (#574 item 3a).
export type DmTreePurchaseRequest = {
	node: DmTreeNode,
}
export type DmTreePurchaseResponse = {
	ok: boolean,
	error: ErrorCode?,
	node: DmTreeNode?,
	newRank: number?,
	costPaid: number?,
	state: PlayerState?,
	serverTime: number,
}

-- Shard crafting (agent-board #585, DESIGN section 5): the client
-- names a chosen missing body only; the server looks up its tier and
-- craft cost in Config and checks ownership/shards from its own
-- state. Costs confirmed by owner (#574 item 3b); Event Horizon and
-- Common-Rare bodies have no craft cost and are not craftable.
export type CraftRequest = {
	bodyId: string,
}
export type CraftResponse = {
	ok: boolean,
	error: ErrorCode?,
	bodyId: string?,
	costPaid: number?,
	slotted: boolean?,
	state: PlayerState?,
	serverTime: number,
}

-- Sell / fuse (agent-board #634, DESIGN section 5): the client names
-- owned body ids only; the server computes the sell value / fuse
-- result (shared SellFuse math) and checks ownership, tier, and
-- forge-in-progress from its own state. No amounts, rarities, or
-- result choices ever cross the wire.
export type SellRequest = {
	bodyId: string,
}
export type SellResponse = {
	ok: boolean,
	error: ErrorCode?,
	bodyId: string?,
	value: number?,
	state: PlayerState?,
	serverTime: number,
}

export type FuseRequest = {
	bodyIds: { string },
}
export type FuseResponse = {
	ok: boolean,
	error: ErrorCode?,
	resultBodyId: string?,
	resultTier: RarityTier?,
	mutation: Mutation?,
	alreadyOwned: boolean?,
	mutationUpgrade: boolean?,
	salvageStardust: number?,
	shardsGained: number?,
	slotted: boolean?,
	state: PlayerState?,
	serverTime: number,
}

-- Prestige: preview first (exact Dark Matter gain and what resets/keeps is
-- shown from Config rules), then a confirmed request. No prestige without
-- the preview step in the UI flow (#406 section 8).
export type PrestigePreviewRequest = {}

export type PrestigePreview = {
	canPrestige: boolean,
	darkMatterGain: number,
	requiredRunStardust: number,
	runStardust: number,
	serverTime: number,
}

export type PrestigeRequest = {
	confirm: boolean,
}

export type PrestigeResponse = {
	ok: boolean,
	error: ErrorCode?,
	darkMatterGain: number?,
	state: PlayerState?,
	serverTime: number,
}

-- State-sync: GetState is the client pull (on join / reconnect); the
-- StateSync RemoteEvent is the server push after any state change.
-- `revision` increases monotonically within a session so the client can
-- drop stale pushes that arrive after a newer response.
export type GetStateRequest = {}

-- Transient per-session info (agent-board #526): server-computed facts
-- about this join/server that are never persisted in PlayerState -- the
-- offline earnings settled at load (Welcome Back modal) and the friend
-- boost for friends currently in this server (bottom-right label). The
-- client only displays these; it never sends them back.
export type SessionInfo = {
	offlineAmount: number,
	offlineCreditedSeconds: number,
	offlineElapsedSeconds: number,
	offlineCapHours: number,
	offlineRateFraction: number,
	friendCount: number,
	friendBoostPercent: number,
}

export type StateSync = {
	state: PlayerState,
	serverTime: number,
	revision: number,
	session: SessionInfo?,
}

-- Scaffold ping round-trip, kept for connection checks.
export type PingRequest = {
	sentAt: number,
}

export type PingResponse = {
	serverTime: number,
	echo: number,
}

local upgradeTracks: { [string]: boolean } = {
	RollSpeed = true,
	Telescope = true,
	Forge = true,
	OrbitSlots = true,
}

local mutations: { [string]: boolean } = {
	None = true,
	Ringed = true,
	Binary = true,
	Unstable = true,
	VoidTouched = true,
}

local dmTreeNodes: { [string]: boolean } = {
	StartSlots8 = true,
	LuckPlus2 = true,
	EpicPity40 = true,
	ForgeStart3 = true,
	OfflineCap16h = true,
	SlotAndTelescopeStart = true,
}

local stateSyncKeys: { [string]: boolean } = { state = true, serverTime = true, revision = true, session = true }

local sessionFields = {
	"offlineAmount",
	"offlineCreditedSeconds",
	"offlineElapsedSeconds",
	"offlineCapHours",
	"offlineRateFraction",
	"friendCount",
	"friendBoostPercent",
}

local playerStateKeys: { [string]: boolean } = {
	version = true,
	stardust = true,
	shards = true,
	darkMatter = true,
	dmTree = true,
	ownedBodies = true,
	slottedBodyIds = true,
	upgrades = true,
	pity = true,
	indexDiscoveries = true,
	mutationDiscoveries = true,
	lifetime = true,
	lastSeenAt = true,
	settings = true,
}

local ownedBodyKeys: { [string]: boolean } = { bestMutation = true, timesRolled = true }
local settingsKeys: { [string]: boolean } = { quality = true }

local function isEmptyTable(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	return next(value) == nil
end

local function hasOnlyKeys(value: { [any]: any }, allowed: { [string]: boolean }): boolean
	for key in pairs(value) do
		if typeof(key) ~= "string" or not allowed[key] then
			return false
		end
	end
	return true
end

local function isFiniteNumber(value: any): boolean
	return typeof(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Exact-shape number record: every listed field present and finite, no extras.
local function isNumberRecord(value: any, fields: { string }): boolean
	if typeof(value) ~= "table" then
		return false
	end
	local allowed: { [string]: boolean } = {}
	for _, field in ipairs(fields) do
		allowed[field] = true
		if not isFiniteNumber(value[field]) then
			return false
		end
	end
	return hasOnlyKeys(value, allowed)
end

-- Sparse flag/rank record keyed by a known enum (dmTree, discoveries).
local function isEnumRecord(value: any, known: { [string]: boolean }, valuesAreNumbers: boolean): boolean
	if typeof(value) ~= "table" then
		return false
	end
	for key, entry in pairs(value) do
		if typeof(key) ~= "string" or not known[key] then
			return false
		end
		if valuesAreNumbers then
			if not isFiniteNumber(entry) then
				return false
			end
		elseif typeof(entry) ~= "boolean" then
			return false
		end
	end
	return true
end

local Types = {
	SchemaVersion = 2,
}

-- Fresh schema-v2 state for a new player. Every call returns independent
-- tables; callers may mutate the result freely.
function Types.defaultPlayerState(): PlayerState
	return {
		version = Types.SchemaVersion,
		stardust = 0,
		shards = 0,
		darkMatter = 0,
		dmTree = {},
		ownedBodies = {},
		slottedBodyIds = {},
		upgrades = {
			rollSpeed = 0,
			telescope = 0,
			forge = 0,
			orbitSlots = 0,
		},
		pity = {
			sinceEpic = 0,
			sinceLegendary = 0,
		},
		indexDiscoveries = {},
		mutationDiscoveries = {},
		lifetime = {
			rolls = 0,
			stardustThisRun = 0,
			stardustAllTime = 0,
			prestiges = 0,
		},
		lastSeenAt = 0,
		settings = {
			quality = "High",
		},
	}
end

-- Empty-intent requests (prestige preview, get-state): nil or an
-- empty table. Any field at all (an amount, a rarity, a timestamp) fails.
function Types.isEmptyRequest(value: any): boolean
	return value == nil or isEmptyTable(value)
end

-- Roll intent (#606): exact shape { action = "start" | "strike" }.
-- A forged marker position/accuracy/rarity field fails here, before
-- any server state is touched.
function Types.isRollRequest(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	if not hasOnlyKeys(value, { action = true }) then
		return false
	end
	return value.action == "start" or value.action == "strike"
end

function Types.isUpgradeRequest(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	if not hasOnlyKeys(value, { track = true }) then
		return false
	end
	return typeof(value.track) == "string" and upgradeTracks[value.track] == true
end

function Types.isDmTreePurchaseRequest(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	if not hasOnlyKeys(value, { node = true }) then
		return false
	end
	return typeof(value.node) == "string" and dmTreeNodes[value.node] == true
end

-- Body ids are Config-owned (not enumerated here); exact shape and a
-- bounded string only -- Craft.craft rejects unknown ids server-side.
function Types.isCraftRequest(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	if not hasOnlyKeys(value, { bodyId = true }) then
		return false
	end
	return typeof(value.bodyId) == "string" and #value.bodyId >= 1 and #value.bodyId <= 64
end

-- Sell intent (#634): exact shape, bounded body id string only --
-- SellFuse rejects unknown/unowned ids server-side.
function Types.isSellRequest(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	if not hasOnlyKeys(value, { bodyId = true }) then
		return false
	end
	return typeof(value.bodyId) == "string" and #value.bodyId >= 1 and #value.bodyId <= 64
end

-- Fuse intent (#634): exact shape with exactly three body id strings
-- (Config.FuseBodyCount). Duplicates, mixed tiers, unowned bodies,
-- and top-tier inputs are SellFuse's server-side rejects; a forged
-- amount/result field fails here before any state is touched.
function Types.isFuseRequest(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	if not hasOnlyKeys(value, { bodyIds = true }) then
		return false
	end
	local bodyIds = value.bodyIds
	if typeof(bodyIds) ~= "table" or #bodyIds ~= 3 then
		return false
	end
	local count = 0
	for index, bodyId in pairs(bodyIds) do
		count += 1
		if typeof(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > 3 then
			return false
		end
		if typeof(bodyId) ~= "string" or #bodyId < 1 or #bodyId > 64 then
			return false
		end
	end
	return count == 3
end

function Types.isPrestigeRequest(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	if not hasOnlyKeys(value, { confirm = true }) then
		return false
	end
	return value.confirm == true
end

-- StateSync payload guard (agent-board #586, cleanup 7b): the client
-- validates a GetState/StateSync payload through this instead of bare
-- `any` casts, so a malformed push degrades to "ignored" rather than
-- crashing render code that indexes state fields. Exact shape at every
-- level the client reads; `session` is optional, everything else in the
-- PlayerState/SessionInfo contract must be present and finite.
function Types.isStateSync(value: any): boolean
	if typeof(value) ~= "table" or not hasOnlyKeys(value, stateSyncKeys) then
		return false
	end
	if not isFiniteNumber(value.serverTime) or not isFiniteNumber(value.revision) or value.revision < 0 then
		return false
	end
	if value.session ~= nil and not isNumberRecord(value.session, sessionFields) then
		return false
	end
	local state = value.state
	if typeof(state) ~= "table" or not hasOnlyKeys(state, playerStateKeys) then
		return false
	end
	if state.version ~= Types.SchemaVersion then
		return false
	end
	local currenciesOk = isFiniteNumber(state.stardust)
		and isFiniteNumber(state.shards)
		and isFiniteNumber(state.darkMatter)
		and isFiniteNumber(state.lastSeenAt)
	if not currenciesOk then
		return false
	end
	if not isEnumRecord(state.dmTree, dmTreeNodes, true) then
		return false
	end
	if not isEnumRecord(state.mutationDiscoveries, mutations, false) then
		return false
	end
	-- Index discoveries key on body ids (Config-owned, not enumerated here).
	if typeof(state.indexDiscoveries) ~= "table" then
		return false
	end
	for key, entry in pairs(state.indexDiscoveries) do
		if typeof(key) ~= "string" or typeof(entry) ~= "boolean" then
			return false
		end
	end
	if typeof(state.ownedBodies) ~= "table" then
		return false
	end
	for key, rawBody in pairs(state.ownedBodies) do
		-- Untrusted-input validator: `any` until the shape checks pass.
		local body: any = rawBody
		if typeof(key) ~= "string" or typeof(body) ~= "table" or not hasOnlyKeys(body, ownedBodyKeys) then
			return false
		end
		local mutationOk = typeof(body.bestMutation) == "string" and mutations[body.bestMutation] == true
		if not mutationOk or not isFiniteNumber(body.timesRolled) then
			return false
		end
	end
	if typeof(state.slottedBodyIds) ~= "table" then
		return false
	end
	for index, bodyId in pairs(state.slottedBodyIds) do
		if typeof(index) ~= "number" or typeof(bodyId) ~= "string" then
			return false
		end
	end
	if not isNumberRecord(state.upgrades, { "rollSpeed", "telescope", "forge", "orbitSlots" }) then
		return false
	end
	if not isNumberRecord(state.pity, { "sinceEpic", "sinceLegendary" }) then
		return false
	end
	if not isNumberRecord(state.lifetime, { "rolls", "stardustThisRun", "stardustAllTime", "prestiges" }) then
		return false
	end
	local settings = state.settings
	if typeof(settings) ~= "table" or not hasOnlyKeys(settings, settingsKeys) then
		return false
	end
	return settings.quality == "High" or settings.quality == "Low"
end

return Types

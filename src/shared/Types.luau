--!strict
-- Shared contracts (T2, agent-board #413): player-state schema v1 and the
-- remote payload types for roll / upgrade / prestige / state-sync.
-- Balance values live in Config.luau (from docs/DESIGN.md, #406); this file
-- pins shapes only. Server-authoritative: clients send intent, never
-- amounts, rarities, or timestamps the server would trust. The is*Request
-- validators below are the first check every remote handler runs on
-- untrusted client arguments: exact shape, known enum values, no extras.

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

-- Purchasable upgrade tracks (#406 section 6). Auto-Roll is a lifetime-rolls
-- milestone / gamepass, not a Stardust track, so it is not listed here.
export type UpgradeTrack = "RollSpeed" | "Telescope" | "Forge" | "OrbitSlots"

-- Dark Matter tree nodes (#406 section 8). Costs/max ranks live in Config.
export type DmTreeNode =
	"StartSlots8"
	| "LuckPlus2"
	| "AutoRollStart"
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
	autoRoll: boolean,
	quality: "High" | "Low",
}

-- PlayerState schema v1 (#406 section 11). Persisted server-side via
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
	| "MaxLevel"
	| "PrestigeLocked"
	| "InvalidRequest"
	| "RateLimited"
	| "NotLoaded"

-- Roll: the request is empty intent. The server decides the body, mutation,
-- salvage, and shards, and returns the full outcome plus fresh state.
export type RollRequest = {}

export type RollOutcome = {
	bodyId: string,
	tier: RarityTier,
	mutation: Mutation,
	isNewDiscovery: boolean,
	isMutationUpgrade: boolean,
	duplicateStardust: number,
	shardsGained: number,
	slotted: boolean,
}

export type RollResponse = {
	ok: boolean,
	error: ErrorCode?,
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

local Types = {
	SchemaVersion = 1,
}

-- Fresh schema-v1 state for a new player. Every call returns independent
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
			autoRoll = false,
			quality = "High",
		},
	}
end

-- Empty-intent requests (roll, prestige preview, get-state): nil or an
-- empty table. Any field at all (an amount, a rarity, a timestamp) fails.
function Types.isEmptyRequest(value: any): boolean
	return value == nil or isEmptyTable(value)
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

function Types.isPrestigeRequest(value: any): boolean
	if typeof(value) ~= "table" then
		return false
	end
	if not hasOnlyKeys(value, { confirm = true }) then
		return false
	end
	return value.confirm == true
end

return Types

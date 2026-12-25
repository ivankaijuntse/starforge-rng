--!strict
-- Save-data schema, sanitizing, migration, and session-lock decisions
-- (T8, agent-board #438; docs/DESIGN.md section 11). Pure: no DataModel
-- dependencies, so Lune tests pin the save-parsing invariants headlessly.
-- DataService.luau owns the DataStore calls and every timestamp; this
-- module only decides what a stored value means.
--
-- Safety rules (Tier B, save-parsing):
-- - A missing save is a new player; a present-but-unreadable save is
--   never treated as new, so defaults can never overwrite real data.
-- - Corrupt or missing fields default individually; valid fields are
--   always kept (never wipe a whole save for one bad field).
-- - A save from a newer schema version is refused untouched: an old
--   server must not downgrade a newer save by overwriting it.
-- - Session lock: only the lock owner (or a stealer of a stale lock)
--   may write; a fresh lock held by another session blocks the write.

-- Mirrors Types.PlayerState / Types.SchemaVersion (src/shared/Types.luau;
-- keep in sync -- tests/data.spec.luau pins the agreement). The pure
-- module cannot require Types: on the server Types lives in
-- ReplicatedStorage, under Lune it is a relative path (Economy.luau
-- pattern).
export type MutationLike = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

-- Mirrors Types.DmTreeNode exactly (keep in sync), like Economy.luau:
-- a string indexer here would reject a real PlayerState (and this
-- state in Economy.applyOffline) under strict typechecking.
export type DmTreeNodeLike =
	"StartSlots8"
	| "LuckPlus2"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

export type OwnedBodyLike = {
	bestMutation: MutationLike,
	timesRolled: number,
}

export type PlayerStateLike = {
	version: number,
	stardust: number,
	shards: number,
	darkMatter: number,
	dmTree: { [DmTreeNodeLike]: number },
	ownedBodies: { [string]: OwnedBodyLike },
	slottedBodyIds: { string },
	upgrades: {
		rollSpeed: number,
		telescope: number,
		forge: number,
		orbitSlots: number,
	},
	pity: {
		sinceEpic: number,
		sinceLegendary: number,
	},
	indexDiscoveries: { [string]: boolean },
	mutationDiscoveries: { [string]: boolean },
	lifetime: {
		rolls: number,
		stardustThisRun: number,
		stardustAllTime: number,
		prestiges: number,
	},
	lastSeenAt: number,
	settings: {
		quality: string,
	},
}

-- What actually sits in the DataStore under one player key. `state` is
-- the PlayerState; the envelope carries the schema version and the
-- session lock around it. sessionId/lockedAt are absent when no live
-- session holds the save.
export type SaveEnvelope = {
	schemaVersion: number,
	sessionId: string?,
	lockedAt: number?,
	savedAt: number,
	state: PlayerStateLike,
}

-- "new": no save existed, state is a fresh default.
-- "loaded": save parsed (and migrated/sanitized) into state.
-- "future-version" / "corrupt": state is nil; the caller must not save
-- over the stored value in this session.
export type LoadStatus = "new" | "loaded" | "future-version" | "corrupt"

-- "acquire-new": no lock present. "acquire-ours": we already hold it.
-- "steal-stale": another session's lock is older than the timeout (its
-- server presumably died). "locked": a live other session holds it.
export type LockDecision = "acquire-new" | "acquire-ours" | "steal-stale" | "locked"

-- Saving an already-loaded record is stricter than acquiring: only
-- exact lock ownership may write. An unlocked, foreign-locked (fresh
-- or stale), missing, or bare stored value means this session no
-- longer owns the save (e.g. it stalled past the lock timeout and
-- another session took over, then released) -- writing would
-- overwrite that session's newer progress.
export type SaveDecision = "save" | "lock-lost"

local VALID_MUTATIONS: { [string]: boolean } = {
	None = true,
	Ringed = true,
	Binary = true,
	Unstable = true,
	VoidTouched = true,
}

-- Mirrors Types.DmTreeNode (keep in sync).
local VALID_DM_NODES: { [string]: boolean } = {
	StartSlots8 = true,
	LuckPlus2 = true,
	EpicPity40 = true,
	ForgeStart3 = true,
	OfflineCap16h = true,
	SlotAndTelescopeStart = true,
}

-- Counts (shards, Dark Matter, upgrade/pity/roll levels, timestamps)
-- are capped far above any reachable value so a corrupt or tampered
-- huge count cannot poison later math with inf/nan.
local MAX_COUNT = 1e15
-- Stardust amounts get a far higher cap (agent-board #478): late-game
-- income reaches ~1e15 stardust/sec (VoidTouched Event Horizon +
-- Forge 15 + 100 unspent Dark Matter), so a 1e15 cap silently
-- truncated legitimately earned balances and lifetime totals on
-- every save/load round-trip. 1e100 is unreachable at any income the
-- current Config can produce, yet still finite-bounded: additions and
-- the prestige sqrt stay far from overflow, so a corrupt huge value
-- clamps instead of turning into inf (which the sanitizer defaults).
local MAX_CURRENCY_AMOUNT = 1e100

local DataSchema = {
	-- Mirrors Types.SchemaVersion.
	CurrentSchemaVersion = 2,
	-- A lock not refreshed for this long belongs to a dead session.
	-- DataService autosaves (refreshing lockedAt) well inside it.
	LockTimeoutSeconds = 180,
	StoreName = "StarforgePlayerData_v1",
}

-- Lock identity for one player connection (agent-board #466). The
-- connectionId must be unique per join (DataService generates a GUID
-- per load and retains it on the record for every save that
-- connection makes): server + UserId alone would let a same-server
-- rejoin share ownership with the previous connection, whose pending
-- final save could then overwrite -- or release the lock of -- the
-- new session. With a per-connection id the old connection's late
-- save fails exact ownership (saveDecision) and the new connection
-- waits out / is refused by the old lock (lockDecision) instead.
function DataSchema.sessionIdFor(serverSessionId: string, userId: number, connectionId: string): string
	assert(serverSessionId ~= "", "serverSessionId must not be empty")
	assert(connectionId ~= "", "connectionId must not be empty")
	return serverSessionId .. ":" .. tostring(userId) .. ":" .. connectionId
end

function DataSchema.keyForUserId(userId: number): string
	assert(userId > 0 and userId % 1 == 0, "userId must be a positive integer")
	return "player_" .. tostring(userId)
end

-- Studio simulated (multiplayer test) players have negative UserIds.
-- The in-memory mock store keys them separately so the mock path
-- works in Studio while production key validation above stays strict:
-- a negative id can never reach a real DataStore key.
function DataSchema.mockKeyForUserId(userId: number): string
	assert(userId ~= 0 and userId % 1 == 0, "userId must be a nonzero integer")
	return "mock_player_" .. tostring(userId)
end

-- Fresh schema-v2 state; mirrors Types.defaultPlayerState().
function DataSchema.defaultState(): PlayerStateLike
	return {
		version = DataSchema.CurrentSchemaVersion,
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

local function isFiniteNumber(value: any): boolean
	return typeof(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function nonNegative(value: any, fallback: number, cap: number?): number
	if not isFiniteNumber(value) then
		return fallback
	end
	return math.clamp(value, 0, cap or MAX_COUNT)
end

-- Stardust balance / lifetime totals: see MAX_CURRENCY_AMOUNT.
local function currencyAmount(value: any, fallback: number): number
	return nonNegative(value, fallback, MAX_CURRENCY_AMOUNT)
end

local function nonNegativeInt(value: any, fallback: number): number
	return math.floor(nonNegative(value, fallback))
end

local function tableOrEmpty(value: any): { [any]: any }
	if typeof(value) == "table" then
		return value
	end
	return {}
end

-- Field-by-field sanitize of an untrusted stored state. Returns nil
-- only when the value is not a table at all; any table yields a usable
-- state with bad fields defaulted and good fields preserved. Unknown
-- extra fields are dropped (they belong to no known schema).
function DataSchema.sanitizeState(raw: any): PlayerStateLike?
	if typeof(raw) ~= "table" then
		return nil
	end
	local state = DataSchema.defaultState()
	state.stardust = currencyAmount(raw.stardust, 0)
	state.shards = nonNegativeInt(raw.shards, 0)
	state.darkMatter = nonNegativeInt(raw.darkMatter, 0)
	state.lastSeenAt = nonNegativeInt(raw.lastSeenAt, 0)

	for node, rank in pairs(tableOrEmpty(raw.dmTree)) do
		if typeof(node) == "string" and VALID_DM_NODES[node] then
			state.dmTree[node :: DmTreeNodeLike] = nonNegativeInt(rank, 0)
		end
	end
	-- Removed node refund (agent-board #607): the pre-v2 auto-roll DM
	-- node cost 2 Dark Matter (max rank 1); a v1 save that bought it
	-- gets the 2 DM back and the node is dropped, never stranded. The
	-- live state never carries the node, so buildEnvelope's sanitize
	-- pass cannot refund twice.
	local removedNodeRank = nonNegativeInt(tableOrEmpty(raw.dmTree).AutoRollStart, 0)
	if removedNodeRank > 0 then
		state.darkMatter += 2
	end

	for bodyId, owned in pairs(tableOrEmpty(raw.ownedBodies)) do
		if typeof(bodyId) == "string" and typeof(owned) == "table" then
			local mutation = owned.bestMutation
			state.ownedBodies[bodyId] = {
				bestMutation = if typeof(mutation) == "string" and VALID_MUTATIONS[mutation]
					then mutation :: MutationLike
					else "None",
				timesRolled = nonNegativeInt(owned.timesRolled, 0),
			}
		end
	end

	local seenSlotted: { [string]: boolean } = {}
	for _, bodyId in ipairs(tableOrEmpty(raw.slottedBodyIds)) do
		if typeof(bodyId) == "string" and not seenSlotted[bodyId] then
			seenSlotted[bodyId] = true
			table.insert(state.slottedBodyIds, bodyId)
		end
	end

	local upgrades = tableOrEmpty(raw.upgrades)
	state.upgrades.rollSpeed = nonNegativeInt(upgrades.rollSpeed, 0)
	state.upgrades.telescope = nonNegativeInt(upgrades.telescope, 0)
	state.upgrades.forge = nonNegativeInt(upgrades.forge, 0)
	state.upgrades.orbitSlots = nonNegativeInt(upgrades.orbitSlots, 0)

	local pity = tableOrEmpty(raw.pity)
	state.pity.sinceEpic = nonNegativeInt(pity.sinceEpic, 0)
	state.pity.sinceLegendary = nonNegativeInt(pity.sinceLegendary, 0)

	for bodyId, discovered in pairs(tableOrEmpty(raw.indexDiscoveries)) do
		if typeof(bodyId) == "string" and discovered == true then
			state.indexDiscoveries[bodyId] = true
		end
	end
	for mutation, discovered in pairs(tableOrEmpty(raw.mutationDiscoveries)) do
		if typeof(mutation) == "string" and VALID_MUTATIONS[mutation] and discovered == true then
			state.mutationDiscoveries[mutation] = true
		end
	end

	local lifetime = tableOrEmpty(raw.lifetime)
	state.lifetime.rolls = nonNegativeInt(lifetime.rolls, 0)
	state.lifetime.stardustThisRun = currencyAmount(lifetime.stardustThisRun, 0)
	state.lifetime.stardustAllTime = currencyAmount(lifetime.stardustAllTime, 0)
	state.lifetime.prestiges = nonNegativeInt(lifetime.prestiges, 0)

	local settings = tableOrEmpty(raw.settings)
	state.settings.quality = if settings.quality == "Low" then "Low" else "High"

	return state
end

-- Migrations: one step per version bump, applied in order until the
-- state reaches CurrentSchemaVersion. Version 0 is the pre-envelope
-- shape (a bare state table, possibly missing newer fields) and v1
-- still carried the removed auto-roll setting/node (#607); for both,
-- migrating is exactly the sanitize pass in parseSave (unknown fields
-- dropped, removed node refunded), so the steps are no-op markers.
local migrations: { [number]: (rawState: { [any]: any }) -> { [any]: any } } = {
	[0] = function(rawState)
		return rawState
	end,
	[1] = function(rawState)
		return rawState
	end,
}

local function schemaVersionOf(raw: { [any]: any }, rawState: any): number
	if isFiniteNumber(raw.schemaVersion) then
		return math.floor(raw.schemaVersion)
	end
	if typeof(rawState) == "table" and isFiniteNumber(rawState.version) then
		return math.floor(rawState.version)
	end
	return 0
end

-- Parse a stored DataStore value into a playable state. See LoadStatus
-- for the contract; the caller may only ever save when the status is
-- "new" or "loaded" (canOverwrite).
function DataSchema.parseSave(raw: any): (PlayerStateLike?, LoadStatus)
	if raw == nil then
		return DataSchema.defaultState(), "new"
	end
	if typeof(raw) ~= "table" then
		return nil, "corrupt"
	end
	-- Envelope shape carries the state; a bare table is a pre-envelope
	-- (v0) state saved directly. Any envelope field marks the value as
	-- envelope-shaped: a malformed envelope (schemaVersion present but
	-- state missing/not a table, a non-number schemaVersion, lock
	-- fields with no state) is corrupt, never a bare v0 state to
	-- sanitize into defaults that would overwrite the stored record.
	-- A genuine v0 state has none of these fields.
	local envelopeShaped = raw.schemaVersion ~= nil or raw.state ~= nil or raw.sessionId ~= nil or raw.savedAt ~= nil
	local rawState: any = raw
	if envelopeShaped then
		if raw.schemaVersion ~= nil and not isFiniteNumber(raw.schemaVersion) then
			return nil, "corrupt"
		end
		local envelopeVersion = schemaVersionOf(raw, raw.state)
		if envelopeVersion > DataSchema.CurrentSchemaVersion then
			return nil, "future-version"
		end
		if typeof(raw.state) ~= "table" then
			return nil, "corrupt"
		end
		rawState = raw.state
	end
	local version = schemaVersionOf(raw, rawState)
	if version > DataSchema.CurrentSchemaVersion then
		return nil, "future-version"
	end
	if version < 0 then
		return nil, "corrupt"
	end
	local migrated: { [any]: any } = rawState
	while version < DataSchema.CurrentSchemaVersion do
		local step = migrations[version]
		if step == nil then
			return nil, "corrupt"
		end
		migrated = step(migrated)
		version += 1
	end
	local state = DataSchema.sanitizeState(migrated)
	if state == nil then
		return nil, "corrupt"
	end
	return state, "loaded"
end

function DataSchema.canOverwrite(status: LoadStatus): boolean
	return status == "new" or status == "loaded"
end

-- Decide whether this session may take the lock on a stored value.
-- A corrupt/future value still reports its lock fields if present, but
-- parseSave refusal is what protects it; the lock only arbitrates
-- between live sessions.
function DataSchema.lockDecision(raw: any, sessionId: string, now: number): LockDecision
	if typeof(raw) ~= "table" then
		return "acquire-new"
	end
	local holder = raw.sessionId
	if typeof(holder) ~= "string" or holder == "" then
		return "acquire-new"
	end
	if holder == sessionId then
		return "acquire-ours"
	end
	local lockedAt = raw.lockedAt
	if not isFiniteNumber(lockedAt) or now - lockedAt > DataSchema.LockTimeoutSeconds then
		return "steal-stale"
	end
	return "locked"
end

-- Decide whether this session may save over a stored value it already
-- loaded. See SaveDecision: exact lock ownership only, no stealing
-- and no writing an unlocked value.
function DataSchema.saveDecision(raw: any, sessionId: string): SaveDecision
	if typeof(raw) == "table" and raw.sessionId == sessionId and sessionId ~= "" then
		return "save"
	end
	return "lock-lost"
end

-- Build the envelope to store. The state is sanitized into a fresh
-- table, so the stored value is a snapshot: later mutation of the live
-- state cannot leak into it, and a corrupt in-memory state yields nil
-- (refuse to save) instead of defaults overwriting good data.
-- keepLock=false releases the session lock (final save on leave).
function DataSchema.buildEnvelope(
	state: PlayerStateLike,
	sessionId: string,
	now: number,
	keepLock: boolean
): SaveEnvelope?
	local snapshot = DataSchema.sanitizeState(state)
	if snapshot == nil then
		return nil
	end
	snapshot.lastSeenAt = math.floor(now)
	return {
		schemaVersion = DataSchema.CurrentSchemaVersion,
		sessionId = if keepLock then sessionId else nil,
		lockedAt = if keepLock then math.floor(now) else nil,
		savedAt = math.floor(now),
		state = snapshot,
	}
end

-- Deterministic exponential backoff for DataStore retries: attempt 1
-- waits 1s, then 2/4/8/16, capped at 30s. Callers add their own jitter
-- if they want it; the schedule itself is pinned by tests.
function DataSchema.backoffSeconds(attempt: number): number
	assert(attempt >= 1 and attempt % 1 == 0, "attempt must be a positive integer")
	return math.min(30, 2 ^ (attempt - 1))
end

return DataSchema

--!strict
-- Pure-logic spec for T8 persistence (agent-board #438): DataSchema
-- save parsing, migration, session-lock decisions, and retry backoff.
-- The invariants that matter are data-safety ones: defaults never
-- overwrite a real save, corrupt fields default without wiping valid
-- ones, a newer schema is refused untouched, and only the lock owner
-- (or a stealer of a stale lock) may write. Runs headless under Lune;
-- DataService's DataStore calls are not exercised here.

local DataSchema = require("../src/server/DataSchema")
local Types = require("../src/shared/Types")

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- Schema mirrors Types (the pure module cannot require it).
	check(DataSchema.CurrentSchemaVersion == Types.SchemaVersion, "schema version mirrors Types.SchemaVersion")
	local defaults = DataSchema.defaultState()
	local typesDefaults = Types.defaultPlayerState()
	check(defaults.version == typesDefaults.version, "default version matches Types")
	check(defaults.stardust == typesDefaults.stardust, "default stardust matches Types")
	check(defaults.settings.quality == typesDefaults.settings.quality, "default quality matches Types")
	check(defaults.settings.autoRoll == typesDefaults.settings.autoRoll, "default autoRoll matches Types")
	check(defaults.upgrades.rollSpeed == typesDefaults.upgrades.rollSpeed, "default upgrades match Types")
	check(defaults.pity.sinceEpic == typesDefaults.pity.sinceEpic, "default pity matches Types")
	check(defaults.lastSeenAt == typesDefaults.lastSeenAt, "default lastSeenAt matches Types")

	check(DataSchema.keyForUserId(12345) == "player_12345", "DataStore key is player_<userId>")

	-- Missing save = new player on fresh, independent defaults.
	local newState, newStatus = DataSchema.parseSave(nil)
	check(newStatus == "new", "nil save is a new player")
	check(newState ~= nil and newState.stardust == 0, "new player starts at zero stardust")
	check(DataSchema.canOverwrite(newStatus), "new player may be saved")
	if newState ~= nil then
		newState.stardust = 999
		local again = DataSchema.parseSave(nil)
		check(again ~= nil and again.stardust == 0, "default states are independent tables")
	end

	-- Envelope round-trip preserves progress.
	local played = DataSchema.defaultState()
	played.stardust = 1234.5
	played.shards = 7
	played.ownedBodies["pulsar"] = { bestMutation = "Ringed", timesRolled = 3 }
	played.slottedBodyIds = { "pulsar" }
	played.pity.sinceEpic = 41
	played.indexDiscoveries["pulsar"] = true
	local envelope = DataSchema.buildEnvelope(played, "session-a", 1_700_000_000, true)
	check(envelope ~= nil, "envelope builds from a live state")
	if envelope ~= nil then
		check(envelope.schemaVersion == DataSchema.CurrentSchemaVersion, "envelope carries schema version")
		check(envelope.sessionId == "session-a", "envelope carries the lock owner")
		check(envelope.lockedAt == 1_700_000_000, "envelope carries the lock time")
		check(envelope.state.lastSeenAt == 1_700_000_000, "save stamps lastSeenAt")
		local loaded, status = DataSchema.parseSave(envelope)
		check(status == "loaded", "envelope parses as loaded")
		check(loaded ~= nil and loaded.stardust == 1234.5, "round-trip keeps stardust")
		check(loaded ~= nil and loaded.shards == 7, "round-trip keeps shards")
		check(loaded ~= nil and loaded.pity.sinceEpic == 41, "round-trip keeps pity")
		check(loaded ~= nil and loaded.ownedBodies["pulsar"].bestMutation == "Ringed", "round-trip keeps owned bodies")
		-- Snapshot isolation: mutating the live state after building the
		-- envelope must not leak into the stored value.
		played.stardust = 5555
		check(envelope.state.stardust == 1234.5, "envelope is a snapshot, not an alias")
	end

	-- Releasing the lock clears the lock fields.
	local released = DataSchema.buildEnvelope(played, "session-a", 1_700_000_100, false)
	check(released ~= nil and released.sessionId == nil, "released envelope has no lock owner")
	check(released ~= nil and released.lockedAt == nil, "released envelope has no lock time")

	-- A corrupt in-memory state refuses to build an envelope rather
	-- than saving defaults over good data.
	check(DataSchema.buildEnvelope(nil :: any, "session-a", 0, true) == nil, "corrupt state builds no envelope")

	-- Old-save fixture: a bare pre-envelope (v0) state with fields that
	-- did not exist yet missing entirely. Present fields survive,
	-- missing ones default, version migrates to current.
	local oldSave = {
		stardust = 500,
		ownedBodies = { ["dust-comet"] = { bestMutation = "Binary", timesRolled = 12 } },
		lifetime = { rolls = 88 },
	}
	local migrated, migratedStatus = DataSchema.parseSave(oldSave)
	check(migratedStatus == "loaded", "v0 bare save loads")
	check(migrated ~= nil and migrated.stardust == 500, "v0 migration keeps stardust")
	check(migrated ~= nil and migrated.lifetime.rolls == 88, "v0 migration keeps lifetime rolls")
	check(migrated ~= nil and migrated.shards == 0, "v0 migration defaults missing shards")
	check(migrated ~= nil and migrated.settings.quality == "High", "v0 migration defaults settings")
	check(
		migrated ~= nil and migrated.version == DataSchema.CurrentSchemaVersion,
		"v0 migration lands on current schema version"
	)

	-- Newer schema: refused untouched, never overwritable.
	local futureState, futureStatus = DataSchema.parseSave({
		schemaVersion = DataSchema.CurrentSchemaVersion + 1,
		state = { stardust = 10 },
	})
	check(futureState == nil and futureStatus == "future-version", "future schema is refused")
	check(not DataSchema.canOverwrite(futureStatus), "future schema may not be overwritten")

	-- Corrupt stored values: refused, never treated as a new player.
	local corruptState, corruptStatus = DataSchema.parseSave("garbage")
	check(corruptState == nil and corruptStatus == "corrupt", "non-table save is corrupt")
	check(not DataSchema.canOverwrite(corruptStatus), "corrupt save may not be overwritten")
	local negativeState, negativeStatus = DataSchema.parseSave({ schemaVersion = -1, state = {} })
	check(negativeState == nil and negativeStatus == "corrupt", "negative schema version is corrupt")

	-- Field-level sanitize: bad fields default, good fields survive.
	local sanitized = DataSchema.sanitizeState({
		stardust = -50,
		shards = 3.9,
		darkMatter = math.huge,
		dmTree = { LuckPlus2 = 2, NotANode = 5 },
		ownedBodies = {
			["ice-chunk"] = { bestMutation = "Sparkly", timesRolled = -1 },
			["bad"] = "not-a-table",
		},
		slottedBodyIds = { "ice-chunk", "ice-chunk", 42, "dust-comet" },
		upgrades = { rollSpeed = 4, telescope = "lots" },
		pity = { sinceEpic = 0 / 0, sinceLegendary = 299 },
		indexDiscoveries = { ["ice-chunk"] = true, ["dust-comet"] = false },
		mutationDiscoveries = { Ringed = true, Sparkly = true },
		settings = { autoRoll = true, quality = "Ultra" },
		unknownFutureField = { nested = true },
	})
	check(sanitized ~= nil, "table state sanitizes")
	if sanitized ~= nil then
		check(sanitized.stardust == 0, "negative stardust clamps to zero")
		check(sanitized.shards == 3, "fractional shards floor")
		check(sanitized.darkMatter == 0, "infinite dark matter defaults")
		check(sanitized.dmTree["LuckPlus2"] == 2, "known DM node kept")
		check(sanitized.dmTree["NotANode"] == nil, "unknown DM node dropped")
		check(sanitized.ownedBodies["ice-chunk"].bestMutation == "None", "unknown mutation defaults to None")
		check(sanitized.ownedBodies["ice-chunk"].timesRolled == 0, "negative timesRolled clamps")
		check(sanitized.ownedBodies["bad"] == nil, "non-table owned body dropped")
		check(#sanitized.slottedBodyIds == 2, "slotted ids dedupe and drop non-strings")
		check(sanitized.upgrades.rollSpeed == 4, "valid upgrade level kept")
		check(sanitized.upgrades.telescope == 0, "non-number upgrade level defaults")
		check(sanitized.pity.sinceEpic == 0, "NaN pity defaults")
		check(sanitized.pity.sinceLegendary == 299, "valid pity kept")
		check(sanitized.indexDiscoveries["ice-chunk"] == true, "discovery kept")
		check(sanitized.indexDiscoveries["dust-comet"] == nil, "false discovery dropped")
		check(sanitized.mutationDiscoveries["Ringed"] == true, "mutation discovery kept")
		check(sanitized.mutationDiscoveries["Sparkly"] == nil, "unknown mutation discovery dropped")
		check(sanitized.settings.autoRoll == true, "autoRoll kept")
		check(sanitized.settings.quality == "High", "unknown quality defaults to High")
	end
	check(DataSchema.sanitizeState(42) == nil, "non-table state sanitizes to nil")

	-- Session-lock decisions.
	local now = 1_700_000_000
	check(DataSchema.lockDecision(nil, "session-a", now) == "acquire-new", "no save means no lock")
	check(DataSchema.lockDecision({ state = {} }, "session-a", now) == "acquire-new", "unlocked envelope is acquirable")
	check(
		DataSchema.lockDecision({ sessionId = "session-a", lockedAt = now }, "session-a", now) == "acquire-ours",
		"our own lock is ours"
	)
	check(
		DataSchema.lockDecision({ sessionId = "session-b", lockedAt = now - 10 }, "session-a", now) == "locked",
		"fresh foreign lock blocks"
	)
	check(
		DataSchema.lockDecision(
			{ sessionId = "session-b", lockedAt = now - DataSchema.LockTimeoutSeconds },
			"session-a",
			now
		) == "locked",
		"lock exactly at the timeout is not yet stale"
	)
	check(
		DataSchema.lockDecision(
			{ sessionId = "session-b", lockedAt = now - DataSchema.LockTimeoutSeconds - 1 },
			"session-a",
			now
		) == "steal-stale",
		"lock past the timeout is stealable"
	)
	check(
		DataSchema.lockDecision({ sessionId = "session-b" }, "session-a", now) == "steal-stale",
		"lock without a timestamp is stealable"
	)
	check(
		DataSchema.lockDecision({ sessionId = "", lockedAt = now }, "session-a", now) == "acquire-new",
		"empty lock owner means no lock"
	)

	-- Retry backoff: 1/2/4/8/16 then capped at 30.
	local expectedBackoff = { 1, 2, 4, 8, 16, 30, 30 }
	for attempt, expected in ipairs(expectedBackoff) do
		check(DataSchema.backoffSeconds(attempt) == expected, "backoff attempt " .. attempt)
	end

	return checks
end

return run

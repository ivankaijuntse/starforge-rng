--!strict
-- Pure-logic spec for T8 persistence (agent-board #438): DataSchema
-- save parsing, migration, session-lock decisions, and retry backoff.
-- The invariants that matter are data-safety ones: defaults never
-- overwrite a real save, corrupt fields default without wiping valid
-- ones, a newer schema is refused untouched, and only the lock owner
-- (or a stealer of a stale lock) may write. Runs headless under Lune;
-- DataService's DataStore calls are not exercised here.

local Config = require("../src/shared/Config")
local DataSchema = require("../src/server/DataSchema")
local Economy = require("../src/server/Economy")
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
	check(defaults.upgrades.rollSpeed == typesDefaults.upgrades.rollSpeed, "default upgrades match Types")
	check(defaults.pity.sinceEpic == typesDefaults.pity.sinceEpic, "default pity matches Types")
	check(defaults.lastSeenAt == typesDefaults.lastSeenAt, "default lastSeenAt matches Types")

	check(DataSchema.keyForUserId(12345) == "player_12345", "DataStore key is player_<userId>")

	-- Studio simulated players (negative UserIds) key only the mock
	-- store; production key validation stays strict.
	check(DataSchema.mockKeyForUserId(-2) == "mock_player_-2", "mock key accepts simulated negative id")
	check(DataSchema.mockKeyForUserId(12345) == "mock_player_12345", "mock key accepts a real id in Studio")
	check(not pcall(DataSchema.keyForUserId, -2), "production key refuses a negative id")
	check(not pcall(DataSchema.mockKeyForUserId, 0), "mock key refuses zero")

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

	-- Late-game balances above the old 1e15 cap round-trip intact
	-- (agent-board #478): ~1e15 stardust/sec is reachable late-game,
	-- so the currency cap must not truncate a legitimately earned
	-- balance or lifetime total on save/load. Counts keep the 1e15
	-- cap, and corrupt currency values still sanitize.
	local lateGame = DataSchema.defaultState()
	lateGame.stardust = 2.5e18
	lateGame.lifetime.stardustThisRun = 3e18
	lateGame.lifetime.stardustAllTime = 9e18
	local lateEnvelope = DataSchema.buildEnvelope(lateGame, "session-a", 1_700_000_200, true)
	check(lateEnvelope ~= nil, "late-game envelope builds")
	if lateEnvelope ~= nil then
		local lateLoaded, lateStatus = DataSchema.parseSave(lateEnvelope)
		check(lateStatus == "loaded", "late-game envelope parses as loaded")
		check(lateLoaded ~= nil and lateLoaded.stardust == 2.5e18, "above-1e15 stardust round-trips untruncated")
		check(
			lateLoaded ~= nil and lateLoaded.lifetime.stardustThisRun == 3e18,
			"above-1e15 run total round-trips untruncated"
		)
		check(
			lateLoaded ~= nil and lateLoaded.lifetime.stardustAllTime == 9e18,
			"above-1e15 all-time total round-trips untruncated"
		)
	end
	local capped = DataSchema.sanitizeState({
		stardust = 1e200,
		shards = 1e30,
		darkMatter = 1e30,
		lifetime = { stardustThisRun = math.huge, stardustAllTime = 0 / 0 },
	})
	check(capped ~= nil and capped.stardust == 1e100, "corrupt huge stardust clamps to the currency cap")
	check(capped ~= nil and capped.shards == 1e15, "shards keep the 1e15 count cap")
	check(capped ~= nil and capped.darkMatter == 1e15, "dark matter keeps the 1e15 count cap")
	check(capped ~= nil and capped.lifetime.stardustThisRun == 0, "infinite run total defaults")
	check(capped ~= nil and capped.lifetime.stardustAllTime == 0, "NaN all-time total defaults")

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

	-- Schema v1 fixture (#607): a v1 envelope still carrying the
	-- removed auto-roll setting and DM node loads, drops both, and
	-- refunds the node's 2 Dark Matter exactly once.
	local v1Save = {
		schemaVersion = 1,
		sessionId = "session-old",
		lockedAt = 1_700_000_000,
		savedAt = 1_700_000_000,
		state = {
			version = 1,
			stardust = 777,
			darkMatter = 3,
			dmTree = { AutoRollStart = 1, LuckPlus2 = 1 },
			settings = { autoRoll = true, quality = "Low" },
			lifetime = { rolls = 300 },
		},
	}
	local v1State, v1Status = DataSchema.parseSave(v1Save)
	check(v1Status == "loaded", "v1 save with removed fields loads")
	check(v1State ~= nil and v1State.stardust == 777, "v1 migration keeps stardust")
	check(v1State ~= nil and v1State.darkMatter == 5, "removed DM node refunds 2 Dark Matter")
	check(v1State ~= nil and v1State.dmTree.LuckPlus2 == 1, "v1 migration keeps other DM nodes")
	-- any: probing for the removed node the DmTreeNodeLike union refuses.
	check(v1State ~= nil and (v1State.dmTree :: any).AutoRollStart == nil, "removed DM node dropped")
	check(v1State ~= nil and v1State.settings.quality == "Low", "v1 migration keeps quality")
	check(v1State ~= nil and (v1State.settings :: any).autoRoll == nil, "removed setting dropped on load")
	check(
		v1State ~= nil and v1State.version == DataSchema.CurrentSchemaVersion,
		"v1 migration lands on current schema version"
	)
	if v1State ~= nil then
		local resaved = DataSchema.buildEnvelope(v1State, "session-new", 1_700_000_100, true)
		check(resaved ~= nil and resaved.state.darkMatter == 5, "refund does not repeat on re-save")
		check(resaved ~= nil and resaved.schemaVersion == 2, "re-save writes schema v2")
	end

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

	-- Malformed envelopes are corrupt, never a bare v0 state sanitized
	-- into defaults that would overwrite the stored record.
	local malformed: { any } = {
		{ schemaVersion = DataSchema.CurrentSchemaVersion },
		{ schemaVersion = DataSchema.CurrentSchemaVersion, state = "not-a-table" },
		{ schemaVersion = "1", state = {} },
		{ state = 42 },
		{ sessionId = "session-a", lockedAt = 1_700_000_000, savedAt = 1_700_000_000 },
		{ savedAt = 1_700_000_000, stardust = 500 },
	}
	for index, raw in ipairs(malformed) do
		local state, status = DataSchema.parseSave(raw)
		check(state == nil and status == "corrupt", "malformed envelope " .. index .. " is corrupt")
		check(not DataSchema.canOverwrite(status), "malformed envelope " .. index .. " may not be overwritten")
	end
	-- A future envelope stays future-version even with no state to read.
	local futureBareState, futureBareStatus =
		DataSchema.parseSave({ schemaVersion = DataSchema.CurrentSchemaVersion + 1 })
	check(futureBareState == nil and futureBareStatus == "future-version", "future envelope without state is refused")
	-- A genuine bare v0 state (no envelope fields) still migrates.
	local bareState, bareStatus = DataSchema.parseSave({ version = 0, stardust = 250 })
	check(bareStatus == "loaded" and bareState ~= nil and bareState.stardust == 250, "bare v0 state still loads")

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
		-- any: probing an unknown node name the DmTreeNodeLike union
		-- rightly refuses at typecheck time.
		check((sanitized.dmTree :: any)["NotANode"] == nil, "unknown DM node dropped")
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
		-- any: probing for the removed (#607) setting the type refuses;
		check((sanitized.settings :: any).autoRoll == nil, "removed auto-roll setting dropped")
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

	-- Save decisions: exact lock ownership only. A session that stalled
	-- past the timeout must not overwrite the takeover session's save,
	-- whether that session still holds the lock, holds a stale one, or
	-- already released it.
	check(
		DataSchema.saveDecision({ sessionId = "session-a", lockedAt = now, state = {} }, "session-a") == "save",
		"lock owner may save"
	)
	check(
		DataSchema.saveDecision({ sessionId = "session-b", lockedAt = now, state = {} }, "session-a") == "lock-lost",
		"fresh foreign lock blocks save"
	)
	check(
		DataSchema.saveDecision(
			{ sessionId = "session-b", lockedAt = now - DataSchema.LockTimeoutSeconds - 1, state = {} },
			"session-a"
		) == "lock-lost",
		"stale foreign lock still blocks save (no stealing on save)"
	)
	check(DataSchema.saveDecision({ state = {} }, "session-a") == "lock-lost", "unlocked stored value blocks save")
	check(DataSchema.saveDecision(nil, "session-a") == "lock-lost", "missing stored value blocks save")
	check(DataSchema.saveDecision({ stardust = 5 }, "session-a") == "lock-lost", "bare stored value blocks save")
	check(
		DataSchema.saveDecision({ sessionId = "", state = {} }, "") == "lock-lost",
		"empty session id never owns a save"
	)

	-- Per-connection lock identity (#466): same server + same player,
	-- different join => different lock owner. The previous
	-- connection's pending final save must neither overwrite nor
	-- release the new session's lock, and the new connection must
	-- not treat the old connection's fresh lock as its own.
	local oldConnection = DataSchema.sessionIdFor("server-a", 12345, "connection-1")
	local newConnection = DataSchema.sessionIdFor("server-a", 12345, "connection-2")
	check(oldConnection ~= newConnection, "rejoin on same server gets a distinct lock identity")
	check(
		DataSchema.sessionIdFor("server-a", 12345, "connection-1") == oldConnection,
		"one connection keeps one lock identity across its saves"
	)
	check(
		DataSchema.sessionIdFor("server-b", 12345, "connection-1") ~= oldConnection,
		"lock identity is scoped to the server session too"
	)
	local oldEnvelope = { sessionId = oldConnection, lockedAt = now, savedAt = now, state = {} }
	check(
		DataSchema.lockDecision(oldEnvelope, newConnection, now) == "locked",
		"new connection waits on previous connection's fresh lock"
	)
	local newEnvelope = { sessionId = newConnection, lockedAt = now, savedAt = now, state = {} }
	check(
		DataSchema.saveDecision(newEnvelope, oldConnection) == "lock-lost",
		"previous connection's late save cannot overwrite or release the new session"
	)
	check(DataSchema.saveDecision(newEnvelope, newConnection) == "save", "new connection saves under its own identity")

	-- Offline-credit checkpoint (board #473): the load transform settles
	-- offline credit BEFORE buildEnvelope stamps lastSeenAt, so the
	-- committed lock envelope already contains the credit. Pin that
	-- sequence: re-reading the committed envelope (leave during load,
	-- or an ambiguous-error retry) keeps the credited stardust and
	-- quotes a zero absence instead of discarding/double-crediting it.
	local absent = DataSchema.defaultState()
	absent.stardust = 100
	absent.ownedBodies["dust-comet"] = { bestMutation = "None", timesRolled = 1 }
	absent.slottedBodyIds = { "dust-comet" } -- 1/sec
	absent.lastSeenAt = now - 3600
	local stored = DataSchema.buildEnvelope(absent, "session-old", now - 3600, false)
	check(stored ~= nil, "stored envelope builds for offline checkpoint pin")
	if stored ~= nil then
		local parsed, parsedStatus = DataSchema.parseSave(stored)
		check(parsed ~= nil and parsedStatus == "loaded", "stored save parses for offline checkpoint pin")
		if parsed ~= nil then
			local quote = Economy.applyOffline(parsed, Config, now)
			check(quote.amount > 0, "absence quotes offline credit at load")
			local committed = DataSchema.buildEnvelope(parsed, "session-new", now, true)
			check(committed ~= nil, "lock envelope builds after offline settlement")
			if committed ~= nil then
				check(
					math.abs(committed.state.stardust - (100 + quote.amount)) < 1e-9,
					"committed checkpoint contains the offline credit"
				)
				check(committed.state.lastSeenAt == now, "committed checkpoint stamps lastSeenAt after settlement")
				local reread, rereadStatus = DataSchema.parseSave(committed)
				check(reread ~= nil and rereadStatus == "loaded", "committed envelope re-reads as loaded")
				if reread ~= nil then
					check(
						math.abs(reread.stardust - (100 + quote.amount)) < 1e-9,
						"re-read keeps credited stardust (leave-during-load loses nothing)"
					)
					check(
						Economy.applyOffline(reread, Config, now).amount == 0,
						"retry re-reading committed envelope credits no second absence"
					)
				end
			end
		end
	end

	-- Retry backoff: 1/2/4/8/16 then capped at 30.
	local expectedBackoff = { 1, 2, 4, 8, 16, 30, 30 }
	for attempt, expected in ipairs(expectedBackoff) do
		check(DataSchema.backoffSeconds(attempt) == expected, "backoff attempt " .. attempt)
	end

	return checks
end

return run

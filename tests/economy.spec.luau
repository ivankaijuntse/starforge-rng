--!strict
-- Pure-logic spec for T6 stardust tick + offline gains (agent-board
-- #437): income from slotted bodies only, Forge/Dark Matter multipliers,
-- tick crediting, offline rate/cap/minimum-absence, and agreement with
-- the client HUD estimate so displayed income matches ticked income.
-- Runs headless under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local Economy = require("../src/server/Economy")
local PlayerStates = require("../src/server/PlayerStates")
local HudMath = require("../src/client/HudMath")

local function approx(actual: number, expected: number): boolean
	return math.abs(actual - expected) < 1e-9
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	local function stateWith(slotted: { string }, mutation: string?)
		local state = Types.defaultPlayerState()
		for _, id in ipairs(slotted) do
			state.ownedBodies[id] = { bestMutation = (mutation or "None") :: any, timesRolled = 1 }
		end
		state.slottedBodyIds = slotted
		return state
	end

	-- Empty / unslotted states earn nothing.
	local empty = Types.defaultPlayerState()
	check(Economy.incomePerSecond(empty, Config) == 0, "empty state earns 0/sec")
	check(Economy.tick(empty, Config, 10) == 0 and empty.stardust == 0, "tick on empty state credits 0")
	local unslotted = stateWith({ "event-horizon" })
	unslotted.slottedBodyIds = {}
	check(Economy.incomePerSecond(unslotted, Config) == 0, "owned but unslotted body earns 0")

	-- Headline incomes from Config/DESIGN: tier base x body multiplier.
	check(approx(Economy.incomePerSecond(stateWith({ "dust-comet" }), Config), 1), "Dust Comet 1/sec")
	check(approx(Economy.incomePerSecond(stateWith({ "rusty-meteoroid" }), Config), 1.5), "Rusty Meteoroid 1.5/sec")
	check(approx(Economy.incomePerSecond(stateWith({ "golden-dwarf" }), Config), 52.5), "Golden Dwarf 52.5/sec")
	check(
		approx(Economy.incomePerSecond(stateWith({ "dust-comet", "rusty-meteoroid" }), Config), 2.5),
		"slotted incomes sum"
	)

	-- Mutation, Forge, and unspent Dark Matter multipliers stack.
	check(
		approx(Economy.incomePerSecond(stateWith({ "dust-comet" }, "Ringed"), Config), 2),
		"Ringed mutation doubles income"
	)
	check(
		approx(Economy.incomePerSecond(stateWith({ "dust-comet" }, "VoidTouched"), Config), 10),
		"Void-touched mutation 10x income"
	)
	local forged = stateWith({ "dust-comet" })
	forged.upgrades.forge = 2
	check(
		approx(Economy.incomePerSecond(forged, Config), Config.ForgeIncomeMultiplierPerLevel ^ 2),
		"Forge multiplies income per level"
	)
	local darkMatter = stateWith({ "dust-comet" })
	darkMatter.darkMatter = 3
	check(
		approx(Economy.incomePerSecond(darkMatter, Config), (1 + Config.UnspentDarkMatterIncomeBonus) ^ 3),
		"unspent Dark Matter bonus compounds"
	)

	-- Corrupt slotting cannot mint income: unknown ids, unowned ids,
	-- and duplicated ids are ignored / counted once.
	local corrupt = stateWith({ "dust-comet" })
	corrupt.slottedBodyIds = { "dust-comet", "dust-comet", "not-a-body", "event-horizon" }
	check(approx(Economy.incomePerSecond(corrupt, Config), 1), "duplicate/unknown/unowned slotted ids earn once/never")

	-- Tick credits balance and lifetime counters; bad elapsed is a no-op.
	local ticked = stateWith({ "golden-dwarf" })
	local gained = Economy.tick(ticked, Config, 4)
	check(approx(gained, 210), "tick returns credited amount")
	check(approx(ticked.stardust, 210), "tick credits stardust")
	check(approx(ticked.lifetime.stardustThisRun, 210), "tick credits run lifetime")
	check(approx(ticked.lifetime.stardustAllTime, 210), "tick credits all-time lifetime")
	check(Economy.tick(ticked, Config, 0) == 0, "zero elapsed tick credits 0")
	check(Economy.tick(ticked, Config, -5) == 0 and approx(ticked.stardust, 210), "negative elapsed credits 0")

	-- Server income agrees with the client HUD estimate (displayed =
	-- ticked) across mutation/Forge/Dark Matter combinations.
	for _, combo in ipairs({
		{ ids = { "dust-comet" }, mutation = "None", forge = 0, dm = 0 },
		{ ids = { "golden-dwarf", "quasar-seed" }, mutation = "Binary", forge = 5, dm = 2 },
		{ ids = { "event-horizon" }, mutation = "VoidTouched", forge = 15, dm = 10 },
	}) do
		local state = stateWith(combo.ids, combo.mutation)
		state.upgrades.forge = combo.forge
		state.darkMatter = combo.dm
		check(
			approx(Economy.incomePerSecond(state, Config), HudMath.incomePerSecond(state :: any, Config :: any)),
			"server income matches HUD estimate"
		)
	end

	-- Offline gains: 60% of rate, 5-minute minimum, 4h base cap (#526).
	local offline = stateWith({ "golden-dwarf" }) -- 52.5/sec
	local now = 1_700_000_000
	offline.lastSeenAt = 0
	check(Economy.offlineQuote(offline, Config, now).amount == 0, "never-seen player quotes 0 offline")
	offline.lastSeenAt = now - 4 * 60
	check(Economy.offlineQuote(offline, Config, now).amount == 0, "absence under 5 minutes quotes 0")
	offline.lastSeenAt = now - 3600
	local hour = Economy.offlineQuote(offline, Config, now)
	check(approx(hour.amount, 52.5 * 3600 * Config.OfflineRateFraction), "1h offline at 60% of rate")
	check(hour.creditedSeconds == 3600, "1h absence fully credited")
	offline.lastSeenAt = now - 24 * 3600
	local capped = Economy.offlineQuote(offline, Config, now)
	check(capped.creditedSeconds == Config.OfflineCapHours * 3600, "offline credited time capped at 4h")
	check(capped.capHours == 4 and approx(capped.rateFraction, 0.6), "quote carries cap/rate for the modal")
	check(
		approx(capped.amount, 52.5 * Config.OfflineCapHours * 3600 * Config.OfflineRateFraction),
		"capped offline amount"
	)
	offline.lastSeenAt = now + 3600
	check(Economy.offlineQuote(offline, Config, now).amount == 0, "clock skew backwards quotes 0")

	-- Cap upgrades: DM tree node 16h, Offline Vault pass 24h, best wins.
	local tree = stateWith({ "dust-comet" })
	check(Economy.offlineCapHours(tree, Config) == 4, "base offline cap 4h (#526)")
	tree.dmTree.OfflineCap16h = 1
	check(Economy.offlineCapHours(tree, Config) == 16, "OfflineCap16h node raises cap to 16h")
	check(Economy.offlineCapHours(tree, Config, true) == 24, "Offline Vault pass raises cap to 24h")
	check(Economy.offlineCapHours(stateWith({ "dust-comet" }), Config, true) == 24, "pass alone caps at 24h")

	-- applyOffline credits once, stamps lastSeenAt, never goes backwards.
	local applied = stateWith({ "dust-comet" })
	applied.lastSeenAt = now - 3600
	local quote = Economy.applyOffline(applied, Config, now)
	check(approx(quote.amount, 3600 * Config.OfflineRateFraction), "applyOffline amount at 1/sec")
	check(approx(applied.stardust, quote.amount), "applyOffline credits stardust")
	check(approx(applied.lifetime.stardustAllTime, quote.amount), "applyOffline credits lifetime")
	check(applied.lastSeenAt == now, "applyOffline stamps lastSeenAt")
	check(Economy.applyOffline(applied, Config, now).amount == 0, "second applyOffline for one join credits 0")
	Economy.applyOffline(applied, Config, now - 3600)
	check(applied.lastSeenAt == now, "lastSeenAt never moves backwards")

	-- Friend boost (#526): +15% income per friend in server, tick-only
	-- (offline quote above is unboosted), corrupt counts degrade to 0.
	check(Economy.friendBoostPercent(0, Config) == 0, "solo friend boost 0%")
	check(Economy.friendBoostPercent(1, Config) == 15, "one friend +15%")
	check(Economy.friendBoostPercent(3, Config) == 45, "three friends +45%")
	check(approx(Economy.friendBoostMultiplier(2, Config), 1.3), "two friends x1.30 income")
	check(Economy.friendBoostPercent(-2, Config) == 0, "negative friend count boosts 0")
	check(Economy.friendBoostPercent(0 / 0, Config) == 0, "NaN friend count boosts 0")
	check(Economy.friendBoostPercent(math.huge, Config) == 0, "inf friend count boosts 0")
	check(Economy.friendBoostPercent(1.9, Config) == 15, "fractional friend count floors")
	-- Cap (#635): +15%/friend capped at +50% total.
	check(Economy.friendBoostPercent(4, Config) == 50, "four friends capped at +50% (not +60%)")
	check(Economy.friendBoostPercent(10, Config) == 50, "ten friends still capped at +50%")
	check(approx(Economy.friendBoostMultiplier(10, Config), 1.5), "capped friend boost x1.50 income")
	local cappedTick = stateWith({ "dust-comet" }) -- 1/sec base
	check(approx(Economy.tick(cappedTick, Config, 10, 10), 15), "tick with 10 friends credits capped +50%")
	-- Pure server counting (#635): only server-checked friend pairs in
	-- the roster count -- non-friends/alts, self, duplicates, and
	-- Studio-simulated ids add nothing, whatever a client might claim
	-- (there is no client input to this path at all).
	local friendPairs: { [string]: boolean } = { ["1:2"] = true, ["1:3"] = true }
	local function areFriends(a: number, b: number): boolean
		return friendPairs[string.format("%d:%d", math.min(a, b), math.max(a, b))] == true
	end
	check(Economy.countFriendsInServer(1, { 1, 2, 3, 4 }, areFriends) == 2, "counts friends in server only")
	check(Economy.countFriendsInServer(1, { 1, 4, 5 }, areFriends) == 0, "non-friends in server add no boost")
	check(Economy.countFriendsInServer(1, { 2, 2, 3 }, areFriends) == 2, "duplicate roster ids count once")
	check(Economy.countFriendsInServer(1, { -1, 0, 2 }, areFriends) == 1, "simulated/invalid ids never count")
	check(Economy.countFriendsInServer(1, {}, areFriends) == 0, "solo roster counts zero friends")
	check(Economy.countFriendsInServer(-1, { 2, 3 }, areFriends) == 0, "simulated player gets no friend boost")
	check(
		Economy.countFriendsInServer(4, { 1, 2, 3, 4 }, areFriends) == 0,
		"friendship is per-player: non-friend of the group counts zero"
	)
	local boosted = stateWith({ "dust-comet" }) -- 1/sec base
	check(approx(Economy.tick(boosted, Config, 10, 2), 13), "tick with 2 friends credits +30%")
	check(approx(boosted.stardust, 13), "boosted tick credits balance")
	local solo = stateWith({ "dust-comet" })
	check(approx(Economy.tick(solo, Config, 10), 10), "tick without friend count is unboosted")
	-- Casts to any: HudMath takes its own structural StateLike/ConfigLike
	-- duplicates (client-side, union-typed tier/mutation/dmTree names),
	-- which the strict checker will not accept Types.PlayerState and the
	-- Config module as, even though every field read matches at runtime.
	check(
		approx(
			Economy.incomePerSecond(boosted, Config) * Economy.friendBoostMultiplier(2, Config),
			HudMath.incomePerSecond(boosted :: any, Config :: any, 30)
		),
		"HUD income estimate includes friend boost"
	)

	-- PlayerStates registry seam: first registration wins for defaults,
	-- explicit register replaces (DataStore load), revisions monotonic.
	local key = {}
	local first = Types.defaultPlayerState()
	local second = Types.defaultPlayerState()
	check(PlayerStates.registerIfAbsent(key, first), "registerIfAbsent registers first state")
	check(not PlayerStates.registerIfAbsent(key, second), "registerIfAbsent keeps existing state")
	check(PlayerStates.get(key) == first, "registry returns first state")
	check(PlayerStates.bumpRevision(key) == 1, "revision bumps to 1")
	PlayerStates.register(key, second)
	check(PlayerStates.get(key) == second, "register replaces state")
	check(PlayerStates.revision(key) == 1, "replacement keeps revision running")
	local payload = PlayerStates.syncPayload(key, now)
	check(payload ~= nil and payload.state == second and payload.serverTime == now, "sync payload shape")
	check(payload ~= nil and payload.revision == 1, "sync payload revision")
	-- Unified Welcome Back payload (#535): the sync payload carries
	-- session info only -- no duplicate offlineEarnings field.
	check(payload ~= nil and (payload :: any).offlineEarnings == nil, "no duplicate offlineEarnings field")
	check(payload ~= nil and payload.session == nil, "no session info by default")
	local visited = 0
	PlayerStates.forEach(function(k, _state)
		if k == key then
			visited += 1
		end
	end)
	check(visited == 1, "forEach visits registered state")
	-- Session info (#526): partial merges, survives register, rides the
	-- sync payload, session-only entries never look like loaded state.
	local sessionKey = {}
	PlayerStates.setSession(sessionKey, { friendCount = 2, friendBoostPercent = 30 })
	check(PlayerStates.get(sessionKey) == nil, "session-only entry has no state")
	check(PlayerStates.syncPayload(sessionKey, now) == nil, "session-only entry syncs nothing")
	PlayerStates.register(sessionKey, Types.defaultPlayerState())
	PlayerStates.setSession(sessionKey, { offlineAmount = 123, offlineCapHours = 4 })
	local sessionPayload = PlayerStates.syncPayload(sessionKey, now)
	check(
		sessionPayload ~= nil
			and sessionPayload.session ~= nil
			and sessionPayload.session.friendCount == 2
			and sessionPayload.session.offlineAmount == 123
			and sessionPayload.session.offlineCapHours == 4,
		"session fields merge and ride sync payload"
	)
	local visitedSessionOnly = 0
	local sessionOnlyKey = {}
	PlayerStates.setSession(sessionOnlyKey, { friendCount = 1 })
	PlayerStates.forEach(function(k, _state)
		if k == sessionOnlyKey then
			visitedSessionOnly += 1
		end
	end)
	check(visitedSessionOnly == 0, "forEach skips session-only entries")
	PlayerStates.remove(sessionKey)
	PlayerStates.remove(sessionOnlyKey)

	PlayerStates.remove(key)
	check(PlayerStates.get(key) == nil and PlayerStates.syncPayload(key, now) == nil, "remove unregisters")
	check(PlayerStates.bumpRevision(key) == 0, "bump on unknown key returns 0")

	return checks
end

return run

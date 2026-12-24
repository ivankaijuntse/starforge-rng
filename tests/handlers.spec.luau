--!strict
-- Handler-level reject/throttle spec (agent-board #449, prestige
-- handlers #461, pre-load gate #466): the GetState, StarforgeUpgrade,
-- StarforgePrestigePreview, and StarforgePrestige remote cores in
-- src/server/HandlerCore.luau, driven with the real Types validators,
-- Upgrades.purchase, and Prestige preview/apply, a fake clock, and a
-- fake registry. Pins malformed-request rejection, per-player
-- throttling inside the interval (boundary inclusive), other players
-- unaffected, the isLoaded pre-load gate on GetState/Upgrade, and that
-- rejected/throttled calls never reach the state lookup / purchase /
-- prestige / success push. Runs headless under Lune; no DataModel
-- dependencies.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local HandlerCore = require("../src/server/HandlerCore")
local Prestige = require("../src/server/Prestige")
local Upgrades = require("../src/server/Upgrades")

local function run(): number
	-- Fixed serverTime clock for handler invokes.
	local function at(serverTime: number): () -> number
		return function()
			return serverTime
		end
	end

	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- GetState: valid empty/nil requests return the sync payload.
	local payloadCalls = 0
	local getState = HandlerCore.newGetStateHandler({
		isEmptyRequest = Types.isEmptyRequest,
		isLoaded = function(_key: any)
			return true
		end,
		syncPayload = function(key: any, serverTime: number)
			payloadCalls += 1
			return { state = key, serverTime = serverTime, revision = payloadCalls }
		end,
	})
	local payload = getState.invoke("alice", {}, 100, at(1000))
	check(payload ~= nil and payload.state == "alice" and payload.serverTime == 1000, "GetState returns payload")
	check(payloadCalls == 1, "GetState valid call reaches syncPayload once")

	-- Repeat inside the 1s interval is throttled before the payload;
	-- another player is unaffected; the boundary itself is accepted.
	check(getState.invoke("alice", {}, 100.5, at(1000)) == nil, "GetState repeat inside 1s throttled")
	check(payloadCalls == 1, "throttled GetState never reaches syncPayload")
	check(getState.invoke("bob", {}, 100.5, at(1000)) ~= nil, "other player unaffected by GetState throttle")
	check(getState.invoke("alice", nil, 101, at(1001)) ~= nil, "GetState accepted at exactly the 1s boundary")

	-- Malformed requests are rejected without reaching the payload,
	-- and still consume the caller's throttle slot (the pre-#449
	-- inline handler stamped before validating; behavior unchanged).
	local beforeMalformed = payloadCalls
	check(getState.invoke("carol", { amount = 1e9 }, 200, at(2000)) == nil, "GetState rejects client-supplied fields")
	check(getState.invoke("carol", {}, 200.5, at(2000)) == nil, "malformed GetState still consumes the throttle slot")
	check(payloadCalls == beforeMalformed, "rejected GetState never reaches syncPayload")
	check(getState.invoke("carol", {}, 201, at(2001)) ~= nil, "GetState recovers after the interval")
	check(getState.invoke("dave", "roll", 300, at(3000)) == nil, "GetState rejects non-table request")
	check(getState.invoke("dave", 42, 301, at(3001)) == nil, "GetState rejects numeric request")

	-- Leaving clears the throttle: an immediate rejoin call succeeds.
	getState.forget("alice")
	check(getState.invoke("alice", {}, 101.1, at(1001)) ~= nil, "forget clears GetState throttle on leave")

	-- Upgrade: real purchase against a fake registry, counting calls.
	local states: { [string]: any } = {}
	local purchaseCalls = 0
	local successCalls = 0
	local upgrade = HandlerCore.newUpgradeHandler({
		isUpgradeRequest = Types.isUpgradeRequest,
		isLoaded = function(_key: any)
			return true
		end,
		getState = function(key: any)
			return states[key]
		end,
		purchase = function(state: any, track: string)
			purchaseCalls += 1
			-- Validator already narrowed track to a known track name.
			return Upgrades.purchase(state, Config, track :: any)
		end,
		onSuccess = function(_key: any)
			successCalls += 1
		end,
	})
	local alice = Types.defaultPlayerState()
	alice.stardust = 10_000
	states.alice = alice
	local bob = Types.defaultPlayerState()
	bob.stardust = 10_000
	states.bob = bob

	-- Malformed requests: InvalidRequest, no purchase, no mutation,
	-- no success push. Clock advances past the interval between calls
	-- so each rejection is the validator's, not the throttle's.
	local malformed: { any } = {
		"Forge",
		{ track = "Nope" },
		{ track = "Forge", amount = 1 },
		{},
		nil,
	}
	for index, request in ipairs(malformed) do
		local response = upgrade.invoke("alice", request, index, at(4000))
		check(
			response.ok == false and response.error == "InvalidRequest" and response.serverTime == 4000,
			"Upgrade rejects malformed request #" .. index
		)
	end
	check(purchaseCalls == 0 and successCalls == 0, "rejected Upgrade never reaches purchase or push")
	check(alice.stardust == 10_000 and alice.upgrades.forge == 0, "rejected Upgrade does not mutate state")

	-- Valid purchase succeeds once; a repeat inside the 0.2s interval
	-- is RateLimited with no second purchase/deduction; another
	-- player inside the same window is unaffected; the boundary is
	-- accepted.
	local bought = upgrade.invoke("alice", { track = "Forge" }, 100, at(5000))
	check(
		bought.ok == true and bought.track == "Forge" and bought.newLevel == 1 and bought.costPaid == 300,
		"Upgrade purchase succeeds through the handler core"
	)
	check(bought.state == alice and bought.serverTime == 5000, "Upgrade response carries server state/time")
	check(successCalls == 1, "successful Upgrade pushes exactly once")
	local throttled = upgrade.invoke("alice", { track = "Forge" }, 100.1, at(5000))
	check(throttled.ok == false and throttled.error == "RateLimited", "Upgrade repeat inside 0.2s rate-limited")
	check(purchaseCalls == 1 and alice.stardust == 9_700, "rate-limited Upgrade never reaches purchase")
	check(upgrade.invoke("bob", { track = "Forge" }, 100.1, at(5000)).ok, "other player unaffected by Upgrade throttle")
	check(
		upgrade.invoke("alice", { track = "Forge" }, 100.2, at(5000)).ok,
		"Upgrade accepted at exactly the 0.2s boundary"
	)
	check(successCalls == 3, "each accepted Upgrade purchase pushes once")

	-- NotLoaded and purchase-level failures pass through without a push.
	local notLoaded = upgrade.invoke("ghost", { track = "Forge" }, 600, at(6000))
	check(notLoaded.ok == false and notLoaded.error == "NotLoaded", "Upgrade without registered state is NotLoaded")
	local broke = Types.defaultPlayerState()
	states.broke = broke
	local insufficient = upgrade.invoke("broke", { track = "Forge" }, 600, at(6000))
	check(
		insufficient.ok == false and insufficient.error == "InsufficientStardust" and insufficient.state == broke,
		"Upgrade insufficient funds passes through with state"
	)
	check(successCalls == 3, "failed Upgrade purchases do not push")

	-- Pre-load gate (#466): a registered state whose save has not
	-- loaded (or whose lock was lost) is never served or mutated --
	-- GetState returns nil before the payload, Upgrade returns
	-- NotLoaded before the state lookup / purchase / push. Flipping
	-- loaded on (load finished) lets both through unchanged.
	local loaded = false
	local gatedPayloadCalls = 0
	local gatedGetState = HandlerCore.newGetStateHandler({
		isEmptyRequest = Types.isEmptyRequest,
		isLoaded = function(_key: any)
			return loaded
		end,
		syncPayload = function(key: any, serverTime: number)
			gatedPayloadCalls += 1
			return { state = key, serverTime = serverTime, revision = gatedPayloadCalls }
		end,
	})
	check(gatedGetState.invoke("erin", {}, 700, at(7000)) == nil, "GetState before load returns nil")
	check(gatedPayloadCalls == 0, "pre-load GetState never reaches syncPayload")
	local gatedState = Types.defaultPlayerState()
	gatedState.stardust = 10_000
	local gatedGetStateCalls = 0
	local gatedPurchaseCalls = 0
	local gatedSuccessCalls = 0
	local gatedUpgrade = HandlerCore.newUpgradeHandler({
		isUpgradeRequest = Types.isUpgradeRequest,
		isLoaded = function(_key: any)
			return loaded
		end,
		getState = function(_key: any)
			gatedGetStateCalls += 1
			return gatedState
		end,
		purchase = function(state: any, track: string)
			gatedPurchaseCalls += 1
			return Upgrades.purchase(state, Config, track :: any)
		end,
		onSuccess = function(_key: any)
			gatedSuccessCalls += 1
		end,
	})
	local gatedResponse = gatedUpgrade.invoke("erin", { track = "Forge" }, 700, at(7000))
	check(
		gatedResponse.ok == false and gatedResponse.error == "NotLoaded" and gatedResponse.serverTime == 7000,
		"Upgrade before load is NotLoaded"
	)
	check(
		gatedGetStateCalls == 0 and gatedPurchaseCalls == 0 and gatedSuccessCalls == 0,
		"pre-load Upgrade never reaches state lookup, purchase, or push"
	)
	check(gatedState.stardust == 10_000 and gatedState.upgrades.forge == 0, "pre-load Upgrade does not mutate state")
	loaded = true
	check(gatedGetState.invoke("erin", {}, 701, at(7001)) ~= nil, "GetState serves payload once loaded")
	check(gatedUpgrade.invoke("erin", { track = "Forge" }, 701, at(7001)).ok, "Upgrade purchases once loaded")

	-- Leaving clears the throttle here too.
	upgrade.forget("alice")
	check(upgrade.invoke("alice", { track = "Forge" }, 100.3, at(5000)).ok, "forget clears Upgrade throttle on leave")

	-- Prestige preview + confirm (board #461): real Prestige
	-- preview/apply against a fake registry, counting calls.
	local prestigeStates: { [string]: any } = {}
	local previewCalls = 0
	local applyCalls = 0
	local prestigeSuccessCalls = 0
	local previewHandler = HandlerCore.newPrestigePreviewHandler({
		isEmptyRequest = Types.isEmptyRequest,
		isLoaded = function(_key: any)
			return true
		end,
		getState = function(key: any)
			return prestigeStates[key]
		end,
		preview = function(state: any)
			previewCalls += 1
			return Prestige.preview(state, Config)
		end,
	})
	local prestigeHandler = HandlerCore.newPrestigeHandler({
		isPrestigeRequest = Types.isPrestigeRequest,
		isLoaded = function(_key: any)
			return true
		end,
		getState = function(key: any)
			return prestigeStates[key]
		end,
		applyPrestige = function(state: any)
			applyCalls += 1
			return Prestige.applyPrestige(state, Config)
		end,
		onSuccess = function(_key: any)
			prestigeSuccessCalls += 1
		end,
	})
	local aliceP = Types.defaultPlayerState()
	aliceP.stardust = 90_000_000
	aliceP.darkMatter = 3
	aliceP.lifetime.stardustThisRun = 400_000_000
	aliceP.upgrades.forge = 4
	prestigeStates.alice = aliceP
	local bobP = Types.defaultPlayerState()
	bobP.stardust = 123_456
	bobP.lifetime.stardustThisRun = 50_000_000
	bobP.upgrades.forge = 4
	bobP.ownedBodies["dust-comet"] = { bestMutation = "Ringed", timesRolled = 3 }
	bobP.slottedBodyIds = { "dust-comet" }
	prestigeStates.bob = bobP
	local carolP = Types.defaultPlayerState()
	carolP.lifetime.stardustThisRun = 100_000_000
	prestigeStates.carol = carolP

	-- Malformed / not-loaded previews return nil without reaching
	-- Prestige.preview; a malformed preview still consumes the slot.
	check(
		previewHandler.invoke("mallory", { darkMatterGain = 999 }, 1000, at(7000)) == nil,
		"Preview rejects client-supplied fields"
	)
	check(
		previewHandler.invoke("mallory", {}, 1000.5, at(7000)) == nil,
		"malformed Preview still consumes the throttle slot"
	)
	check(previewHandler.invoke("ned", "preview", 1000, at(7000)) == nil, "Preview rejects non-table request")
	check(previewHandler.invoke("ghost", {}, 1000, at(7000)) == nil, "Preview without registered state returns nil")
	check(previewCalls == 0, "rejected Preview never reaches Prestige.preview")

	-- Valid preview is an exact, non-mutating read; a repeat inside
	-- the 1s interval is throttled, another player is unaffected,
	-- and the boundary itself is accepted.
	local preview = previewHandler.invoke("alice", {}, 1000, at(7000))
	check(
		preview ~= nil
			and preview.canPrestige == true
			and preview.darkMatterGain == 4
			and preview.requiredRunStardust == 100_000_000
			and preview.runStardust == 400_000_000
			and preview.serverTime == 7000,
		"Preview returns exact server preview"
	)
	check(
		aliceP.stardust == 90_000_000 and aliceP.lifetime.stardustThisRun == 400_000_000,
		"Preview does not mutate state"
	)
	check(previewHandler.invoke("alice", {}, 1000.5, at(7000)) == nil, "Preview repeat inside 1s throttled")
	check(previewCalls == 1, "throttled Preview never reaches Prestige.preview")
	local bobPreview = previewHandler.invoke("bob", nil, 1000.5, at(7000))
	check(
		bobPreview ~= nil and bobPreview.canPrestige == false and bobPreview.darkMatterGain == 0,
		"other player unaffected by Preview throttle"
	)
	check(previewHandler.invoke("alice", {}, 1001, at(7001)) ~= nil, "Preview accepted at exactly the 1s boundary")

	-- Malformed confirms: InvalidRequest, no apply, no mutation, no
	-- push. Clock advances past the interval between calls so each
	-- rejection is the validator's, not the throttle's.
	local malformedConfirms: { any } = {
		"confirm",
		{},
		{ confirm = false },
		{ confirm = "true" },
		{ confirm = true, darkMatterGain = 999 },
		nil,
	}
	for index, request in ipairs(malformedConfirms) do
		local response = prestigeHandler.invoke("alice", request, 2000 + index, at(8000))
		check(
			response.ok == false and response.error == "InvalidRequest" and response.serverTime == 8000,
			"Prestige rejects malformed confirm #" .. index
		)
	end
	check(applyCalls == 0 and prestigeSuccessCalls == 0, "rejected Prestige never reaches apply or push")
	check(
		aliceP.stardust == 90_000_000 and aliceP.darkMatter == 3 and aliceP.lifetime.prestiges == 0,
		"rejected Prestige does not mutate state"
	)

	-- NotLoaded and locked confirms pass through without a push, and
	-- a rejected (locked) confirm leaves state unchanged.
	local prestigeNotLoaded = prestigeHandler.invoke("ghost", { confirm = true }, 2100, at(8000))
	check(
		prestigeNotLoaded.ok == false and prestigeNotLoaded.error == "NotLoaded",
		"Prestige without registered state is NotLoaded"
	)
	check(applyCalls == 0, "NotLoaded Prestige never reaches apply")
	local locked = prestigeHandler.invoke("bob", { confirm = true }, 2100, at(8000))
	check(
		locked.ok == false
			and locked.error == "PrestigeLocked"
			and locked.state == bobP
			and locked.darkMatterGain == nil,
		"locked Prestige passes through with state"
	)
	check(
		bobP.stardust == 123_456
			and bobP.darkMatter == 0
			and bobP.upgrades.forge == 4
			and bobP.ownedBodies["dust-comet"] ~= nil
			and #bobP.slottedBodyIds == 1
			and bobP.lifetime.prestiges == 0,
		"locked Prestige leaves state unchanged"
	)
	check(prestigeSuccessCalls == 0, "locked Prestige does not push")
	-- The confirm clock does not throttle preview either.
	check(previewHandler.invoke("bob", {}, 2100.5, at(8000)) ~= nil, "confirm clock does not throttle Preview")

	-- Preview-then-confirm at the same instant: the preview clock
	-- must never rate-limit the confirm after it.
	check(previewHandler.invoke("alice", {}, 3000, at(9000)) ~= nil, "Preview before confirm succeeds")
	local prestiged = prestigeHandler.invoke("alice", { confirm = true }, 3000, at(9000))
	check(
		prestiged.ok == true
			and prestiged.darkMatterGain == 4
			and prestiged.state == aliceP
			and prestiged.serverTime == 9000,
		"confirm right after Preview is not throttled and succeeds"
	)
	check(
		aliceP.darkMatter == 7
			and aliceP.stardust == 0
			and aliceP.lifetime.stardustThisRun == 0
			and aliceP.lifetime.prestiges == 1,
		"successful Prestige applies the reset exactly once"
	)
	check(prestigeSuccessCalls == 1, "successful Prestige pushes exactly once")

	-- A repeat confirm inside the 1s interval is RateLimited (not
	-- PrestigeLocked) with no second apply; another player inside
	-- the same window is unaffected.
	local prestigeThrottled = prestigeHandler.invoke("alice", { confirm = true }, 3000.5, at(9000))
	check(
		prestigeThrottled.ok == false and prestigeThrottled.error == "RateLimited",
		"Prestige repeat inside 1s rate-limited"
	)
	check(applyCalls == 2 and aliceP.darkMatter == 7, "rate-limited Prestige never reaches apply")
	check(
		prestigeHandler.invoke("carol", { confirm = true }, 3000.5, at(9000)).ok,
		"other player unaffected by Prestige throttle"
	)
	check(carolP.darkMatter == 2 and prestigeSuccessCalls == 2, "other player's Prestige applies and pushes once")
	check(previewHandler.invoke("alice", {}, 3000.5, at(9000)) == nil, "Preview repeat inside its own 1s throttled")

	-- At exactly the 1s boundary both handlers accept again; the
	-- fresh run is locked, so the confirm is PrestigeLocked.
	local afterPreview = previewHandler.invoke("alice", {}, 3001, at(9001))
	check(
		afterPreview ~= nil and afterPreview.canPrestige == false and afterPreview.runStardust == 0,
		"Preview accepted at exactly the 1s boundary after Prestige"
	)
	local boundary = prestigeHandler.invoke("alice", { confirm = true }, 3001, at(9001))
	check(boundary.ok == false and boundary.error == "PrestigeLocked", "Prestige accepted at exactly the 1s boundary")
	check(prestigeSuccessCalls == 2, "boundary locked Prestige does not push")

	-- Leaving clears both throttles: immediate rejoin calls are not
	-- throttled by the previous session.
	previewHandler.forget("alice")
	prestigeHandler.forget("alice")
	check(previewHandler.invoke("alice", {}, 3001.1, at(9001)) ~= nil, "forget clears Preview throttle on leave")
	local rejoined = prestigeHandler.invoke("alice", { confirm = true }, 3001.1, at(9001))
	check(rejoined.ok == false and rejoined.error == "PrestigeLocked", "forget clears Prestige throttle on leave")

	return checks
end

return run

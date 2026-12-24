--!strict
-- Handler-level reject/throttle spec (agent-board #449, #466): the GetState
-- and StarforgeUpgrade remote cores in src/server/HandlerCore.luau,
-- driven with the real Types validators and Upgrades.purchase, a fake
-- clock, and a fake registry. Pins malformed-request rejection,
-- per-player throttling inside the interval (boundary inclusive),
-- other players unaffected, and that rejected/throttled calls never
-- reach the state lookup / purchase / success push. Runs headless
-- under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local HandlerCore = require("../src/server/HandlerCore")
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

	return checks
end

return run

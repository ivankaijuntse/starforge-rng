--!strict
-- Pure remote-handler cores for GetState (EconomyService) and
-- StarforgeUpgrade (UpgradeService), extracted for agent-board #449 so
-- Lune can pin the reject/throttle paths headless: the .server.luau
-- scripts are DataModel-bound and not Lune-loadable. Validation order,
-- rate limits, and response shapes match the inline handlers; the
-- services still own the RemoteFunction instances, the clocks
-- (os.clock/os.time), and the StateSync push. Dependencies
-- (validators, loaded gate, state lookup, purchase) are injected so
-- tests drive the real Types validators and Upgrades.purchase
-- against a fake clock and registry. The isLoaded gate (T8,
-- agent-board #466) sits after validation and before any payload,
-- state lookup, or purchase: a player whose save has not loaded (or
-- whose lock was lost) gets nil / NotLoaded with no mutation, never
-- a pre-load default.
--
-- `any` below is deliberate: requests are untrusted client input
-- (validators narrow them), keys are Player instances on the server
-- and plain values in tests (same seam as PlayerStates), and state /
-- payload tables pass through untouched.

-- GetState is a join/reconnect pull; one accepted call per second per
-- player is plenty (same bound as the scaffold ping).
local GET_STATE_MIN_INTERVAL_SECONDS = 1
-- Purchases are click-driven; 5 accepted invokes/second/player leaves
-- room for fast clicking while bounding remote spam.
local UPGRADE_MIN_INTERVAL_SECONDS = 0.2

export type GetStateDeps = {
	isEmptyRequest: (request: any) -> boolean,
	isLoaded: (key: any) -> boolean,
	syncPayload: (key: any, serverTime: number) -> any,
}

export type GetStateHandler = {
	invoke: (key: any, request: any, now: number, serverTime: () -> number) -> any,
	forget: (key: any) -> (),
}

export type PurchaseResultLike = {
	ok: boolean,
	error: string?,
	costPaid: number?,
	newLevel: number?,
}

export type UpgradeDeps = {
	isUpgradeRequest: (request: any) -> boolean,
	isLoaded: (key: any) -> boolean,
	getState: (key: any) -> any,
	purchase: (state: any, track: string) -> PurchaseResultLike,
	-- Called only after a successful purchase (revision bump +
	-- StateSync push in UpgradeService).
	onSuccess: (key: any) -> (),
}

export type UpgradeHandler = {
	invoke: (key: any, request: any, now: number, serverTime: () -> number) -> any,
	forget: (key: any) -> (),
}

local HandlerCore = {
	GetStateMinIntervalSeconds = GET_STATE_MIN_INTERVAL_SECONDS,
	UpgradeMinIntervalSeconds = UPGRADE_MIN_INTERVAL_SECONDS,
}

-- Per-key throttle shared by both handlers: true when the call is
-- inside the interval since the key's last stamped call. The stamp is
-- written before validation (as the inline handlers did), so a
-- malformed request still consumes the caller's slot; other keys are
-- unaffected. forget() clears a key on leave so a rejoin is not
-- throttled by the previous session.
local function newThrottle(minIntervalSeconds: number)
	local lastAt: { [any]: number } = {}
	local function throttled(key: any, now: number): boolean
		local last = lastAt[key]
		if last ~= nil and now - last < minIntervalSeconds then
			return true
		end
		lastAt[key] = now
		return false
	end
	local function forget(key: any)
		lastAt[key] = nil
	end
	return throttled, forget
end

function HandlerCore.newGetStateHandler(deps: GetStateDeps): GetStateHandler
	local throttled, forget = newThrottle(GET_STATE_MIN_INTERVAL_SECONDS)
	local function invoke(key: any, request: any, now: number, serverTime: () -> number): any
		if throttled(key, now) then
			return nil
		end
		if not deps.isEmptyRequest(request) then
			return nil
		end
		if not deps.isLoaded(key) then
			return nil -- save not loaded yet; never serve a pre-load default
		end
		return deps.syncPayload(key, serverTime())
	end
	return { invoke = invoke, forget = forget }
end

function HandlerCore.newUpgradeHandler(deps: UpgradeDeps): UpgradeHandler
	local throttled, forget = newThrottle(UPGRADE_MIN_INTERVAL_SECONDS)
	-- serverTime is a clock function, called at the same points the
	-- inline handler called os.time() (response time after purchase).
	local function invoke(key: any, request: any, now: number, serverTime: () -> number): any
		if throttled(key, now) then
			return { ok = false, error = "RateLimited", serverTime = serverTime() }
		end
		if not deps.isUpgradeRequest(request) then
			return { ok = false, error = "InvalidRequest", serverTime = serverTime() }
		end
		if not deps.isLoaded(key) then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local state = deps.getState(key)
		if state == nil then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local result = deps.purchase(state, request.track)
		if result.ok then
			deps.onSuccess(key)
		end
		return {
			ok = result.ok,
			error = result.error,
			track = request.track,
			newLevel = result.newLevel,
			costPaid = result.costPaid,
			state = state,
			serverTime = serverTime(),
		}
	end
	return { invoke = invoke, forget = forget }
end

return HandlerCore

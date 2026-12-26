--!strict
-- Pure remote-handler cores for GetState (EconomyService),
-- StarforgeUpgrade (UpgradeService), StarforgeDmTree
-- (DmTreeService, agent-board #584), StarforgeCraft (CraftService,
-- agent-board #585), and StarforgePrestigePreview /
-- StarforgePrestige (PrestigeService, agent-board #461), extracted for
-- agent-board #449 so Lune can pin the reject/throttle paths headless:
-- the .server.luau scripts are DataModel-bound and not Lune-loadable.
-- No behavior change from the inline handlers -- validation order,
-- rate limits, and response shapes are identical; the services still
-- own the RemoteFunction instances, the clocks (os.clock/os.time), and
-- the StateSync push. Dependencies (validators, loaded gate, state
-- lookup, purchase / prestige) are injected so tests drive the real
-- Types validators, Upgrades.purchase, and Prestige preview/apply
-- against a fake clock and registry. The isLoaded gate (T8,
-- agent-board #466) sits after validation and before any payload,
-- state lookup, or purchase for GetState/Upgrade: a player whose save
-- has not loaded (or whose lock was lost) gets nil / NotLoaded with no
-- mutation, never a pre-load default. Prestige preview/confirm take
-- the same gate (T14, agent-board #483): pre-load PlayerStates.get
-- already reads nil, but a lock-lost session keeps its registry state
-- until PlayerRemoving, so without the gate prestige could still
-- reset/grant Dark Matter on a save this session no longer owns.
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
-- DM tree purchases are confirm-dialog clicks; same 5/s bound as upgrades.
local DM_TREE_MIN_INTERVAL_SECONDS = 0.2
-- Crafting is a two-click confirm in the Index panel; same 5/s bound.
local CRAFT_MIN_INTERVAL_SECONDS = 0.2
-- Sell/fuse are destructive two-step confirms (bodies are consumed);
-- 1/s/player like prestige bounds spam and sell-farming alike.
local SELL_MIN_INTERVAL_SECONDS = 1
local FUSE_MIN_INTERVAL_SECONDS = 1
-- Preview is a dialog open/refresh pull (1/s/player, like GetState);
-- prestige itself is a rare, destructive confirm, so 1/s/player still
-- leaves the preview-then-confirm flow unthrottled while bounding
-- spam. Separate clocks: a preview must never rate-limit the confirm
-- after it (each handler gets its own throttle instance below).
local PRESTIGE_PREVIEW_MIN_INTERVAL_SECONDS = 1
local PRESTIGE_MIN_INTERVAL_SECONDS = 1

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

export type DmTreePurchaseResultLike = {
	ok: boolean,
	error: string?,
	costPaid: number?,
	newRank: number?,
}

export type DmTreeDeps = {
	isDmTreePurchaseRequest: (request: any) -> boolean,
	isLoaded: (key: any) -> boolean,
	getState: (key: any) -> any,
	purchase: (state: any, node: string) -> DmTreePurchaseResultLike,
	-- Called only after a successful purchase (revision bump +
	-- StateSync push in DmTreeService).
	onSuccess: (key: any) -> (),
}

export type DmTreeHandler = {
	invoke: (key: any, request: any, now: number, serverTime: () -> number) -> any,
	forget: (key: any) -> (),
}

export type CraftResultLike = {
	ok: boolean,
	error: string?,
	costPaid: number?,
	slotted: boolean?,
}

export type CraftDeps = {
	isCraftRequest: (request: any) -> boolean,
	isLoaded: (key: any) -> boolean,
	getState: (key: any) -> any,
	craft: (state: any, bodyId: string) -> CraftResultLike,
	-- Called only after a successful craft (revision bump +
	-- StateSync push in CraftService).
	onSuccess: (key: any) -> (),
}

export type CraftHandler = {
	invoke: (key: any, request: any, now: number, serverTime: () -> number) -> any,
	forget: (key: any) -> (),
}

export type SellResultLike = {
	ok: boolean,
	error: string?,
	value: number?,
}

export type SellDeps = {
	isSellRequest: (request: any) -> boolean,
	isLoaded: (key: any) -> boolean,
	-- Server forge-in-progress state (#634): slider pending or anvil
	-- animation lock; checked after the loaded gate, before mutation.
	isForging: (key: any, now: number) -> boolean,
	getState: (key: any) -> any,
	sell: (state: any, bodyId: string) -> SellResultLike,
	onSuccess: (key: any) -> (),
}

export type FuseResultLike = {
	ok: boolean,
	error: string?,
	resultBodyId: string?,
	-- Exact unions mirroring Types.RarityTier / Types.Mutation so
	-- SellFuse.FuseResult is assignable here.
	resultTier: (
		"Common" | "Uncommon" | "Rare" | "Epic" | "Legendary" | "Mythic" | "Cosmic" | "Singularity" | "EventHorizon"
	)?,
	mutation: ("None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched")?,
	alreadyOwned: boolean?,
	mutationUpgrade: boolean?,
	salvageStardust: number?,
	shardsGained: number?,
	slotted: boolean?,
}

export type FuseDeps = {
	isFuseRequest: (request: any) -> boolean,
	isLoaded: (key: any) -> boolean,
	isForging: (key: any, now: number) -> boolean,
	getState: (key: any) -> any,
	fuse: (state: any, bodyIds: { string }) -> FuseResultLike,
	onSuccess: (key: any) -> (),
}

-- Prestige.preview minus serverTime (the handler stamps that).
export type PrestigePreviewLike = {
	canPrestige: boolean,
	darkMatterGain: number,
	requiredRunStardust: number,
	runStardust: number,
}

export type PrestigePreviewDeps = {
	isEmptyRequest: (request: any) -> boolean,
	isLoaded: (key: any) -> boolean,
	getState: (key: any) -> any,
	preview: (state: any) -> PrestigePreviewLike,
}

export type PrestigeResultLike = {
	ok: boolean,
	error: string?,
	darkMatterGain: number?,
}

export type PrestigeDeps = {
	isPrestigeRequest: (request: any) -> boolean,
	isLoaded: (key: any) -> boolean,
	getState: (key: any) -> any,
	applyPrestige: (state: any) -> PrestigeResultLike,
	-- Called only after a successful prestige (revision bump +
	-- StateSync push in PrestigeService).
	onSuccess: (key: any) -> (),
}

export type PrestigeHandler = {
	invoke: (key: any, request: any, now: number, serverTime: () -> number) -> any,
	forget: (key: any) -> (),
}

local HandlerCore = {
	GetStateMinIntervalSeconds = GET_STATE_MIN_INTERVAL_SECONDS,
	UpgradeMinIntervalSeconds = UPGRADE_MIN_INTERVAL_SECONDS,
	DmTreeMinIntervalSeconds = DM_TREE_MIN_INTERVAL_SECONDS,
	CraftMinIntervalSeconds = CRAFT_MIN_INTERVAL_SECONDS,
	SellMinIntervalSeconds = SELL_MIN_INTERVAL_SECONDS,
	FuseMinIntervalSeconds = FUSE_MIN_INTERVAL_SECONDS,
	PrestigePreviewMinIntervalSeconds = PRESTIGE_PREVIEW_MIN_INTERVAL_SECONDS,
	PrestigeMinIntervalSeconds = PRESTIGE_MIN_INTERVAL_SECONDS,
}

-- Per-key throttle shared by every handler: true when the call is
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

function HandlerCore.newDmTreeHandler(deps: DmTreeDeps): DmTreeHandler
	local throttled, forget = newThrottle(DM_TREE_MIN_INTERVAL_SECONDS)
	local function invoke(key: any, request: any, now: number, serverTime: () -> number): any
		if throttled(key, now) then
			return { ok = false, error = "RateLimited", serverTime = serverTime() }
		end
		if not deps.isDmTreePurchaseRequest(request) then
			return { ok = false, error = "InvalidRequest", serverTime = serverTime() }
		end
		if not deps.isLoaded(key) then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local state = deps.getState(key)
		if state == nil then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local result = deps.purchase(state, request.node)
		if result.ok then
			deps.onSuccess(key)
		end
		return {
			ok = result.ok,
			error = result.error,
			node = request.node,
			newRank = result.newRank,
			costPaid = result.costPaid,
			state = state,
			serverTime = serverTime(),
		}
	end
	return { invoke = invoke, forget = forget }
end

function HandlerCore.newCraftHandler(deps: CraftDeps): CraftHandler
	local throttled, forget = newThrottle(CRAFT_MIN_INTERVAL_SECONDS)
	local function invoke(key: any, request: any, now: number, serverTime: () -> number): any
		if throttled(key, now) then
			return { ok = false, error = "RateLimited", serverTime = serverTime() }
		end
		if not deps.isCraftRequest(request) then
			return { ok = false, error = "InvalidRequest", serverTime = serverTime() }
		end
		if not deps.isLoaded(key) then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local state = deps.getState(key)
		if state == nil then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local result = deps.craft(state, request.bodyId)
		if result.ok then
			deps.onSuccess(key)
		end
		return {
			ok = result.ok,
			error = result.error,
			bodyId = request.bodyId,
			costPaid = result.costPaid,
			slotted = result.slotted,
			state = state,
			serverTime = serverTime(),
		}
	end
	return { invoke = invoke, forget = forget }
end

function HandlerCore.newSellHandler(deps: SellDeps): CraftHandler
	local throttled, forget = newThrottle(SELL_MIN_INTERVAL_SECONDS)
	local function invoke(key: any, request: any, now: number, serverTime: () -> number): any
		if throttled(key, now) then
			return { ok = false, error = "RateLimited", serverTime = serverTime() }
		end
		if not deps.isSellRequest(request) then
			return { ok = false, error = "InvalidRequest", serverTime = serverTime() }
		end
		if not deps.isLoaded(key) then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local state = deps.getState(key)
		if state == nil then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		if deps.isForging(key, now) then
			return { ok = false, error = "ForgeInProgress", state = state, serverTime = serverTime() }
		end
		local result = deps.sell(state, request.bodyId)
		if result.ok then
			deps.onSuccess(key)
		end
		return {
			ok = result.ok,
			error = result.error,
			bodyId = request.bodyId,
			value = result.value,
			state = state,
			serverTime = serverTime(),
		}
	end
	return { invoke = invoke, forget = forget }
end

function HandlerCore.newFuseHandler(deps: FuseDeps): CraftHandler
	local throttled, forget = newThrottle(FUSE_MIN_INTERVAL_SECONDS)
	local function invoke(key: any, request: any, now: number, serverTime: () -> number): any
		if throttled(key, now) then
			return { ok = false, error = "RateLimited", serverTime = serverTime() }
		end
		if not deps.isFuseRequest(request) then
			return { ok = false, error = "InvalidRequest", serverTime = serverTime() }
		end
		if not deps.isLoaded(key) then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local state = deps.getState(key)
		if state == nil then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		if deps.isForging(key, now) then
			return { ok = false, error = "ForgeInProgress", state = state, serverTime = serverTime() }
		end
		local result = deps.fuse(state, request.bodyIds)
		if result.ok then
			deps.onSuccess(key)
		end
		return {
			ok = result.ok,
			error = result.error,
			resultBodyId = result.resultBodyId,
			resultTier = result.resultTier,
			mutation = result.mutation,
			alreadyOwned = result.alreadyOwned,
			mutationUpgrade = result.mutationUpgrade,
			salvageStardust = result.salvageStardust,
			shardsGained = result.shardsGained,
			slotted = result.slotted,
			state = state,
			serverTime = serverTime(),
		}
	end
	return { invoke = invoke, forget = forget }
end

function HandlerCore.newPrestigePreviewHandler(deps: PrestigePreviewDeps): PrestigeHandler
	local throttled, forget = newThrottle(PRESTIGE_PREVIEW_MIN_INTERVAL_SECONDS)
	-- Types.PrestigePreview has no error field, so throttled /
	-- malformed / not-loaded previews return nil (same reject shape
	-- as GetState).
	local function invoke(key: any, request: any, now: number, serverTime: () -> number): any
		if throttled(key, now) then
			return nil
		end
		if not deps.isEmptyRequest(request) then
			return nil
		end
		if not deps.isLoaded(key) then
			return nil -- not loaded / lock lost; never preview a stale state
		end
		local state = deps.getState(key)
		if state == nil then
			return nil
		end
		local preview = deps.preview(state)
		return {
			canPrestige = preview.canPrestige,
			darkMatterGain = preview.darkMatterGain,
			requiredRunStardust = preview.requiredRunStardust,
			runStardust = preview.runStardust,
			serverTime = serverTime(),
		}
	end
	return { invoke = invoke, forget = forget }
end

function HandlerCore.newPrestigeHandler(deps: PrestigeDeps): PrestigeHandler
	local throttled, forget = newThrottle(PRESTIGE_MIN_INTERVAL_SECONDS)
	-- Its own throttle instance, separate from the preview handler's:
	-- a preview must never rate-limit the confirm after it.
	local function invoke(key: any, request: any, now: number, serverTime: () -> number): any
		if throttled(key, now) then
			return { ok = false, error = "RateLimited", serverTime = serverTime() }
		end
		if not deps.isPrestigeRequest(request) then
			return { ok = false, error = "InvalidRequest", serverTime = serverTime() }
		end
		if not deps.isLoaded(key) then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local state = deps.getState(key)
		if state == nil then
			return { ok = false, error = "NotLoaded", serverTime = serverTime() }
		end
		local result = deps.applyPrestige(state)
		if result.ok then
			deps.onSuccess(key)
		end
		return {
			ok = result.ok,
			error = result.error,
			darkMatterGain = result.darkMatterGain,
			state = state,
			serverTime = serverTime(),
		}
	end
	return { invoke = invoke, forget = forget }
end

return HandlerCore

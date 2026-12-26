--!strict
-- Sell / fuse remote wiring (agent-board #634). The math is pure in
-- shared SellFuse.luau (client previews read the same module); this
-- script owns the StarforgeSell / StarforgeFuse RemoteFunctions,
-- argument validation, and rate limiting. The client names owned
-- body ids only -- value, result, ownership, and tier all come from
-- the server's PlayerStates copy (AGENTS.md: never trust client
-- amounts). Successful sell/fuse push StateSync so HUD/orbit/Index
-- render server truth. Both gate on DataService.isLoaded (T8) and
-- on forge-in-progress (ForgeState lock stamped by RollService, or
-- a live ForgeAnimation character session): mid-forge requests get
-- ForgeInProgress with no mutation.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local SellFuse = require(ReplicatedStorage:WaitForChild("SellFuse"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local ForgeAnimation = require(script.Parent:WaitForChild("ForgeAnimation"))
local ForgeState = require(script.Parent:WaitForChild("ForgeState"))
local HandlerCore = require(script.Parent:WaitForChild("HandlerCore"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local RemoteFactory = require(script.Parent:WaitForChild("RemoteFactory"))
local RollCore = require(script.Parent:WaitForChild("RollCore"))

local stateSync = RemoteFactory.getOrCreateEvent(Remotes.StateSyncName)
local sell = RemoteFactory.getOrCreateFunction(Remotes.SellName)
local fuse = RemoteFactory.getOrCreateFunction(Remotes.FuseName)

local function isForging(player: Player, now: number): boolean
	return ForgeState.isForging(player, now) or ForgeAnimation.isForging(player)
end

local function onSuccess(player: Player)
	PlayerStates.bumpRevision(player)
	local payload = PlayerStates.syncPayload(player, os.time())
	if payload ~= nil then
		stateSync:FireClient(player, payload)
	end
end

-- Reject/throttle/forge logic is pure in HandlerCore so Lune specs
-- pin it; this script supplies the server clocks, the
-- DataService.isLoaded gate, RollCore.slotCapacity, and the
-- StateSync push on success (same seam as crafting).
local sellHandler = HandlerCore.newSellHandler({
	isSellRequest = Types.isSellRequest,
	isLoaded = DataService.isLoaded,
	isForging = isForging,
	getState = PlayerStates.get,
	sell = function(state: any, bodyId: string)
		return SellFuse.applySell(state, bodyId, { slotCapacity = RollCore.slotCapacity(state) })
	end,
	onSuccess = onSuccess,
})

local fuseHandler = HandlerCore.newFuseHandler({
	isFuseRequest = Types.isFuseRequest,
	isLoaded = DataService.isLoaded,
	isForging = isForging,
	getState = PlayerStates.get,
	fuse = function(state: any, bodyIds: { string })
		return SellFuse.applyFuse(state, bodyIds, { slotCapacity = RollCore.slotCapacity(state) })
	end,
	onSuccess = onSuccess,
})

sell.OnServerInvoke = function(player: Player, request: any): any
	return sellHandler.invoke(player, request, os.clock(), function()
		return os.time()
	end)
end

fuse.OnServerInvoke = function(player: Player, request: any): any
	return fuseHandler.invoke(player, request, os.clock(), function()
		return os.time()
	end)
end

Players.PlayerRemoving:Connect(function(player: Player)
	sellHandler.forget(player)
	fuseHandler.forget(player)
end)

print("[Starforge] sell/fuse service ready")

--!strict
-- Shard crafting remote wiring (agent-board #585). The math is pure
-- in Craft.luau; this script owns the StarforgeCraft RemoteFunction,
-- argument validation, and rate limiting. The client names a body
-- only -- tier, cost, ownership, and shard balance all come from
-- the server's PlayerStates copy (AGENTS.md: never trust client
-- amounts). Successful crafts push StateSync so HUD/panel render
-- server truth. Crafts gate on DataService.isLoaded (T8): before
-- the save loads (or after its lock is lost) the answer is
-- NotLoaded with no mutation, never a craft against a pre-load
-- default.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))

local Craft = require(script.Parent:WaitForChild("Craft"))
local DataService = require(script.Parent:WaitForChild("DataService"))
local HandlerCore = require(script.Parent:WaitForChild("HandlerCore"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local RemoteFactory = require(script.Parent:WaitForChild("RemoteFactory"))
local RollCore = require(script.Parent:WaitForChild("RollCore"))

local stateSync = RemoteFactory.getOrCreateEvent(Remotes.StateSyncName)
local craft = RemoteFactory.getOrCreateFunction(Remotes.CraftName)

-- Reject/throttle logic is pure in HandlerCore so Lune specs pin it;
-- this script supplies the server clocks, the DataService.isLoaded
-- gate, RollCore.autoSlot, and the StateSync push on success (same
-- seam as DM tree purchases).
local craftHandler = HandlerCore.newCraftHandler({
	isCraftRequest = Types.isCraftRequest,
	isLoaded = DataService.isLoaded,
	getState = PlayerStates.get,
	craft = function(state: any, bodyId: string)
		return Craft.craft(state, Config, bodyId, RollCore.autoSlot)
	end,
	onSuccess = function(player: Player)
		PlayerStates.bumpRevision(player)
		local payload = PlayerStates.syncPayload(player, os.time())
		if payload ~= nil then
			stateSync:FireClient(player, payload)
		end
	end,
})

craft.OnServerInvoke = function(player: Player, request: any): any
	return craftHandler.invoke(player, request, os.clock(), function()
		return os.time()
	end)
end

Players.PlayerRemoving:Connect(function(player: Player)
	craftHandler.forget(player)
end)

print("[Starforge] craft service ready")

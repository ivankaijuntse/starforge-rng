--!strict
-- Dark Matter tree purchase remote wiring (agent-board #584). The math
-- is pure in DmTree.luau; this script owns the StarforgeDmTree
-- RemoteFunction, argument validation, and rate limiting. The client
-- names a node only -- cost, balance, and rank all come from the
-- server's PlayerStates copy (AGENTS.md: never trust client amounts).
-- Successful purchases push StateSync so HUD/panel render server
-- truth. Purchases gate on DataService.isLoaded (T8): before the save
-- loads (or after its lock is lost) the answer is NotLoaded with no
-- mutation, never a purchase against a pre-load default.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local DmTree = require(script.Parent:WaitForChild("DmTree"))
local HandlerCore = require(script.Parent:WaitForChild("HandlerCore"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local RemoteFactory = require(script.Parent:WaitForChild("RemoteFactory"))

local stateSync = RemoteFactory.getOrCreateEvent(Remotes.StateSyncName)
local dmTree = RemoteFactory.getOrCreateFunction(Remotes.DmTreeName)

-- Reject/throttle logic is pure in HandlerCore so Lune specs pin it;
-- this script supplies the server clocks, the DataService.isLoaded
-- gate, and the StateSync push on success (same seam as upgrades).
local dmTreeHandler = HandlerCore.newDmTreeHandler({
	isDmTreePurchaseRequest = Types.isDmTreePurchaseRequest,
	isLoaded = DataService.isLoaded,
	getState = PlayerStates.get,
	purchase = function(state: any, node: string)
		-- Validator already narrowed node to a known node name.
		return DmTree.purchase(state, Config, node :: any)
	end,
	onSuccess = function(player: Player)
		PlayerStates.bumpRevision(player)
		local payload = PlayerStates.syncPayload(player, os.time())
		if payload ~= nil then
			stateSync:FireClient(player, payload)
		end
	end,
})

dmTree.OnServerInvoke = function(player: Player, request: any): any
	return dmTreeHandler.invoke(player, request, os.clock(), function()
		return os.time()
	end)
end

Players.PlayerRemoving:Connect(function(player: Player)
	dmTreeHandler.forget(player)
end)

print("[Starforge] DM tree service ready")

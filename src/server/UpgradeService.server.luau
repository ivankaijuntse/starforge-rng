--!strict
-- Upgrade purchase remote wiring (T7, agent-board #437). The math is
-- pure in Upgrades.luau; this script owns the StarforgeUpgrade
-- RemoteFunction, argument validation, and rate limiting. The client
-- names a track only -- cost, balance, and level all come from the
-- server's PlayerStates copy (AGENTS.md: never trust client amounts).
-- Successful purchases push StateSync so HUD/shop render server truth.
-- Purchases gate on DataService.isLoaded (T8): before the save loads
-- (or after its lock is lost) the answer is NotLoaded with no
-- mutation, never a purchase against a pre-load default.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local HandlerCore = require(script.Parent:WaitForChild("HandlerCore"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local Upgrades = require(script.Parent:WaitForChild("Upgrades"))

local function getOrCreateEvent(name: string): RemoteEvent
	local existing = ReplicatedStorage:FindFirstChild(name)
	if existing ~= nil then
		return existing :: RemoteEvent
	end
	local event = Instance.new("RemoteEvent")
	event.Name = name
	event.Parent = ReplicatedStorage
	return event
end

local function getOrCreateFunction(name: string): RemoteFunction
	local existing = ReplicatedStorage:FindFirstChild(name)
	if existing ~= nil then
		return existing :: RemoteFunction
	end
	local fn = Instance.new("RemoteFunction")
	fn.Name = name
	fn.Parent = ReplicatedStorage
	return fn
end

local stateSync = getOrCreateEvent(Remotes.StateSyncName)
local upgrade = getOrCreateFunction(Remotes.UpgradeName)

-- Reject/throttle logic is pure in HandlerCore (board #449) so Lune
-- specs pin it; this script supplies the server clocks, the
-- DataService.isLoaded gate (NotLoaded before any state lookup or
-- purchase, agent-board #466), and the StateSync push on success.
local upgradeHandler = HandlerCore.newUpgradeHandler({
	isUpgradeRequest = Types.isUpgradeRequest,
	isLoaded = DataService.isLoaded,
	getState = PlayerStates.get,
	purchase = function(state: any, track: string)
		-- Validator already narrowed track to a known track name.
		return Upgrades.purchase(state, Config, track :: any)
	end,
	onSuccess = function(player: Player)
		PlayerStates.bumpRevision(player)
		local payload = PlayerStates.syncPayload(player, os.time())
		if payload ~= nil then
			stateSync:FireClient(player, payload)
		end
	end,
})

upgrade.OnServerInvoke = function(player: Player, request: any): any
	return upgradeHandler.invoke(player, request, os.clock(), function()
		return os.time()
	end)
end

Players.PlayerRemoving:Connect(function(player: Player)
	upgradeHandler.forget(player)
end)

print("[Starforge] upgrade service ready")

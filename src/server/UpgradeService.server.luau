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
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local Upgrades = require(script.Parent:WaitForChild("Upgrades"))

-- Purchases are click-driven; 5 accepted invokes/second/player leaves
-- room for fast clicking while bounding remote spam.
local UPGRADE_MIN_INTERVAL_SECONDS = 0.2
local lastUpgradeAt: { [Player]: number } = {}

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

upgrade.OnServerInvoke = function(player: Player, request: any): any
	local now = os.clock()
	local last = lastUpgradeAt[player]
	if last ~= nil and now - last < UPGRADE_MIN_INTERVAL_SECONDS then
		return { ok = false, error = "RateLimited", serverTime = os.time() }
	end
	lastUpgradeAt[player] = now
	if not Types.isUpgradeRequest(request) then
		return { ok = false, error = "InvalidRequest", serverTime = os.time() }
	end
	if not DataService.isLoaded(player) then
		return { ok = false, error = "NotLoaded", serverTime = os.time() }
	end
	local state = PlayerStates.get(player)
	if state == nil then
		return { ok = false, error = "NotLoaded", serverTime = os.time() }
	end
	local result = Upgrades.purchase(state, Config, request.track)
	if result.ok then
		PlayerStates.bumpRevision(player)
		local payload = PlayerStates.syncPayload(player, os.time())
		if payload ~= nil then
			stateSync:FireClient(player, payload)
		end
	end
	return {
		ok = result.ok,
		error = result.error,
		track = request.track,
		newLevel = result.newLevel,
		costPaid = result.costPaid,
		state = state,
		serverTime = os.time(),
	}
end

Players.PlayerRemoving:Connect(function(player: Player)
	lastUpgradeAt[player] = nil
end)

print("[Starforge] upgrade service ready")

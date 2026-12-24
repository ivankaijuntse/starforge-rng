--!strict
-- Prestige remote wiring (T9, agent-board #440). The math and the reset
-- are pure in Prestige.luau; this script owns the
-- StarforgePrestigePreview / StarforgePrestige RemoteFunctions,
-- argument validation, and rate limiting. The client sends empty
-- intent (preview) or confirm = true (prestige) only -- eligibility,
-- Dark Matter gain, and the reset all come from the server's
-- PlayerStates copy (AGENTS.md: never trust client amounts).
-- Successful prestiges push StateSync so HUD/Index render server truth.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))

local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local Prestige = require(script.Parent:WaitForChild("Prestige"))

-- Preview is a dialog open/refresh pull (1/s/player, like GetState);
-- prestige itself is a rare, destructive confirm, so 1/s/player still
-- leaves the preview-then-confirm flow unthrottled while bounding spam.
-- Separate clocks: a preview must never rate-limit the confirm after it.
local PREVIEW_MIN_INTERVAL_SECONDS = 1
local PRESTIGE_MIN_INTERVAL_SECONDS = 1
local lastPreviewAt: { [Player]: number } = {}
local lastPrestigeAt: { [Player]: number } = {}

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
local prestigePreview = getOrCreateFunction(Remotes.PrestigePreviewName)
local prestige = getOrCreateFunction(Remotes.PrestigeName)

-- Types.PrestigePreview has no error field, so throttled / malformed /
-- not-loaded previews return nil (same reject shape as GetState).
prestigePreview.OnServerInvoke = function(player: Player, request: any): any
	local now = os.clock()
	local last = lastPreviewAt[player]
	if last ~= nil and now - last < PREVIEW_MIN_INTERVAL_SECONDS then
		return nil
	end
	lastPreviewAt[player] = now
	if not Types.isEmptyRequest(request) then
		return nil
	end
	local state = PlayerStates.get(player)
	if state == nil then
		return nil
	end
	local preview = Prestige.preview(state, Config)
	return {
		canPrestige = preview.canPrestige,
		darkMatterGain = preview.darkMatterGain,
		requiredRunStardust = preview.requiredRunStardust,
		runStardust = preview.runStardust,
		serverTime = os.time(),
	}
end

prestige.OnServerInvoke = function(player: Player, request: any): any
	local now = os.clock()
	local last = lastPrestigeAt[player]
	if last ~= nil and now - last < PRESTIGE_MIN_INTERVAL_SECONDS then
		return { ok = false, error = "RateLimited", serverTime = os.time() }
	end
	lastPrestigeAt[player] = now
	if not Types.isPrestigeRequest(request) then
		return { ok = false, error = "InvalidRequest", serverTime = os.time() }
	end
	local state = PlayerStates.get(player)
	if state == nil then
		return { ok = false, error = "NotLoaded", serverTime = os.time() }
	end
	local result = Prestige.applyPrestige(state, Config)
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
		darkMatterGain = result.darkMatterGain,
		state = state,
		serverTime = os.time(),
	}
end

Players.PlayerRemoving:Connect(function(player: Player)
	lastPreviewAt[player] = nil
	lastPrestigeAt[player] = nil
end)

print("[Starforge] prestige service ready")

--!strict
-- Prestige remote wiring (T9, agent-board #440). The math and the reset
-- are pure in Prestige.luau and the reject/throttle handler logic is
-- pure in HandlerCore.luau (agent-board #461); this script owns the
-- StarforgePrestigePreview / StarforgePrestige RemoteFunctions, the
-- server clocks, and the StateSync push. The client sends empty
-- intent (preview) or confirm = true (prestige) only -- eligibility,
-- Dark Matter gain, and the reset all come from the server's
-- PlayerStates copy (AGENTS.md: never trust client amounts).
-- Successful prestiges push StateSync so HUD/Index render server truth.
-- Preview/confirm gate on DataService.isLoaded (T14, agent-board
-- #483): a lock-lost session keeps its registry state until leave, and
-- prestige must not reset/grant on a save it no longer owns.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local HandlerCore = require(script.Parent:WaitForChild("HandlerCore"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local Prestige = require(script.Parent:WaitForChild("Prestige"))
local RemoteFactory = require(script.Parent:WaitForChild("RemoteFactory"))

local stateSync = RemoteFactory.getOrCreateEvent(Remotes.StateSyncName)
local prestigePreview = RemoteFactory.getOrCreateFunction(Remotes.PrestigePreviewName)
local prestige = RemoteFactory.getOrCreateFunction(Remotes.PrestigeName)

-- Reject/throttle logic is pure in HandlerCore (board #461) so Lune
-- specs pin it; this script supplies the server clocks and the
-- StateSync push on success. Preview and confirm keep separate
-- throttle clocks inside HandlerCore: a preview must never
-- rate-limit the confirm after it.
local previewHandler = HandlerCore.newPrestigePreviewHandler({
	isEmptyRequest = Types.isEmptyRequest,
	isLoaded = DataService.isLoaded,
	getState = PlayerStates.get,
	preview = function(state: any)
		return Prestige.preview(state, Config)
	end,
})

local prestigeHandler = HandlerCore.newPrestigeHandler({
	isPrestigeRequest = Types.isPrestigeRequest,
	isLoaded = DataService.isLoaded,
	getState = PlayerStates.get,
	applyPrestige = function(state: any)
		return Prestige.applyPrestige(state, Config)
	end,
	onSuccess = function(player: Player)
		PlayerStates.bumpRevision(player)
		local payload = PlayerStates.syncPayload(player, os.time())
		if payload ~= nil then
			stateSync:FireClient(player, payload)
		end
	end,
})

prestigePreview.OnServerInvoke = function(player: Player, request: any): any
	return previewHandler.invoke(player, request, os.clock(), function()
		return os.time()
	end)
end

prestige.OnServerInvoke = function(player: Player, request: any): any
	return prestigeHandler.invoke(player, request, os.clock(), function()
		return os.time()
	end)
end

Players.PlayerRemoving:Connect(function(player: Player)
	previewHandler.forget(player)
	prestigeHandler.forget(player)
end)

print("[Starforge] prestige service ready")

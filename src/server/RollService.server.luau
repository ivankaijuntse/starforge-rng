--!strict
-- Roll service wiring (T5, agent-board #436; registry integration fix
-- round #458): creates the StarforgeRoll remote and get-or-creates the
-- shared StarforgeGetState / StarforgeStateSync remotes (EconomyService
-- pattern), so there is exactly one instance of each and the revision
-- counter is the PlayerStates registry's. Player state is the one
-- registry state the economy tick and UpgradeService mutate -- no
-- private state/revision tables here. All outcome logic is the pure
-- core in RollCore.luau beside this script; the client sends empty
-- intent only and never decides rarity, currency, or ownership.
--
-- GetState handler ownership: whichever service sets OnServerInvoke
-- last wins (this script or EconomyService). Both handlers return the
-- registry syncPayload, so the winner does not matter.
--
-- NotLoaded gate (T8 integration): if a DataService module is present
-- beside this script, roll invokes gate on DataService.isLoaded(player)
-- via a dynamic FindFirstChild lookup, so this still runs before T8
-- merges. Not loaded returns ok=false, error=NotLoaded with no state
-- mutation and no cooldown/rate-limit consumption (RollCore pins it).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local RollCore = require(script.Parent:WaitForChild("RollCore"))

type Gate = RollCore.Gate

local rng = Random.new()
local gates: { [Player]: Gate } = {}
local lastGetStateAt: { [Player]: number } = {}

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
local getState = getOrCreateFunction(Remotes.GetStateName)

local function pushSync(player: Player)
	PlayerStates.bumpRevision(player)
	local payload = PlayerStates.syncPayload(player, os.time())
	if payload ~= nil then
		stateSync:FireClient(player, payload)
	end
end

-- request: any is untrusted client input, validated before use.
getState.OnServerInvoke = function(player: Player, request: any): any
	local now = os.clock()
	local last = lastGetStateAt[player]
	if last ~= nil and now - last < 0.5 then
		return nil
	end
	lastGetStateAt[player] = now
	if not Types.isEmptyRequest(request) then
		return nil
	end
	return PlayerStates.syncPayload(player, os.time())
end

-- True when no DataService is present (pre-T8) or the player's save
-- has loaded. Looked up per invoke so T8 landing needs no change here.
local function isLoaded(player: Player): boolean
	local dataServiceModule = script.Parent:FindFirstChild("DataService")
	if dataServiceModule == nil then
		return true
	end
	local dataService = require(dataServiceModule) :: { isLoaded: (Player) -> boolean }
	return dataService.isLoaded(player)
end

-- Created last: the HUD binds once Roll + GetState + StateSync all
-- exist, so Roll appearing means the full set is ready. StarforgeRoll
-- is the only new remote this service creates.
local roll = getOrCreateFunction(Remotes.RollName)
roll.OnServerInvoke = function(player: Player, request: any): any
	local state = PlayerStates.get(player)
	if state == nil then
		return { ok = false, error = "NotLoaded", serverTime = os.time(), cooldownSeconds = 0 }
	end
	local gate: Gate = gates[player] or {}
	gates[player] = gate
	local result = RollCore.attemptRoll(state, gate, Types.isEmptyRequest(request), {
		tier = rng:NextNumber(),
		body = rng:NextNumber(),
		mutation = rng:NextNumber(),
	}, os.clock(), isLoaded(player))
	if result.ok then
		pushSync(player)
	end
	return {
		ok = result.ok,
		error = result.error,
		outcome = result.outcome,
		state = state,
		serverTime = os.time(),
		cooldownSeconds = result.cooldownSeconds,
	}
end

-- Join handler, also run below for players already connected before
-- this script's WaitForChild yields finished (EconomyService pattern).
-- registerIfAbsent: whichever service runs first registers the default
-- and later defaults never overwrite live progress.
local function onPlayerAdded(player: Player)
	PlayerStates.registerIfAbsent(player, Types.defaultPlayerState())
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	-- Only this service's gate/rate-limit entries: registry removal is
	-- owned by Economy/DataService.
	gates[player] = nil
	lastGetStateAt[player] = nil
end)

print("[Starforge] roll service ready")

--!strict
-- Stardust tick + offline gains wiring (T6, agent-board #437). The math
-- is pure in Economy.luau; this script owns the 1s tick loop, the
-- GetState/StateSync remotes, and every timestamp (server clock only --
-- clients never supply amounts or times, AGENTS.md).
--
-- State ownership seam: PlayerStates is the in-memory registry and
-- DataService (T8) is its only registrar: it registers the loaded
-- save and credits offline gains against it. This service registers
-- no pre-load default, so no progress is made on a state the load
-- would replace; the tick and GetState only touch players whose
-- save DataService has loaded (isLoaded). On leave lastSeenAt is
-- stamped before unregistering; DataService saves from its own
-- record without depending on this handler's order.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local Economy = require(script.Parent:WaitForChild("Economy"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))

local TICK_SECONDS = 1
-- GetState is a join/reconnect pull; one accepted call per second per
-- player is plenty (same bound as the scaffold ping).
local GET_STATE_MIN_INTERVAL_SECONDS = 1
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

local function pushState(player: Player)
	local payload = PlayerStates.syncPayload(player, os.time())
	if payload ~= nil then
		stateSync:FireClient(player, payload)
	end
end

getState.OnServerInvoke = function(player: Player, request: any): any
	local now = os.clock()
	local last = lastGetStateAt[player]
	if last ~= nil and now - last < GET_STATE_MIN_INTERVAL_SECONDS then
		return nil
	end
	lastGetStateAt[player] = now
	if not Types.isEmptyRequest(request) then
		return nil
	end
	if not DataService.isLoaded(player) then
		return nil -- save not loaded yet; never serve a pre-load default
	end
	return PlayerStates.syncPayload(player, os.time())
end

-- Join handler, also run below for players already connected before
-- this script's WaitForChild yields finished (Studio solo / fast
-- join). It registers nothing: DataService loads the save, registers
-- it, and credits offline gains. If that already finished before
-- this script started, push the loaded state once; otherwise the
-- client's GetState pull after load covers it.
local function onPlayerAdded(player: Player)
	if DataService.isLoaded(player) then
		pushState(player)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	local state = PlayerStates.get(player)
	if state ~= nil then
		state.lastSeenAt = os.time()
	end
	PlayerStates.remove(player)
	lastGetStateAt[player] = nil
end)

-- 1s income tick over server elapsed time (drift-corrected: dt is
-- measured, not assumed). Balance pushes ride StateSync each tick a
-- player actually gained; idle zero-rate players get no push spam.
task.spawn(function()
	local lastTickAt = os.clock()
	while true do
		task.wait(TICK_SECONDS)
		local now = os.clock()
		local elapsed = now - lastTickAt
		lastTickAt = now
		PlayerStates.forEach(function(player: Player, state: any)
			-- Only loaded saves tick: a registered-but-unloaded (or
			-- lock-lost) player must not accrue progress DataService
			-- will replace or refuse to save.
			if DataService.isLoaded(player) and Economy.tick(state, Config, elapsed) > 0 then
				PlayerStates.bumpRevision(player)
				pushState(player)
			end
		end)
	end
end)

print("[Starforge] economy service ready")

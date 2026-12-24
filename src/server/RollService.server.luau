--!strict
-- Roll service wiring (T5, agent-board #436): creates the
-- StarforgeRoll / StarforgeGetState / StarforgeStateSync remotes from
-- the T2 contract and holds per-player state in-memory per session
-- until T8 (DataService) lands persistence (rejoin starts fresh; T8
-- replaces this store). All outcome logic is the pure core in
-- RollCore.luau beside this script; the client sends empty intent
-- only and never decides rarity, currency, or ownership.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))
local RollCore = require(script.Parent:WaitForChild("RollCore"))

type PlayerState = RollCore.PlayerState
type Gate = RollCore.Gate

local rng = Random.new()
local states: { [Player]: PlayerState } = {}
local gates: { [Player]: Gate } = {}
local revisions: { [Player]: number } = {}
local lastGetStateAt: { [Player]: number } = {}

local function ensureState(player: Player): PlayerState
	local state = states[player]
	if state == nil then
		-- any: RollCore PlayerState mirror vs Types.PlayerState key types.
		state = (Types.defaultPlayerState() :: any) :: PlayerState
		states[player] = state
		gates[player] = {}
		revisions[player] = 0
	end
	return state
end

local stateSync = Instance.new("RemoteEvent")
stateSync.Name = Remotes.StateSyncName
stateSync.Parent = ReplicatedStorage

local function pushSync(player: Player)
	revisions[player] = (revisions[player] or 0) + 1
	stateSync:FireClient(player, {
		state = ensureState(player),
		serverTime = os.time(),
		revision = revisions[player],
	})
end

local getState = Instance.new("RemoteFunction")
getState.Name = Remotes.GetStateName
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
	return { state = ensureState(player), serverTime = os.time(), revision = revisions[player] or 0 }
end
getState.Parent = ReplicatedStorage

-- Created last: the HUD binds once Roll + GetState + StateSync all
-- exist, so Roll appearing means the full set is ready.
local roll = Instance.new("RemoteFunction")
roll.Name = Remotes.RollName
roll.OnServerInvoke = function(player: Player, request: any): any
	local state = ensureState(player)
	local gate: Gate = gates[player] or {}
	gates[player] = gate
	local result = RollCore.attemptRoll(state, gate, Types.isEmptyRequest(request), {
		tier = rng:NextNumber(),
		body = rng:NextNumber(),
		mutation = rng:NextNumber(),
	}, os.clock())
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
roll.Parent = ReplicatedStorage

Players.PlayerAdded:Connect(function(player: Player)
	ensureState(player)
end)
Players.PlayerRemoving:Connect(function(player: Player)
	states[player] = nil
	gates[player] = nil
	revisions[player] = nil
	lastGetStateAt[player] = nil
end)

print("[Starforge] roll service ready")

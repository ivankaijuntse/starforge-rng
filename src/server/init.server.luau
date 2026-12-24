--!strict
-- Server entry point. All authoritative logic lives in modules beside this
-- file (rolls/economy/state land in later tasks); the client is never
-- trusted for rarity, currency, or ownership.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

-- Every remote handler validates arguments and rate-limits (AGENTS.md).
-- Ping is a scaffold round-trip, so one accepted ping per second per
-- player is plenty; excess invokes return nil before any processing
-- or logging.
local PING_MIN_INTERVAL_SECONDS = 1
local lastPingAt: { [Player]: number } = {}

local ping = Instance.new("RemoteFunction")
ping.Name = Remotes.PingName
ping.OnServerInvoke = function(player: Player, request: any): any
	local now = os.clock()
	local last = lastPingAt[player]
	if last ~= nil and now - last < PING_MIN_INTERVAL_SECONDS then
		return nil
	end
	lastPingAt[player] = now

	local echo = 0
	if typeof(request) == "table" and typeof(request.sentAt) == "number" then
		echo = request.sentAt
	end
	print(string.format("[Starforge] ping from %s", player.Name))
	return {
		serverTime = os.time(),
		echo = echo,
	}
end
ping.Parent = ReplicatedStorage

Players.PlayerAdded:Connect(function(player: Player)
	print(string.format("[Starforge] %s joined", player.Name))
end)

Players.PlayerRemoving:Connect(function(player: Player)
	lastPingAt[player] = nil
end)

print("[Starforge] server scaffold ready")

--!strict
-- Server entry point. All authoritative logic lives in modules beside this
-- file (rolls/economy/state land in later tasks); the client is never
-- trusted for rarity, currency, or ownership.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

local ping = Instance.new("RemoteFunction")
ping.Name = Remotes.PingName
ping.OnServerInvoke = function(player: Player, request: any): any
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

print("[Starforge] server scaffold ready")

--!strict
-- Single client/server remotes contract. Changes here are Tier B review
-- (agent-board #407/#408). The full contract (roll/upgrade/prestige/state
-- sync) is defined in T2; the scaffold ships one no-op ping round-trip.
-- The server creates the RemoteFunction instances; clients only wait for them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = {
	PingName = "StarforgePing",
}

function Remotes.getPing(): RemoteFunction
	return ReplicatedStorage:WaitForChild(Remotes.PingName) :: RemoteFunction
end

return Remotes

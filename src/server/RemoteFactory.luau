--!strict
-- Shared get-or-create for server remotes (agent-board #586, cleanup 7a):
-- Economy/Prestige/Roll/Upgrade services each carried an identical copy.
-- Server-only (creates instances in ReplicatedStorage), so this lives in
-- src/server, never src/shared, which stays pure/DataModel-free. Exactly
-- one instance per name: whichever service runs first creates it, the
-- rest reuse it, so handler ownership stays with the owning service.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteFactory = {}

function RemoteFactory.getOrCreateEvent(name: string): RemoteEvent
	local existing = ReplicatedStorage:FindFirstChild(name)
	if existing ~= nil then
		return existing :: RemoteEvent
	end
	local event = Instance.new("RemoteEvent")
	event.Name = name
	event.Parent = ReplicatedStorage
	return event
end

function RemoteFactory.getOrCreateFunction(name: string): RemoteFunction
	local existing = ReplicatedStorage:FindFirstChild(name)
	if existing ~= nil then
		return existing :: RemoteFunction
	end
	local fn = Instance.new("RemoteFunction")
	fn.Name = name
	fn.Parent = ReplicatedStorage
	return fn
end

return RemoteFactory

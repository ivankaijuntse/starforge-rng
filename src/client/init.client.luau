--!strict
-- Client entry point. Input and UI only; never trusted for state.
-- The scaffold proves the remotes contract with one ping round-trip.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

local ping = Remotes.getPing()
local response = ping:InvokeServer({
	sentAt = os.time(),
})
print("[Starforge] ping round-trip", response)

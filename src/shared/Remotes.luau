--!strict
-- Single client/server remotes contract (T2, agent-board #413). Changes
-- here are Tier B review. Payload shapes are the types in Types.luau:
--   StarforgeRoll            RemoteFunction  RollRequest -> RollResponse
--     (#606 two-phase: {action="start"} begins the server-owned timing
--     slider, {action="strike"} scores it server-side and rolls)
--   StarforgeUpgrade         RemoteFunction  UpgradeRequest -> UpgradeResponse
--   StarforgePrestigePreview RemoteFunction  PrestigePreviewRequest -> PrestigePreview
--   StarforgePrestige        RemoteFunction  PrestigeRequest -> PrestigeResponse
--   StarforgeDmTree          RemoteFunction  DmTreePurchaseRequest -> DmTreePurchaseResponse
--   StarforgeCraft           RemoteFunction  CraftRequest -> CraftResponse
--   StarforgeSell            RemoteFunction  SellRequest -> SellResponse (#634)
--   StarforgeFuse            RemoteFunction  FuseRequest -> FuseResponse (#634)
--   StarforgeGetState        RemoteFunction  GetStateRequest -> StateSync
--   StarforgeStateSync       RemoteEvent     server -> client StateSync push
--   StarforgePing            RemoteFunction  PingRequest -> PingResponse
-- The server creates the instances in ReplicatedStorage (FunctionNames /
-- EventNames below) and validates + rate-limits every handler; clients only
-- wait for them and send intent. Never trust client-supplied amounts,
-- rarities, or timestamps.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = {
	PingName = "StarforgePing",
	RollName = "StarforgeRoll",
	UpgradeName = "StarforgeUpgrade",
	PrestigePreviewName = "StarforgePrestigePreview",
	PrestigeName = "StarforgePrestige",
	DmTreeName = "StarforgeDmTree",
	CraftName = "StarforgeCraft",
	SellName = "StarforgeSell",
	FuseName = "StarforgeFuse",
	GetStateName = "StarforgeGetState",
	StateSyncName = "StarforgeStateSync",

	-- Instances the server creates on startup.
	FunctionNames = {
		"StarforgePing",
		"StarforgeRoll",
		"StarforgeUpgrade",
		"StarforgePrestigePreview",
		"StarforgePrestige",
		"StarforgeDmTree",
		"StarforgeCraft",
		"StarforgeSell",
		"StarforgeFuse",
		"StarforgeGetState",
	},
	EventNames = {
		"StarforgeStateSync",
	},
}

local function getFunction(name: string): RemoteFunction
	return ReplicatedStorage:WaitForChild(name) :: RemoteFunction
end

function Remotes.getPing(): RemoteFunction
	return getFunction(Remotes.PingName)
end

function Remotes.getRoll(): RemoteFunction
	return getFunction(Remotes.RollName)
end

function Remotes.getUpgrade(): RemoteFunction
	return getFunction(Remotes.UpgradeName)
end

function Remotes.getPrestigePreview(): RemoteFunction
	return getFunction(Remotes.PrestigePreviewName)
end

function Remotes.getPrestige(): RemoteFunction
	return getFunction(Remotes.PrestigeName)
end

function Remotes.getDmTree(): RemoteFunction
	return getFunction(Remotes.DmTreeName)
end

function Remotes.getCraft(): RemoteFunction
	return getFunction(Remotes.CraftName)
end

function Remotes.getSell(): RemoteFunction
	return getFunction(Remotes.SellName)
end

function Remotes.getFuse(): RemoteFunction
	return getFunction(Remotes.FuseName)
end

function Remotes.getGetState(): RemoteFunction
	return getFunction(Remotes.GetStateName)
end

function Remotes.getStateSync(): RemoteEvent
	return ReplicatedStorage:WaitForChild(Remotes.StateSyncName) :: RemoteEvent
end

return Remotes

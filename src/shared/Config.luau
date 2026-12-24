--!strict
-- Shared display/config constants (agent-board #406 design doc).
-- The server remains the source of truth for outcomes; these values are
-- for display and client prediction only. Full tuning config lands in T2.

local Config = {
	GameName = "Starforge RNG",
	BaseRollCooldownSeconds = 1,
	MinRollCooldownSeconds = 0.25,
	StartingOrbitSlots = 6,
	MaxFreeOrbitSlots = 12,
	EpicHardPityRolls = 50,
	LegendaryHardPityRolls = 300,
}

return Config

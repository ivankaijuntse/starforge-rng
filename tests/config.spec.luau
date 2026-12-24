--!strict
-- Pure-logic spec for shared config constants (agent-board #406 values).
-- Runs headless under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config.luau")

local function run(): number
	local checks = 0
	assert(Config.GameName == "Starforge RNG")
	checks += 1
	assert(Config.BaseRollCooldownSeconds == 1)
	checks += 1
	assert(Config.MinRollCooldownSeconds < Config.BaseRollCooldownSeconds)
	checks += 1
	assert(Config.StartingOrbitSlots == 6)
	checks += 1
	assert(Config.MaxFreeOrbitSlots == 12)
	checks += 1
	assert(Config.EpicHardPityRolls == 50)
	checks += 1
	assert(Config.LegendaryHardPityRolls == 300)
	checks += 1
	return checks
end

return run

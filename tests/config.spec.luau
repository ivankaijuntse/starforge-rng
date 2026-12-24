--!strict
-- Pure-logic spec for shared config constants (agent-board #406 values).
-- Runs headless under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config")

local function run(): number
	local checks = 0
	assert(Config.GameName == "Starforge RNG", "game name")
	checks += 1
	assert(string.match(Config.Version, "^%d+%.%d+%.%d+$") ~= nil, "version is semver (#495)")
	checks += 1
	assert(Config.BaseRollCooldownSeconds == 1, "base roll cooldown is 1s (#406)")
	checks += 1
	assert(Config.MinRollCooldownSeconds < Config.BaseRollCooldownSeconds, "min cooldown below base")
	checks += 1
	assert(Config.StartingOrbitSlots == 6, "starting orbit slots 6 (#406)")
	checks += 1
	assert(Config.MaxFreeOrbitSlots == 12, "max free orbit slots 12 (#406)")
	checks += 1
	assert(Config.EpicHardPityRolls == 50, "Epic hard pity at 50 (#406)")
	checks += 1
	assert(Config.LegendaryHardPityRolls == 300, "Legendary hard pity at 300 (#406)")
	checks += 1
	return checks
end

return run

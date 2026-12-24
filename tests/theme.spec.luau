--!strict
-- Pure-logic spec for the chunky theme helpers (agent-board #525):
-- checker parity, 1-in-N, and palette sanity. (Welcome Back /
-- friend-boost text lives in HudMath since the #535 unification.)

local Theme = require("../src/client/Theme")

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- Checker: adjacent tiles alternate, diagonals match, negatives ok.
	check(Theme.checkerIsLight(0, 0), "origin tile light")
	check(not Theme.checkerIsLight(1, 0), "east neighbour dark")
	check(not Theme.checkerIsLight(0, 1), "south neighbour dark")
	check(Theme.checkerIsLight(1, 1), "diagonal light")
	check(Theme.checkerIsLight(-2, 0), "negative even light")
	check(not Theme.checkerIsLight(-1, 0), "negative odd dark")

	-- 1-in-N from percent; zero chance has no denominator.
	check(Theme.oneIn(50) == 2, "50% is 1 in 2")
	check(Theme.oneIn(0.0001) == 1_000_000, "0.0001% is 1 in 1M")
	check(Theme.oneIn(100) == 1, "100% clamps to 1 in 1")
	check(Theme.oneIn(0) == nil, "0% has no 1-in-N")
	check(Theme.oneIn(-5) == nil, "negative percent has no 1-in-N")

	-- Palette: rail/header/close colors are the saturated genre set,
	-- grass tiles actually differ, all channels in range.
	check(Theme.ShopGreen.g > Theme.ShopGreen.r, "shop green is green-dominant")
	check(Theme.IndexBlue.b > Theme.IndexBlue.r, "index blue is blue-dominant")
	check(Theme.CloseRed.r > 200 and Theme.CloseRed.g < 100, "close red is red")
	check(Theme.GrassLight.g ~= Theme.GrassDark.g, "checker greens differ")
	for _, rgb in ipairs({ Theme.HeaderPurple, Theme.HeaderGreen, Theme.PanelBody, Theme.Outline }) do
		check(
			rgb.r >= 0 and rgb.r <= 255 and rgb.g >= 0 and rgb.g <= 255 and rgb.b >= 0 and rgb.b <= 255,
			"rgb in range"
		)
	end

	return checks
end

return run

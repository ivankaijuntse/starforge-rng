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

	-- Style pass 1/5 (#723): rarity cards, dividers, button states,
	-- charcoal panel / grey inert / navy tooltip palette.
	check(Theme.rarityCard(0).r > Theme.rarityCard(0).b, "common card is brown")
	check(Theme.rarityCard(2).b > Theme.rarityCard(2).r, "rare card is blue")
	check(
		Theme.rarityCard(3).r > Theme.rarityCard(3).g and Theme.rarityCard(3).b > Theme.rarityCard(3).g,
		"epic card is purple"
	)
	check(Theme.rarityCard(-3) == Theme.rarityCard(0), "rarity card clamps low")
	check(Theme.rarityCard(99) == Theme.rarityCard(8), "rarity card clamps high")
	check(Theme.sectionDivider("Upgrades") == "-- UPGRADES --", "section divider format")
	check(Theme.buttonFill("active") == Theme.ShopGreen, "primary buy is green")
	check(Theme.buttonFill("secondary") == Theme.RailPink, "secondary is pink")
	check(Theme.buttonFill("confirm") == Theme.CloseRed, "confirm is red")
	check(Theme.buttonFill("disabled") == Theme.DisabledGrey, "inert is grey")
	check(Theme.buttonFill("anything") == Theme.DisabledGrey, "unknown state is grey")
	check(math.abs(Theme.PanelBody.r - Theme.PanelBody.b) <= 10, "panel body is charcoal, not navy")
	check(Theme.TooltipNavy.b > Theme.TooltipNavy.r, "tooltip is navy")
	check(Theme.RailPink.r > 200 and Theme.RailOrange.g > 100, "rail pink/orange saturated")

	-- Style pass 2/5 (#724) world palette: lime grass, warm tan
	-- path, pale stone, red roof, navy sign, yellow pedestal.
	check(Theme.GrassLight.g > 200 and Theme.GrassLight.g > Theme.GrassLight.r, "grass is saturated lime")
	check(Theme.PathTan.r > Theme.PathTan.g and Theme.PathTan.g > Theme.PathTan.b, "path is warm tan")
	check(Theme.PathTanDark.r < Theme.PathTan.r, "path studs darker than path")
	check(Theme.StoneLight.r > 200 and Theme.StoneDark.r > 180, "stone floor is light")
	check(Theme.StoneLight.r > Theme.StoneDark.r, "stone checker shades differ")
	check(Theme.RoofRed.r > 180 and Theme.RoofRed.g < 90, "stall roof is red")
	check(Theme.SignCream.r > 240 and Theme.SignCream.b > 180, "sign cream is pale")
	check(Theme.SignNavy.b > Theme.SignNavy.r and Theme.SignNavy.r < 40, "sign board is dark navy")
	check(Theme.PedestalYellow.r > 240 and Theme.PedestalYellow.g > 180, "pedestal disc is glowing yellow")

	-- Motion (#725): hover grows, press squashes, rest/unknown is 1;
	-- panels pop from below full scale, quickly.
	check(Theme.buttonScale("hover") > 1, "hover grows the button")
	check(Theme.buttonScale("press") < 1, "press squashes the button")
	check(Theme.buttonScale("rest") == 1 and Theme.buttonScale("anything") == 1, "rest scale is 1")
	check(Theme.PanelPopFromScale < 1 and Theme.PanelPopFromScale > 0.8, "panel pop starts near full size")
	check(Theme.PanelOpenSeconds > 0 and Theme.PanelOpenSeconds < 0.5, "panel open is snappy")
	check(Theme.PanelCloseSeconds > 0 and Theme.PanelCloseSeconds <= Theme.PanelOpenSeconds, "panel close is snappier")

	-- Style pass 4/5 (#726): drawn rail icons + cloud palette.
	-- Every rail icon is multi-shape, in badge bounds, known kinds
	-- and fills only; unknown names fall back to one diamond.
	for _, name in ipairs({ "shop", "index", "dm", "sell", "fuse" }) do
		local shapes = Theme.iconShapes(name)
		check(#shapes >= 3, name .. " icon is drawn from shapes")
		for _, shape in ipairs(shapes) do
			check(
				shape.kind == "rect" or shape.kind == "circle" or shape.kind == "diamond",
				name .. " icon shape kind known"
			)
			check(
				shape.fill == "main" or shape.fill == "accent" or shape.fill == "white" or shape.fill == "dark",
				name .. " icon fill known"
			)
			check(
				shape.x >= 0 and shape.y >= 0 and shape.x + shape.w <= 1 and shape.y + shape.h <= 1,
				name .. " icon shape inside badge"
			)
		end
	end
	local fallback = Theme.iconShapes("nope")
	check(#fallback == 1 and fallback[1].kind == "diamond", "unknown icon falls back to diamond")
	check(Theme.CloudWhite.r > 240 and Theme.CloudWhite.b >= Theme.CloudWhite.r, "clouds are near-white")

	-- Style pass 5/5 (#727): one-palette sweep + text-fit range.
	-- Title gradient ends are the Cosmic/Epic rarity accents, the
	-- idle forge planet is Common body colour, popup green is the
	-- forge-zone green; fitted text never grows past design size
	-- and never shrinks below the legible floor.
	check(Theme.TitleCyan.b == 255 and Theme.TitlePurple.r > Theme.TitlePurple.g, "title gradient is cyan to purple")
	check(Theme.PlanetCommon.r > Theme.PlanetCommon.b, "idle planet is warm Common grey-brown")
	check(Theme.PopupGreen.g > 200 and Theme.PopupGreen.r < 100, "popup/zone green is saturated")
	check(Theme.VersionText.b > Theme.VersionText.r, "version text is pale blue-grey")
	local maxSize, minSize = Theme.fittedTextSizeRange(20)
	check(maxSize == 20 and minSize == 8, "fitted text range caps at design, floors at 8")
	local smallMax, smallMin = Theme.fittedTextSizeRange(6)
	check(smallMax == 6 and smallMin == 6, "fitted text range never inverts")

	return checks
end

return run

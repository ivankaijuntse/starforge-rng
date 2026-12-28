--!strict
-- Shared chunky genre theme (agent-board #525; style pass 1/5
-- #723 vs the reference video): one palette + pure display helpers
-- for the HUD/panels -- saturated one-color-each left-rail buttons
-- with icon badges + red notify dot, bottom-left stats with NO
-- panel (icon-scale outlined numbers, small +/s line under),
-- top-center pill, dark charcoal panels with a bright green header
-- bar + red X, rarity-tinted cards, green primary / pink secondary
-- buttons, greyed unaffordable state, "-- SECTION --" dividers,
-- dark navy tooltips. Style only, original code-generated UI, no
-- copied assets. Pure (RGB triples, no DataModel) so Lune specs
-- pin the helpers; builders convert triples to Color3.

export type Rgb = { r: number, g: number, b: number }

local Theme = {
	-- Saturated panel/button fills with near-black outlines.
	ShopGreen = { r = 46, g = 204, b = 84 } :: Rgb,
	IndexBlue = { r = 38, g = 132, b = 255 } :: Rgb,
	HeaderPurple = { r = 132, g = 62, b = 220 } :: Rgb,
	HeaderGreen = { r = 34, g = 176, b = 76 } :: Rgb,
	CloseRed = { r = 235, g = 48, b = 48 } :: Rgb,
	-- Dark charcoal panel body (#723; was navy-purple). PanelBody
	-- is panel fill only -- inert buttons use DisabledGrey.
	PanelBody = { r = 36, g = 36, b = 42 } :: Rgb,
	RailPink = { r = 240, g = 80, b = 160 } :: Rgb,
	RailOrange = { r = 245, g = 140, b = 30 } :: Rgb,
	DisabledGrey = { r = 105, g = 105, b = 112 } :: Rgb,
	TooltipNavy = { r = 16, g = 22, b = 52 } :: Rgb,
	CounterDark = { r = 18, g = 18, b = 30 } :: Rgb,
	Gold = { r = 255, g = 196, b = 40 } :: Rgb,
	Outline = { r = 12, g = 10, b = 24 } :: Rgb,
	White = { r = 255, g = 255, b = 255 } :: Rgb,
	-- World palette (style pass 2/5 #724; PlotService mirrors these
	-- values -- the server cannot require a client module): lime
	-- checker grass, tan paths, light stone floor, red stall roofs,
	-- cream/navy signs, glowing yellow forge pedestal.
	GrassLight = { r = 118, g = 230, b = 72 } :: Rgb,
	GrassDark = { r = 76, g = 196, b = 64 } :: Rgb,
	CliffBrown = { r = 146, g = 96, b = 58 } :: Rgb,
	CliffGrey = { r = 128, g = 126, b = 138 } :: Rgb,
	FenceWood = { r = 168, g = 116, b = 62 } :: Rgb,
	PathTan = { r = 232, g = 199, b = 138 } :: Rgb,
	PathTanDark = { r = 214, g = 176, b = 110 } :: Rgb,
	StoneLight = { r = 226, g = 224, b = 214 } :: Rgb,
	StoneDark = { r = 202, g = 200, b = 190 } :: Rgb,
	RoofRed = { r = 214, g = 52, b = 48 } :: Rgb,
	SignCream = { r = 250, g = 240, b = 214 } :: Rgb,
	SignNavy = { r = 20, g = 26, b = 64 } :: Rgb,
	PedestalYellow = { r = 255, g = 214, b = 64 } :: Rgb,
	-- Motion (#725): panel pop + button juice timing/scales.
	PanelPopFromScale = 0.92,
	PanelOpenSeconds = 0.18,
	PanelCloseSeconds = 0.12,
	ButtonTweenSeconds = 0.08,
}

-- Checkerboard parity for grass tiles / studs: adjacent tiles always
-- alternate, including for negative grid coordinates.
function Theme.checkerIsLight(tileX: number, tileZ: number): boolean
	return (tileX + tileZ) % 2 == 0
end

-- "1 in N" denominator for a percent chance (Index detail pane).
-- Nil for a zero/negative chance so callers show the exact percent
-- instead of dividing by zero; values below 1 clamp to 1.
function Theme.oneIn(percent: number): number?
	if percent <= 0 then
		return nil
	end
	return math.max(1, 100 / percent)
end

-- Rarity-tinted card fill by 0-based tier index (#723): brown
-- Common, blue Rare, purple Epic, then hotter/darker tints up the
-- ladder. Out-of-range indices clamp to the ends.
local RARITY_CARDS: { Rgb } = {
	{ r = 122, g = 82, b = 48 },
	{ r = 62, g = 104, b = 62 },
	{ r = 40, g = 90, b = 170 },
	{ r = 110, g = 60, b = 180 },
	{ r = 150, g = 110, b = 30 },
	{ r = 150, g = 52, b = 110 },
	{ r = 34, g = 110, b = 140 },
	{ r = 30, g = 30, b = 64 },
	{ r = 44, g = 20, b = 66 },
}

function Theme.rarityCard(tierIndex: number): Rgb
	local clamped = math.clamp(math.floor(tierIndex), 0, #RARITY_CARDS - 1)
	return RARITY_CARDS[clamped + 1]
end

-- "-- SECTION --" divider label (#723 panel sections).
function Theme.sectionDivider(text: string): string
	return "-- " .. string.upper(text) .. " --"
end

-- Button fill by state (#723): green primary buy, pink secondary,
-- greyed inert/unaffordable, red armed-confirm.
function Theme.buttonFill(state: string): Rgb
	if state == "active" then
		return Theme.ShopGreen
	elseif state == "secondary" then
		return Theme.RailPink
	elseif state == "confirm" then
		return Theme.CloseRed
	end
	return Theme.DisabledGrey
end

-- Motion language (agent-board #725, style pass 3/5): buttons grow
-- a touch on hover and squash on press; panels pop in from
-- PanelPopFromScale and shrink out to it. Pure numbers so specs
-- pin the feel; builders tween a UIScale to these.
function Theme.buttonScale(state: string): number
	if state == "hover" then
		return 1.05
	elseif state == "press" then
		return 0.94
	end
	return 1
end

return Theme

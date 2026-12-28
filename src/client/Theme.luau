--!strict
-- Shared chunky genre theme (agent-board #525; style pass 1/5
-- #723 vs the reference video): one palette + pure display helpers
-- for the HUD/panels -- saturated one-color-each left-rail buttons
-- with icon badges + red notify dot, bottom-left stats with NO
-- panel (icon-scale outlined numbers, small +/s line under),
-- top-center pill, dark charcoal panels with a bright green header
-- bar + red X, rarity-tinted cards, green primary / pink secondary
-- buttons, greyed unaffordable state, "-- SECTION --" dividers,
-- dark navy tooltips. Brainrot style pass 1/3 (agent-board #805):
-- thick dark UIStroke + saturated UIGradient shading on rail
-- buttons, panels, cards and FORGE/SELL/FUSE, FredokaOne display
-- font (SourceSansBold gain popups), spec rarity palette on Index
-- cards. Style only, original code-generated UI, no copied
-- assets/code/text. Pure (RGB triples, no DataModel) so Lune
-- specs pin the helpers; builders convert triples to Color3.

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
	-- Brainrot pass (#805): UIGradient shading stops (multiplied
	-- with the saturated fill, so state colours survive) and the
	-- spec mutation accents.
	GradientTop = { r = 255, g = 255, b = 255 } :: Rgb,
	GradientBottom = { r = 165, g = 165, b = 165 } :: Rgb,
	MutationPink = { r = 255, g = 105, b = 180 } :: Rgb,
	MutationSky = { r = 37, g = 196, b = 254 } :: Rgb,
	MutationGold = { r = 237, g = 194, b = 86 } :: Rgb,
	MutationPurple = { r = 87, g = 0, b = 186 } :: Rgb,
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
	-- Style pass 4/5 (#726): chunky primitive clouds over the
	-- bright midday sky (PlotService mirrors this value).
	CloudWhite = { r = 248, g = 250, b = 255 } :: Rgb,
	-- Brainrot pass 2/3 (#806; PlotService mirrors these): red
	-- carpet with gold trim on the spawn-to-forge run, glossy
	-- podium-row stone for the north display row.
	CarpetRed = { r = 214, g = 30, b = 52 } :: Rgb,
	CarpetTrim = { r = 255, g = 196, b = 40 } :: Rgb,
	PodiumStone = { r = 240, g = 238, b = 248 } :: Rgb,
	-- Style pass 5/5 (#727) consistency sweep: the last hardcoded
	-- client colours live here too, so HUD/panels/popups/forge
	-- panel/version share the one palette above. TitleCyan /
	-- TitlePurple match the Cosmic/Epic rarity accents and
	-- PlanetCommon the Common body colour (RarityData), so the
	-- title and idle forge planet read as the same rarity language.
	TitleCyan = { r = 90, g = 240, b = 255 } :: Rgb,
	TitlePurple = { r = 190, g = 110, b = 255 } :: Rgb,
	PopupGreen = { r = 60, g = 220, b = 90 } :: Rgb,
	ForgeTrack = { r = 40, g = 40, b = 52 } :: Rgb,
	AnvilBase = { r = 90, g = 95, b = 110 } :: Rgb,
	AnvilStem = { r = 70, g = 75, b = 90 } :: Rgb,
	AnvilTop = { r = 120, g = 128, b = 145 } :: Rgb,
	PlanetCommon = { r = 168, g = 158, b = 145 } :: Rgb,
	HammerWood = { r = 150, g = 105, b = 60 } :: Rgb,
	HammerHead = { r = 140, g = 148, b = 165 } :: Rgb,
	VersionText = { r = 200, g = 205, b = 225 } :: Rgb,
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

-- Rarity card fill by 0-based tier index (#805 brainrot palette
-- mapped to the 9 starforge tiers): green Common/Uncommon, blue
-- Rare, purple Epic, yellow Legendary, red Mythic, magenta
-- Cosmic, near-black Singularity, deep-purple Event Horizon.
-- Yellow/red/magenta are darkened from the spec values so white
-- chunky text stays readable on the card. Out-of-range indices
-- clamp to the ends.
local RARITY_CARDS: { Rgb } = {
	{ r = 0, g = 128, b = 30 },
	{ r = 0, g = 171, b = 40 },
	{ r = 0, g = 131, b = 171 },
	{ r = 134, g = 0, b = 171 },
	{ r = 176, g = 156, b = 0 },
	{ r = 204, g = 0, b = 0 },
	{ r = 196, g = 0, b = 168 },
	{ r = 44, g = 44, b = 44 },
	{ r = 87, g = 0, b = 186 },
}

-- UIGradient shading stops (#805): builders parent a gradient
-- with these stops; the fill colour provides the saturation.
function Theme.gradientStops(): (Rgb, Rgb)
	return Theme.GradientTop, Theme.GradientBottom
end

-- Mutation accent by mutation id (#805 spec accents); unknown or
-- None mutations keep plain white.
function Theme.mutationAccent(mutationId: string): Rgb
	if mutationId == "Ringed" then
		return Theme.MutationSky
	elseif mutationId == "Binary" then
		return Theme.MutationGold
	elseif mutationId == "Unstable" then
		return Theme.MutationPink
	elseif mutationId == "VoidTouched" then
		return Theme.MutationPurple
	end
	return Theme.White
end

function Theme.rarityCard(tierIndex: number): Rgb
	local clamped = math.clamp(math.floor(tierIndex), 0, #RARITY_CARDS - 1)
	return RARITY_CARDS[clamped + 1]
end

-- Overhead planet label stack (#806 brainrot pass 2/3): one
-- outlined row each, top to bottom Mutation / Rarity / Income /
-- Name (the spec's Price row is omitted -- bodies are never for
-- sale). The mutation row is dropped when there is none, so the
-- renderer sizes the billboard from the row count alone.
export type OverheadLabelRow = { kind: string, text: string }

function Theme.overheadLabelStack(
	mutationId: string,
	rarityDisplay: string,
	incomeText: string,
	bodyName: string
): { OverheadLabelRow }
	local rows: { OverheadLabelRow } = {}
	if mutationId ~= "None" and mutationId ~= "" then
		table.insert(rows, { kind = "mutation", text = mutationId })
	end
	table.insert(rows, { kind = "rarity", text = rarityDisplay })
	table.insert(rows, { kind = "income", text = incomeText })
	table.insert(rows, { kind = "name", text = bodyName })
	return rows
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

-- Drawn rail icons (style pass 4/5 #726): the pass-1 badges were
-- letter glyphs ($ ? D S F); the reference rail carries drawn
-- icons, so each badge is now a few code-built shapes. Pure
-- descriptors in badge scale space (x/y = top-left, w/h = size);
-- fill is "main" (the toggle colour), "accent" (gold), "white"
-- or "dark" (outline). Panels renders rect/circle/diamond frames;
-- unknown names fall back to a plain main diamond.
export type IconShape = {
	kind: string,
	x: number,
	y: number,
	w: number,
	h: number,
	fill: string,
}

local ICONS: { [string]: { IconShape } } = {
	-- Shopping bag: handle posts + bar over a bag body.
	shop = {
		{ kind = "rect", x = 0.34, y = 0.14, w = 0.09, h = 0.24, fill = "dark" },
		{ kind = "rect", x = 0.57, y = 0.14, w = 0.09, h = 0.24, fill = "dark" },
		{ kind = "rect", x = 0.34, y = 0.14, w = 0.32, h = 0.09, fill = "dark" },
		{ kind = "rect", x = 0.2, y = 0.36, w = 0.6, h = 0.5, fill = "main" },
		{ kind = "rect", x = 0.2, y = 0.36, w = 0.6, h = 0.12, fill = "accent" },
	},
	-- Book: cover, spine, two page lines.
	index = {
		{ kind = "rect", x = 0.24, y = 0.14, w = 0.52, h = 0.72, fill = "main" },
		{ kind = "rect", x = 0.24, y = 0.14, w = 0.13, h = 0.72, fill = "dark" },
		{ kind = "rect", x = 0.46, y = 0.3, w = 0.22, h = 0.09, fill = "white" },
		{ kind = "rect", x = 0.46, y = 0.48, w = 0.22, h = 0.09, fill = "white" },
	},
	-- Dark-matter gem: nested diamonds.
	dm = {
		{ kind = "diamond", x = 0.22, y = 0.22, w = 0.56, h = 0.56, fill = "main" },
		{ kind = "diamond", x = 0.36, y = 0.36, w = 0.28, h = 0.28, fill = "white" },
		{ kind = "diamond", x = 0.44, y = 0.44, w = 0.12, h = 0.12, fill = "dark" },
	},
	-- Coin: gold disc, white ring, dark centre.
	sell = {
		{ kind = "circle", x = 0.16, y = 0.16, w = 0.68, h = 0.68, fill = "accent" },
		{ kind = "circle", x = 0.28, y = 0.28, w = 0.44, h = 0.44, fill = "white" },
		{ kind = "circle", x = 0.42, y = 0.42, w = 0.16, h = 0.16, fill = "main" },
	},
	-- Fuse: two bodies merging, spark where they meet.
	fuse = {
		{ kind = "circle", x = 0.08, y = 0.3, w = 0.46, h = 0.46, fill = "main" },
		{ kind = "circle", x = 0.46, y = 0.3, w = 0.46, h = 0.46, fill = "accent" },
		{ kind = "diamond", x = 0.4, y = 0.4, w = 0.2, h = 0.2, fill = "white" },
	},
}

function Theme.iconShapes(name: string): { IconShape }
	return ICONS[name] or { { kind = "diamond", x = 0.25, y = 0.25, w = 0.5, h = 0.5, fill = "main" } }
end

-- Text-in-frame range (#727, extending #604 from HUD to panels):
-- scaled text may shrink from its design size down to a legible
-- floor at narrow aspects, never grow past the design size.
function Theme.fittedTextSizeRange(designSize: number): (number, number)
	return designSize, math.min(8, designSize)
end

return Theme

--!strict
-- Shared chunky genre theme (agent-board #525): one palette + pure
-- display helpers for the HUD/panels, mimicking the owner screenshots'
-- design language (big outlined text, saturated green/blue rail
-- buttons, purple/green panel headers, red close X) with original
-- code-generated UI only. Pure (RGB triples, no DataModel) so Lune
-- specs pin the helpers; builders convert triples to Color3.

export type Rgb = { r: number, g: number, b: number }

local Theme = {
	-- Saturated panel/button fills with near-black outlines.
	ShopGreen = { r = 46, g = 204, b = 84 } :: Rgb,
	IndexBlue = { r = 38, g = 132, b = 255 } :: Rgb,
	HeaderPurple = { r = 132, g = 62, b = 220 } :: Rgb,
	HeaderGreen = { r = 34, g = 176, b = 76 } :: Rgb,
	CloseRed = { r = 235, g = 48, b = 48 } :: Rgb,
	PanelBody = { r = 24, g = 22, b = 44 } :: Rgb,
	CounterDark = { r = 18, g = 18, b = 30 } :: Rgb,
	Gold = { r = 255, g = 196, b = 40 } :: Rgb,
	Outline = { r = 12, g = 10, b = 24 } :: Rgb,
	White = { r = 255, g = 255, b = 255 } :: Rgb,
	-- Checker-grass world palette (PlotService mirrors these values;
	-- the server cannot require a client module).
	GrassLight = { r = 92, g = 214, b = 82 } :: Rgb,
	GrassDark = { r = 62, g = 178, b = 66 } :: Rgb,
	CliffBrown = { r = 146, g = 96, b = 58 } :: Rgb,
	CliffGrey = { r = 128, g = 126, b = 138 } :: Rgb,
	FenceWood = { r = 168, g = 116, b = 62 } :: Rgb,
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

-- Compact away-duration for the Welcome Back modal ("2h 5m", "45m").
function Theme.awayText(creditedSeconds: number): string
	local seconds = math.max(0, math.floor(creditedSeconds))
	local hours = math.floor(seconds / 3600)
	local minutes = math.floor((seconds % 3600) / 60)
	if hours > 0 then
		return string.format("%dh %dm", hours, minutes)
	elseif minutes > 0 then
		return string.format("%dm", minutes)
	end
	return string.format("%ds", seconds)
end

-- Friend-boost slot text. There is no friend multiplier mechanic yet,
-- so this never invents a bonus: solo / in-server counts show x1.0.
function Theme.friendBoostText(playersInServer: number): string
	local others = math.max(0, playersInServer - 1)
	if others == 0 then
		return "FRIEND BOOST x1.0\nsolo - invite friends!"
	end
	return string.format("FRIEND BOOST x1.0\n%d other player(s) here", others)
end

return Theme

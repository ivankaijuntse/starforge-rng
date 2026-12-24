--!strict
-- Code-generated HUD (T11, agent-board #417): title, Stardust + income,
-- luck line (pity counters are hidden, agent-board #497), odds panel,
-- reveal line, roll button.
-- No GUI instances are authored in Studio. Wiring (remotes, state) lives
-- in HudController.client.luau; this module only builds and returns refs.

export type HudRefs = {
	screenGui: ScreenGui,
	stardustLabel: TextLabel,
	luckLabel: TextLabel,
	oddsLabel: TextLabel,
	revealLabel: TextLabel,
	revealBackdrop: Frame,
	statusLabel: TextLabel,
	rollButton: TextButton,
	autoRollButton: TextButton,
}

local Hud = {}

-- Semi-transparent dark panel behind a label group so white text stays
-- readable over a bright sky/plot (#485); labels render above it
-- (ZIndex 2). The reveal backdrop starts fully transparent and the
-- controller fades it in only for Epic+ rolls.
local function backdrop(
	parent: Instance,
	name: string,
	position: UDim2,
	size: UDim2,
	transparency: number,
	withStroke: boolean
): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = position
	frame.Size = size
	frame.BackgroundColor3 = Color3.fromRGB(8, 10, 22)
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	frame.ZIndex = 1
	frame.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame
	if withStroke then
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(120, 130, 180)
		stroke.Transparency = 0.65
		stroke.Thickness = 1
		stroke.Parent = frame
	end
	return frame
end

local function label(parent: Instance, name: string, position: UDim2, size: UDim2, textSize: number): TextLabel
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = name
	textLabel.AnchorPoint = Vector2.new(0.5, 0)
	textLabel.Position = position
	textLabel.Size = size
	textLabel.BackgroundTransparency = 1
	textLabel.Font = Enum.Font.GothamBold
	textLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	textLabel.TextSize = textSize
	textLabel.TextStrokeTransparency = 0.3
	textLabel.ZIndex = 2
	textLabel.Parent = parent
	return textLabel
end

function Hud.build(playerGui: PlayerGui): HudRefs
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "StarforgeHud"
	screenGui.ResetOnSpawn = false

	backdrop(screenGui, "TopBackdrop", UDim2.fromScale(0.5, 0.015), UDim2.fromScale(0.64, 0.175), 0.35, true)
	backdrop(screenGui, "OddsBackdrop", UDim2.fromScale(0.16, 0.195), UDim2.fromScale(0.32, 0.45), 0.35, true)
	local revealBackdrop =
		backdrop(screenGui, "RevealBackdrop", UDim2.fromScale(0.5, 0.615), UDim2.fromScale(0.84, 0.09), 1, false)

	local title = label(screenGui, "Title", UDim2.fromScale(0.5, 0.02), UDim2.fromScale(0.6, 0.06), 28)
	title.Text = "Starforge RNG"

	local stardustLabel = label(screenGui, "Stardust", UDim2.fromScale(0.5, 0.09), UDim2.fromScale(0.6, 0.05), 20)
	stardustLabel.Text = "Stardust: -"

	local luckLabel = label(screenGui, "Luck", UDim2.fromScale(0.5, 0.14), UDim2.fromScale(0.6, 0.04), 15)
	luckLabel.Text = "Luck: -"

	local oddsLabel = label(screenGui, "Odds", UDim2.fromScale(0.16, 0.2), UDim2.fromScale(0.3, 0.42), 14)
	oddsLabel.AnchorPoint = Vector2.new(0.5, 0)
	oddsLabel.Font = Enum.Font.Code
	oddsLabel.TextXAlignment = Enum.TextXAlignment.Left
	oddsLabel.TextYAlignment = Enum.TextYAlignment.Top
	oddsLabel.Text = "Odds loading..."

	local revealLabel = label(screenGui, "Reveal", UDim2.fromScale(0.5, 0.62), UDim2.fromScale(0.8, 0.08), 30)
	revealLabel.Text = ""

	local statusLabel = label(screenGui, "Status", UDim2.fromScale(0.5, 0.9), UDim2.fromScale(0.6, 0.04), 15)
	statusLabel.Text = "Waiting for server..."

	local rollButton = Instance.new("TextButton")
	rollButton.Name = "RollButton"
	rollButton.AnchorPoint = Vector2.new(0.5, 0)
	rollButton.Position = UDim2.fromScale(0.5, 0.78)
	rollButton.Size = UDim2.fromScale(0.22, 0.09)
	rollButton.BackgroundColor3 = Color3.fromRGB(70, 60, 160)
	rollButton.Font = Enum.Font.GothamBold
	rollButton.Text = "ROLL"
	rollButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	rollButton.TextSize = 26
	rollButton.AutoButtonColor = true
	rollButton.ZIndex = 2
	rollButton.Parent = screenGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = rollButton

	-- Auto-Roll toggle (#496), right of ROLL; the controller owns its
	-- text/color (locked progress, AUTO: OFF/ON).
	local autoRollButton = Instance.new("TextButton")
	autoRollButton.Name = "AutoRollButton"
	autoRollButton.AnchorPoint = Vector2.new(0.5, 0)
	autoRollButton.Position = UDim2.fromScale(0.705, 0.78)
	autoRollButton.Size = UDim2.fromScale(0.17, 0.09)
	autoRollButton.BackgroundColor3 = Color3.fromRGB(45, 50, 80)
	autoRollButton.Font = Enum.Font.GothamBold
	autoRollButton.Text = "AUTO"
	autoRollButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	autoRollButton.TextSize = 18
	autoRollButton.AutoButtonColor = true
	autoRollButton.ZIndex = 2
	autoRollButton.Parent = screenGui
	local autoCorner = Instance.new("UICorner")
	autoCorner.CornerRadius = UDim.new(0, 12)
	autoCorner.Parent = autoRollButton

	screenGui.Parent = playerGui
	return {
		screenGui = screenGui,
		stardustLabel = stardustLabel,
		luckLabel = luckLabel,
		oddsLabel = oddsLabel,
		revealLabel = revealLabel,
		revealBackdrop = revealBackdrop,
		statusLabel = statusLabel,
		rollButton = rollButton,
		autoRollButton = autoRollButton,
	}
end

return Hud

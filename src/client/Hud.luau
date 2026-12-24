--!strict
-- Code-generated HUD (T11, agent-board #417): title, Stardust + income,
-- pity counters, base/effective odds panel, reveal line, roll button.
-- No GUI instances are authored in Studio. Wiring (remotes, state) lives
-- in HudController.client.luau; this module only builds and returns refs.

export type HudRefs = {
	screenGui: ScreenGui,
	stardustLabel: TextLabel,
	pityLabel: TextLabel,
	oddsLabel: TextLabel,
	revealLabel: TextLabel,
	statusLabel: TextLabel,
	rollButton: TextButton,
}

local Hud = {}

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
	textLabel.TextStrokeTransparency = 0.6
	textLabel.Parent = parent
	return textLabel
end

function Hud.build(playerGui: PlayerGui): HudRefs
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "StarforgeHud"
	screenGui.ResetOnSpawn = false

	local title = label(screenGui, "Title", UDim2.fromScale(0.5, 0.02), UDim2.fromScale(0.6, 0.06), 28)
	title.Text = "Starforge RNG"

	local stardustLabel = label(screenGui, "Stardust", UDim2.fromScale(0.5, 0.09), UDim2.fromScale(0.6, 0.05), 20)
	stardustLabel.Text = "Stardust: -"

	local pityLabel = label(screenGui, "Pity", UDim2.fromScale(0.5, 0.14), UDim2.fromScale(0.6, 0.04), 14)
	pityLabel.Text = "Pity: -"

	local oddsLabel = label(screenGui, "Odds", UDim2.fromScale(0.16, 0.2), UDim2.fromScale(0.3, 0.42), 13)
	oddsLabel.AnchorPoint = Vector2.new(0.5, 0)
	oddsLabel.Font = Enum.Font.Code
	oddsLabel.TextXAlignment = Enum.TextXAlignment.Left
	oddsLabel.TextYAlignment = Enum.TextYAlignment.Top
	oddsLabel.Text = "Odds loading..."

	local revealLabel = label(screenGui, "Reveal", UDim2.fromScale(0.5, 0.62), UDim2.fromScale(0.8, 0.08), 30)
	revealLabel.Text = ""

	local statusLabel = label(screenGui, "Status", UDim2.fromScale(0.5, 0.9), UDim2.fromScale(0.6, 0.04), 14)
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
	rollButton.Parent = screenGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = rollButton

	screenGui.Parent = playerGui
	return {
		screenGui = screenGui,
		stardustLabel = stardustLabel,
		pityLabel = pityLabel,
		oddsLabel = oddsLabel,
		revealLabel = revealLabel,
		statusLabel = statusLabel,
		rollButton = rollButton,
	}
end

return Hud

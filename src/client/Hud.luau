--!strict
-- Code-generated HUD (T11, agent-board #417): title, Stardust + income,
-- luck line (pity counters are hidden, agent-board #497), odds panel,
-- reveal line, roll button, friend-boost label (bottom-right, above
-- the version label) and the Welcome Back offline-earnings modal
-- (agent-board #526; controller shows it once per join).
-- No GUI instances are authored in Studio. Wiring (remotes, state) lives
-- in HudController.client.luau; this module only builds and returns refs.

export type HudRefs = {
	screenGui: ScreenGui,
	stardustLabel: TextLabel,
	luckLabel: TextLabel,
	nextGoalLabel: TextLabel,
	nextGoalFill: Frame,
	oddsLabel: TextLabel,
	revealLabel: TextLabel,
	revealBackdrop: Frame,
	revealFlash: Frame,
	revealStroke: UIStroke,
	statusLabel: TextLabel,
	rollButton: TextButton,
	autoRollButton: TextButton,
	friendBoostLabel: TextLabel,
	welcomeDim: Frame,
	welcomeBodyLabel: TextLabel,
	welcomeButton: TextButton,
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
		stroke.Color = Color3.fromRGB(90, 200, 255)
		stroke.Transparency = 0.45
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

	backdrop(screenGui, "TopBackdrop", UDim2.fromScale(0.5, 0.015), UDim2.fromScale(0.64, 0.225), 0.35, true)
	backdrop(screenGui, "OddsBackdrop", UDim2.fromScale(0.16, 0.25), UDim2.fromScale(0.32, 0.4), 0.35, true)
	local revealBackdrop =
		backdrop(screenGui, "RevealBackdrop", UDim2.fromScale(0.5, 0.615), UDim2.fromScale(0.84, 0.09), 1, false)

	-- Expanding rarity-colored ring behind the reveal (#498): the genre
	-- star-burst beat, as a smooth tweened circle (no flashing). The
	-- controller sets color/size/transparency per roll; Epic+ only.
	local revealFlash = Instance.new("Frame")
	revealFlash.Name = "RevealFlash"
	revealFlash.AnchorPoint = Vector2.new(0.5, 0.5)
	revealFlash.Position = UDim2.fromScale(0.5, 0.66)
	revealFlash.Size = UDim2.fromOffset(40, 40)
	revealFlash.BackgroundTransparency = 1
	revealFlash.BorderSizePixel = 0
	revealFlash.ZIndex = 1
	revealFlash.Parent = screenGui
	local flashCorner = Instance.new("UICorner")
	flashCorner.CornerRadius = UDim.new(0.5, 0)
	flashCorner.Parent = revealFlash
	local revealStroke = Instance.new("UIStroke")
	revealStroke.Thickness = 3
	revealStroke.Transparency = 1
	revealStroke.Parent = revealFlash

	local title = label(screenGui, "Title", UDim2.fromScale(0.5, 0.02), UDim2.fromScale(0.6, 0.06), 28)
	title.Text = "Starforge RNG"
	local titleGradient = Instance.new("UIGradient")
	titleGradient.Color = ColorSequence.new(Color3.fromRGB(90, 240, 255), Color3.fromRGB(190, 110, 255))
	titleGradient.Parent = title

	local stardustLabel = label(screenGui, "Stardust", UDim2.fromScale(0.5, 0.09), UDim2.fromScale(0.6, 0.05), 20)
	stardustLabel.Text = "Stardust: -"

	local luckLabel = label(screenGui, "Luck", UDim2.fromScale(0.5, 0.14), UDim2.fromScale(0.6, 0.04), 15)
	luckLabel.Text = "Luck: -"

	-- NEXT-goal bar (#522): nearest goal label + progress fill, always
	-- visible under the luck line; controller sets text/fill/color.
	local nextGoalLabel = label(screenGui, "NextGoal", UDim2.fromScale(0.5, 0.175), UDim2.fromScale(0.6, 0.035), 14)
	nextGoalLabel.Text = "NEXT: -"
	local nextGoalBar = Instance.new("Frame")
	nextGoalBar.Name = "NextGoalBar"
	nextGoalBar.AnchorPoint = Vector2.new(0.5, 0)
	nextGoalBar.Position = UDim2.fromScale(0.5, 0.212)
	nextGoalBar.Size = UDim2.fromScale(0.5, 0.016)
	nextGoalBar.BackgroundColor3 = Color3.fromRGB(30, 36, 60)
	nextGoalBar.BackgroundTransparency = 0.25
	nextGoalBar.BorderSizePixel = 0
	nextGoalBar.ZIndex = 2
	nextGoalBar.Parent = screenGui
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0.5, 0)
	barCorner.Parent = nextGoalBar
	local nextGoalFill = Instance.new("Frame")
	nextGoalFill.Name = "NextGoalFill"
	nextGoalFill.AnchorPoint = Vector2.new(0, 0.5)
	nextGoalFill.Position = UDim2.fromScale(0, 0.5)
	nextGoalFill.Size = UDim2.fromScale(0, 1)
	nextGoalFill.BackgroundColor3 = Color3.fromRGB(90, 200, 255)
	nextGoalFill.BorderSizePixel = 0
	nextGoalFill.ZIndex = 3
	nextGoalFill.Parent = nextGoalBar
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.5, 0)
	fillCorner.Parent = nextGoalFill

	local oddsLabel = label(screenGui, "Odds", UDim2.fromScale(0.16, 0.255), UDim2.fromScale(0.3, 0.38), 14)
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
	-- Neon genre button (#498): violet-to-cyan gradient + bright stroke.
	local rollGradient = Instance.new("UIGradient")
	rollGradient.Color = ColorSequence.new(Color3.fromRGB(120, 70, 220), Color3.fromRGB(40, 160, 220))
	rollGradient.Rotation = 25
	rollGradient.Parent = rollButton
	local rollStroke = Instance.new("UIStroke")
	rollStroke.Color = Color3.fromRGB(140, 230, 255)
	rollStroke.Transparency = 0.25
	rollStroke.Thickness = 2
	rollStroke.Parent = rollButton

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

	-- Friend boost (#526): bottom-right, stacked above the version
	-- label (VersionLabel.client.luau owns the corner line itself).
	local friendBoostLabel = Instance.new("TextLabel")
	friendBoostLabel.Name = "FriendBoost"
	friendBoostLabel.AnchorPoint = Vector2.new(1, 1)
	friendBoostLabel.Position = UDim2.new(1, -8, 1, -28)
	friendBoostLabel.Size = UDim2.fromOffset(300, 18)
	friendBoostLabel.BackgroundTransparency = 1
	friendBoostLabel.Font = Enum.Font.GothamBold
	friendBoostLabel.Text = "Friend boost: +0% (invite friends!)"
	friendBoostLabel.TextColor3 = Color3.fromRGB(140, 255, 190)
	friendBoostLabel.TextSize = 13
	friendBoostLabel.TextStrokeTransparency = 0.4
	friendBoostLabel.TextXAlignment = Enum.TextXAlignment.Right
	friendBoostLabel.TextYAlignment = Enum.TextYAlignment.Bottom
	friendBoostLabel.ZIndex = 2
	friendBoostLabel.Parent = screenGui

	-- Welcome Back modal (#526): dim + centered panel, hidden until
	-- the controller sees a positive server-computed offline amount
	-- in session info. The credit already landed server-side at load;
	-- the button only dismisses (no claim remote, no paid multiplier).
	local welcomeDim = Instance.new("Frame")
	welcomeDim.Name = "WelcomeBackDim"
	welcomeDim.Size = UDim2.fromScale(1, 1)
	welcomeDim.BackgroundColor3 = Color3.fromRGB(4, 6, 16)
	welcomeDim.BackgroundTransparency = 0.45
	welcomeDim.BorderSizePixel = 0
	welcomeDim.Active = true
	welcomeDim.Visible = false
	welcomeDim.ZIndex = 10
	welcomeDim.Parent = screenGui
	local welcomePanel = Instance.new("Frame")
	welcomePanel.Name = "WelcomeBackPanel"
	welcomePanel.AnchorPoint = Vector2.new(0.5, 0.5)
	welcomePanel.Position = UDim2.fromScale(0.5, 0.5)
	welcomePanel.Size = UDim2.fromOffset(420, 250)
	welcomePanel.BackgroundColor3 = Color3.fromRGB(14, 18, 40)
	welcomePanel.BorderSizePixel = 0
	welcomePanel.ZIndex = 11
	welcomePanel.Parent = welcomeDim
	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, 14)
	panelCorner.Parent = welcomePanel
	local panelStroke = Instance.new("UIStroke")
	panelStroke.Color = Color3.fromRGB(90, 200, 255)
	panelStroke.Transparency = 0.3
	panelStroke.Thickness = 2
	panelStroke.Parent = welcomePanel
	local welcomeTitle =
		label(welcomePanel, "WelcomeBackTitle", UDim2.fromScale(0.5, 0.06), UDim2.fromScale(0.9, 0.16), 30)
	welcomeTitle.Text = "Welcome Back!"
	welcomeTitle.ZIndex = 12
	local welcomeBodyLabel =
		label(welcomePanel, "WelcomeBackBody", UDim2.fromScale(0.5, 0.26), UDim2.fromScale(0.88, 0.42), 17)
	welcomeBodyLabel.Font = Enum.Font.Gotham
	welcomeBodyLabel.Text = ""
	welcomeBodyLabel.TextWrapped = true
	welcomeBodyLabel.TextYAlignment = Enum.TextYAlignment.Top
	welcomeBodyLabel.ZIndex = 12
	local welcomeButton = Instance.new("TextButton")
	welcomeButton.Name = "WelcomeBackButton"
	welcomeButton.AnchorPoint = Vector2.new(0.5, 1)
	welcomeButton.Position = UDim2.fromScale(0.5, 0.94)
	welcomeButton.Size = UDim2.fromOffset(180, 46)
	welcomeButton.BackgroundColor3 = Color3.fromRGB(40, 140, 80)
	welcomeButton.Font = Enum.Font.GothamBold
	welcomeButton.Text = "Got it"
	welcomeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	welcomeButton.TextSize = 20
	welcomeButton.AutoButtonColor = true
	welcomeButton.ZIndex = 12
	welcomeButton.Parent = welcomePanel
	local welcomeCorner = Instance.new("UICorner")
	welcomeCorner.CornerRadius = UDim.new(0, 10)
	welcomeCorner.Parent = welcomeButton

	screenGui.Parent = playerGui
	return {
		screenGui = screenGui,
		stardustLabel = stardustLabel,
		luckLabel = luckLabel,
		nextGoalLabel = nextGoalLabel,
		nextGoalFill = nextGoalFill,
		oddsLabel = oddsLabel,
		revealLabel = revealLabel,
		revealBackdrop = revealBackdrop,
		revealFlash = revealFlash,
		revealStroke = revealStroke,
		statusLabel = statusLabel,
		rollButton = rollButton,
		autoRollButton = autoRollButton,
		friendBoostLabel = friendBoostLabel,
		welcomeDim = welcomeDim,
		welcomeBodyLabel = welcomeBodyLabel,
		welcomeButton = welcomeButton,
	}
end

return Hud

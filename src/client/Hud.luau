--!strict
-- Code-generated HUD (T11, agent-board #417; chunky genre restyle
-- #525): big outlined title, bottom-left currency/stat counters,
-- bottom-right friend-boost slot (real server-counted boost, #526),
-- odds panel, reveal line, roll button, and the single Welcome Back
-- offline-earnings modal (#525 visuals, #526 session payload;
-- unified agent-board #535). Luck line stays visible; pity counters
-- are hidden (agent-board #497).
-- No GUI instances are authored in Studio. Wiring (remotes, state) lives
-- in HudController.client.luau; this module only builds and returns refs.

export type HudRefs = {
	screenGui: ScreenGui,
	stardustLabel: TextLabel,
	statsLabel: TextLabel,
	luckLabel: TextLabel,
	friendBoostLabel: TextLabel,
	welcomePanel: Frame,
	welcomeLabel: TextLabel,
	welcomeClaimButton: TextButton,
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
}

local Theme = require(script.Parent:WaitForChild("Theme"))

local Hud = {}

local function color(rgb: Theme.Rgb): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

-- Chunky outline (#525): thick near-black stroke on frames/buttons/
-- labels is the screenshots' core text/button language.
local function outline(parent: Instance, thickness: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color(Theme.Outline)
	stroke.Thickness = thickness
	stroke.Parent = parent
	return stroke
end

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
	frame.BackgroundColor3 = color(Theme.CounterDark)
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	frame.ZIndex = 1
	frame.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = frame
	if withStroke then
		outline(frame, 3)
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
	textLabel.Font = Enum.Font.LuckiestGuy
	textLabel.TextColor3 = color(Theme.White)
	textLabel.TextSize = textSize
	textLabel.TextStrokeTransparency = 0
	outline(textLabel, 2)
	textLabel.ZIndex = 2
	textLabel.Parent = parent
	return textLabel
end

function Hud.build(playerGui: PlayerGui): HudRefs
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "StarforgeHud"
	screenGui.ResetOnSpawn = false

	backdrop(screenGui, "TopBackdrop", UDim2.fromScale(0.5, 0.01), UDim2.fromScale(0.54, 0.17), 0.15, true)
	backdrop(screenGui, "OddsBackdrop", UDim2.fromScale(0.87, 0.01), UDim2.fromScale(0.24, 0.36), 0.15, true)
	-- Bottom-left currency/stat counters + bottom-right friend boost
	-- slot (#525 screenshot layout).
	backdrop(screenGui, "CounterBackdrop", UDim2.fromScale(0.115, 0.775), UDim2.fromScale(0.21, 0.2), 0.1, true)
	backdrop(screenGui, "FriendBoostBackdrop", UDim2.fromScale(0.9, 0.83), UDim2.fromScale(0.18, 0.12), 0.1, true)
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

	local title = label(screenGui, "Title", UDim2.fromScale(0.5, 0.015), UDim2.fromScale(0.52, 0.07), 36)
	title.Text = "Starforge RNG"
	local titleGradient = Instance.new("UIGradient")
	titleGradient.Color = ColorSequence.new(Color3.fromRGB(90, 240, 255), Color3.fromRGB(190, 110, 255))
	titleGradient.Parent = title

	local stardustLabel = label(screenGui, "Stardust", UDim2.fromScale(0.115, 0.785), UDim2.fromScale(0.2, 0.055), 24)
	stardustLabel.Text = "Stardust: -"
	stardustLabel.TextColor3 = color(Theme.Gold)
	local statsLabel = label(screenGui, "Stats", UDim2.fromScale(0.115, 0.845), UDim2.fromScale(0.2, 0.05), 16)
	statsLabel.Text = "+0/sec"
	local luckLabel = label(screenGui, "Luck", UDim2.fromScale(0.115, 0.9), UDim2.fromScale(0.2, 0.05), 16)
	luckLabel.Text = "Luck: -"
	local friendBoostLabel =
		label(screenGui, "FriendBoost", UDim2.fromScale(0.9, 0.845), UDim2.fromScale(0.17, 0.09), 17)
	friendBoostLabel.Text = "Friend boost: +0% (invite friends!)"

	-- NEXT-goal bar (#522): nearest goal label + progress fill, always
	-- visible under the luck line; controller sets text/fill/color.
	local nextGoalLabel = label(screenGui, "NextGoal", UDim2.fromScale(0.5, 0.09), UDim2.fromScale(0.52, 0.04), 17)
	nextGoalLabel.Text = "NEXT: -"
	local nextGoalBar = Instance.new("Frame")
	nextGoalBar.Name = "NextGoalBar"
	nextGoalBar.AnchorPoint = Vector2.new(0.5, 0)
	nextGoalBar.Position = UDim2.fromScale(0.5, 0.135)
	nextGoalBar.Size = UDim2.fromScale(0.46, 0.022)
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

	local oddsLabel = label(screenGui, "Odds", UDim2.fromScale(0.87, 0.02), UDim2.fromScale(0.22, 0.34), 13)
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
	rollButton.Size = UDim2.fromScale(0.24, 0.11)
	rollButton.BackgroundColor3 = color(Theme.ShopGreen)
	rollButton.Font = Enum.Font.LuckiestGuy
	rollButton.Text = "ROLL"
	rollButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	rollButton.TextSize = 34
	rollButton.AutoButtonColor = true
	rollButton.ZIndex = 2
	rollButton.Parent = screenGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = rollButton
	outline(rollButton, 4)

	-- Auto-Roll toggle (#496), right of ROLL; the controller owns its
	-- text/color (locked progress, AUTO: OFF/ON).
	local autoRollButton = Instance.new("TextButton")
	autoRollButton.Name = "AutoRollButton"
	autoRollButton.AnchorPoint = Vector2.new(0.5, 0)
	autoRollButton.Position = UDim2.fromScale(0.705, 0.78)
	autoRollButton.Size = UDim2.fromScale(0.17, 0.09)
	autoRollButton.BackgroundColor3 = Color3.fromRGB(45, 50, 80)
	autoRollButton.Font = Enum.Font.LuckiestGuy
	autoRollButton.Text = "AUTO"
	autoRollButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	autoRollButton.TextSize = 18
	autoRollButton.AutoButtonColor = true
	autoRollButton.ZIndex = 2
	autoRollButton.Parent = screenGui
	local autoCorner = Instance.new("UICorner")
	autoCorner.CornerRadius = UDim.new(0, 12)
	autoCorner.Parent = autoRollButton
	outline(autoRollButton, 3)

	-- Welcome Back modal (#525 visuals + #526 session payload,
	-- unified #535): purple header, exact server offline math for
	-- earnings already credited, CLAIM dismisses (never re-grants,
	-- no paid multiplier). Controller shows it once per join.
	local welcomePanel = Instance.new("Frame")
	welcomePanel.Name = "WelcomeBack"
	welcomePanel.AnchorPoint = Vector2.new(0.5, 0.5)
	welcomePanel.Position = UDim2.fromScale(0.5, 0.5)
	welcomePanel.Size = UDim2.fromScale(0.38, 0.36)
	welcomePanel.BackgroundColor3 = color(Theme.PanelBody)
	welcomePanel.BorderSizePixel = 0
	welcomePanel.Visible = false
	welcomePanel.ZIndex = 10
	welcomePanel.Parent = screenGui
	local welcomeCorner = Instance.new("UICorner")
	welcomeCorner.CornerRadius = UDim.new(0, 16)
	welcomeCorner.Parent = welcomePanel
	outline(welcomePanel, 4)
	local welcomeHeader = Instance.new("Frame")
	welcomeHeader.Name = "Header"
	welcomeHeader.Size = UDim2.fromScale(1, 0.22)
	welcomeHeader.BackgroundColor3 = color(Theme.HeaderPurple)
	welcomeHeader.BorderSizePixel = 0
	welcomeHeader.ZIndex = 11
	welcomeHeader.Parent = welcomePanel
	local welcomeTitle = label(welcomePanel, "Title", UDim2.fromScale(0.5, 0.02), UDim2.fromScale(0.9, 0.18), 30)
	welcomeTitle.Text = "WELCOME BACK!"
	welcomeTitle.ZIndex = 12
	local welcomeLabel = label(welcomePanel, "Earnings", UDim2.fromScale(0.5, 0.26), UDim2.fromScale(0.9, 0.46), 17)
	welcomeLabel.Text = ""
	welcomeLabel.TextWrapped = true
	welcomeLabel.ZIndex = 12
	local welcomeClaimButton = Instance.new("TextButton")
	welcomeClaimButton.Name = "ClaimButton"
	welcomeClaimButton.AnchorPoint = Vector2.new(0.5, 0)
	welcomeClaimButton.Position = UDim2.fromScale(0.5, 0.76)
	welcomeClaimButton.Size = UDim2.fromScale(0.5, 0.18)
	welcomeClaimButton.BackgroundColor3 = color(Theme.ShopGreen)
	welcomeClaimButton.Font = Enum.Font.LuckiestGuy
	welcomeClaimButton.Text = "CLAIM"
	welcomeClaimButton.TextColor3 = color(Theme.White)
	welcomeClaimButton.TextSize = 28
	welcomeClaimButton.ZIndex = 12
	welcomeClaimButton.Parent = welcomePanel
	local claimCorner = Instance.new("UICorner")
	claimCorner.CornerRadius = UDim.new(0, 12)
	claimCorner.Parent = welcomeClaimButton
	outline(welcomeClaimButton, 3)
	welcomeClaimButton.Activated:Connect(function()
		welcomePanel.Visible = false
	end)

	screenGui.Parent = playerGui
	return {
		screenGui = screenGui,
		stardustLabel = stardustLabel,
		statsLabel = statsLabel,
		luckLabel = luckLabel,
		friendBoostLabel = friendBoostLabel,
		welcomePanel = welcomePanel,
		welcomeLabel = welcomeLabel,
		welcomeClaimButton = welcomeClaimButton,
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
	}
end

return Hud

--!strict
-- Code-generated HUD (T11, agent-board #417; chunky genre restyle
-- #525): big outlined title, bottom-left currency/stat counters,
-- bottom-right friend-boost slot (real server-counted boost, #526),
-- Studio-only odds panel (#633, dev window; hidden for players),
-- reveal line, roll button, and the single Welcome Back
-- offline-earnings modal (#525 visuals, #526 session payload;
-- unified agent-board #535). Luck line stays visible; pity counters
-- are hidden (agent-board #497). Every panel label is parented
-- inside its panel frame and sized/positioned by scale relative to
-- that frame, with wrapping + scaled text capped by a size
-- constraint, so text cannot drift outside or clip its box at any
-- resolution/aspect (agent-board #604; the NEXT-goal bar is gone).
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
	oddsLabel: TextLabel,
	revealLabel: TextLabel,
	revealTierLabel: TextLabel,
	revealTierStroke: UIStroke,
	popups: { TextLabel },
	popupStrokes: { UIStroke },
	revealBackdrop: Frame,
	revealFlash: Frame,
	revealStroke: UIStroke,
	statusLabel: TextLabel,
	rollButton: TextButton,
	-- Timing-slider forge panel (#606): vertical slider with green
	-- zone + marker on the left, anvil/hammer/planet on the right,
	-- feedback + tier labels inside the panel frame (#604 pattern).
	forgePanel: Frame,
	forgeGreenZone: Frame,
	forgeMarker: Frame,
	forgePlanet: Frame,
	forgeHammer: Frame,
	forgeFeedbackLabel: TextLabel,
	forgeTierLabel: TextLabel,
	forgeStrikeButton: TextButton,
}

local Theme = require(script.Parent:WaitForChild("Theme"))
local HudMath = require(script.Parent:WaitForChild("HudMath"))
local TweenService = game:GetService("TweenService")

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

-- Brainrot gradient (agent-board #805): UIGradient multiplies
-- BackgroundColor3, so white-to-grey shading keeps every dynamic
-- state colour while giving the saturated top-lit fill.
local function shade(parent: Instance)
	local gradient = Instance.new("UIGradient")
	local top, bottom = Theme.gradientStops()
	gradient.Color = ColorSequence.new(color(top), color(bottom))
	gradient.Rotation = 90
	gradient.Parent = parent
end

-- Button hover/press juice (#725): a UIScale tweens to the Theme
-- motion scales; restores on leave/release so a press that slides
-- off never leaves the button squashed.
local function juiceButton(button: TextButton)
	local scale = Instance.new("UIScale")
	scale.Parent = button
	local function to(state: string)
		TweenService:Create(
			scale,
			TweenInfo.new(Theme.ButtonTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = Theme.buttonScale(state) }
		):Play()
	end
	button.MouseEnter:Connect(function()
		to("hover")
	end)
	button.MouseLeave:Connect(function()
		to("rest")
	end)
	button.MouseButton1Down:Connect(function()
		to("press")
	end)
	button.MouseButton1Up:Connect(function()
		to("hover")
	end)
end

-- Semi-transparent dark panel behind a label group so white text stays
-- readable over a bright sky/plot (#485); its labels are children of
-- the frame (ZIndex 2), never siblings positioned on the screen, so
-- the text moves and scales with the box (#604). ClipsDescendants +
-- UIPadding keep child text inside the rounded box with a margin.
-- The reveal backdrop starts fully transparent and the controller
-- fades it in only for Epic+ rolls.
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
	frame.ClipsDescendants = true
	frame.ZIndex = 1
	frame.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = frame
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 6)
	padding.PaddingBottom = UDim.new(0, 6)
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.Parent = frame
	shade(frame)
	if withStroke then
		outline(frame, 4)
	end
	return frame
end

-- Fit text to its own box (#604): wrap instead of overflowing, and
-- scale the font down (never above the design size) when the box is
-- too narrow/short for the text at that size.
local function fitText(textObject: TextLabel | TextButton, designSize: number)
	local maxSize, minSize = Theme.fittedTextSizeRange(designSize)
	textObject.TextWrapped = true
	textObject.TextScaled = true
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = maxSize
	constraint.MinTextSize = minSize
	constraint.Parent = textObject
end

-- Panel label: parent is the panel frame, position/size are scale
-- relative to that frame (anchor at the label centre), so the label
-- box is always inside the panel box. `scaled` is false only for the
-- reveal line, whose TextSize the controller tweens per roll; it
-- still wraps inside its backdrop.
local function label(
	parent: Instance,
	name: string,
	position: UDim2,
	size: UDim2,
	textSize: number,
	scaled: boolean?
): TextLabel
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = name
	textLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	textLabel.Position = position
	textLabel.Size = size
	textLabel.BackgroundTransparency = 1
	textLabel.Font = Enum.Font.FredokaOne
	textLabel.TextColor3 = color(Theme.White)
	textLabel.TextSize = textSize
	textLabel.TextStrokeTransparency = 0
	if scaled == false then
		textLabel.TextWrapped = true
	else
		fitText(textLabel, textSize)
	end
	outline(textLabel, 2)
	textLabel.ZIndex = 2
	textLabel.Parent = parent
	return textLabel
end

-- showOddsPanel: Studio/dev only (#633); players never see the
-- odds panel. Controller passes HudMath.oddsPanelVisible(IsStudio).
function Hud.build(playerGui: PlayerGui, showOddsPanel: boolean): HudRefs
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "StarforgeHud"
	screenGui.ResetOnSpawn = false

	-- Top-center pill title (#723; #604: no NEXT line under it).
	local topBackdrop =
		backdrop(screenGui, "TopBackdrop", UDim2.fromScale(0.5, 0.01), UDim2.fromScale(0.4, 0.09), 0.15, true)
	local topCorner = topBackdrop:FindFirstChildOfClass("UICorner")
	if topCorner ~= nil then
		topCorner.CornerRadius = UDim.new(0.5, 0)
	end
	local oddsBackdrop =
		backdrop(screenGui, "OddsBackdrop", UDim2.fromScale(0.87, 0.01), UDim2.fromScale(0.24, 0.36), 0.15, true)
	oddsBackdrop.Visible = showOddsPanel
	-- Bottom-left stats with NO panel (#723, video 1:12/4:54): the
	-- backdrop frame only groups/scales the outlined labels, it is
	-- fully transparent with no stroke. Same for friend boost.
	local counterBackdrop =
		backdrop(screenGui, "CounterBackdrop", UDim2.fromScale(0.115, 0.775), UDim2.fromScale(0.21, 0.2), 1, false)
	local friendBoostBackdrop =
		backdrop(screenGui, "FriendBoostBackdrop", UDim2.fromScale(0.9, 0.83), UDim2.fromScale(0.18, 0.12), 1, false)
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

	local title = label(topBackdrop, "Title", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.96, 0.9), 36)
	title.Text = "Starforge RNG"
	local titleGradient = Instance.new("UIGradient")
	titleGradient.Color = ColorSequence.new(color(Theme.TitleCyan), color(Theme.TitlePurple))
	titleGradient.Parent = title

	local stardustLabel = label(counterBackdrop, "Stardust", UDim2.fromScale(0.5, 0.2), UDim2.fromScale(0.96, 0.4), 36)
	stardustLabel.Text = "Stardust: -"
	stardustLabel.TextColor3 = color(Theme.Gold)
	local statsLabel = label(counterBackdrop, "Stats", UDim2.fromScale(0.5, 0.56), UDim2.fromScale(0.96, 0.28), 18)
	statsLabel.Text = "+0/sec"
	local luckLabel = label(counterBackdrop, "Luck", UDim2.fromScale(0.5, 0.83), UDim2.fromScale(0.96, 0.28), 16)
	luckLabel.Text = "Luck: -"
	local friendBoostLabel =
		label(friendBoostBackdrop, "FriendBoost", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.96, 0.92), 17)
	friendBoostLabel.Text = "Friend boost: +0% (invite friends!)"

	local oddsLabel = label(oddsBackdrop, "Odds", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.98, 0.98), 13)
	oddsLabel.Font = Enum.Font.Code
	oddsLabel.TextXAlignment = Enum.TextXAlignment.Left
	oddsLabel.TextYAlignment = Enum.TextYAlignment.Top
	oddsLabel.Text = "Odds loading..."

	-- Reveal line wraps inside its backdrop; TextSize stays
	-- controller-tweened per roll, so no TextScaled here.
	local revealLabel =
		label(revealBackdrop, "Reveal", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.98, 0.95), 30, false)
	revealLabel.Text = ""

	-- Big floating rarity word above the reveal line (#725): the
	-- reference reveal beat (UNCOMMON/LEGENDARY/MYTHIC in tier
	-- colour), controller-popped/faded with the reveal. Built
	-- directly, not via label(): it floats on the screen by design.
	local revealTierLabel = Instance.new("TextLabel")
	revealTierLabel.Name = "RevealTier"
	revealTierLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	revealTierLabel.Position = UDim2.fromScale(0.5, 0.545)
	revealTierLabel.Size = UDim2.fromScale(0.7, 0.08)
	revealTierLabel.BackgroundTransparency = 1
	revealTierLabel.Font = Enum.Font.FredokaOne
	revealTierLabel.Text = ""
	revealTierLabel.TextSize = 30
	revealTierLabel.TextTransparency = 1
	revealTierLabel.TextStrokeTransparency = 1
	revealTierLabel.ZIndex = 3
	revealTierLabel.Parent = screenGui
	-- UIStroke.Transparency is independent of TextTransparency
	-- (#746): retain the stroke so the controller fades/restores it
	-- with the text; start transparent like the label.
	local revealTierStroke = outline(revealTierLabel, 3)
	revealTierStroke.Transparency = 1

	-- Pooled floating gain popups (#725): fixed pool built once,
	-- controller reuses round-robin (rise + fade), never allocates
	-- per gain. Outlined, tier/gain coloured by the controller.
	local popups: { TextLabel } = {}
	local popupStrokes: { UIStroke } = {}
	for index = 1, HudMath.popupProfile().poolSize do
		local popup = Instance.new("TextLabel")
		popup.Name = "GainPopup" .. index
		popup.AnchorPoint = Vector2.new(0.5, 0.5)
		popup.Position = UDim2.fromScale(0.5, 0.58)
		popup.Size = UDim2.fromScale(0.4, 0.06)
		popup.BackgroundTransparency = 1
		popup.Font = Enum.Font.SourceSansBold
		popup.Text = ""
		popup.TextSize = 26
		popup.TextTransparency = 1
		popup.TextStrokeTransparency = 1
		popup.Visible = false
		popup.ZIndex = 12
		popup.Parent = screenGui
		-- Retained for the controller's rise/fade (#746, as above).
		local popupStroke = outline(popup, 3)
		popupStroke.Transparency = 1
		table.insert(popups, popup)
		table.insert(popupStrokes, popupStroke)
	end

	local statusLabel = label(screenGui, "Status", UDim2.fromScale(0.5, 0.92), UDim2.fromScale(0.8, 0.04), 15)
	statusLabel.Text = "Waiting for server..."

	local rollButton = Instance.new("TextButton")
	rollButton.Name = "RollButton"
	rollButton.AnchorPoint = Vector2.new(0.5, 0)
	-- Manual rolling only (#607): FORGE (renamed #632) is centred and widened into
	-- the space the removed AUTO toggle used to sit in.
	rollButton.Position = UDim2.fromScale(0.5, 0.78)
	rollButton.Size = UDim2.fromScale(0.34, 0.11)
	rollButton.BackgroundColor3 = color(Theme.ShopGreen)
	rollButton.Font = Enum.Font.FredokaOne
	rollButton.Text = "FORGE"
	rollButton.TextColor3 = color(Theme.White)
	rollButton.TextSize = 34
	fitText(rollButton, 34)
	rollButton.AutoButtonColor = true
	rollButton.ZIndex = 2
	rollButton.Parent = screenGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = rollButton
	shade(rollButton)
	outline(rollButton, 5)
	juiceButton(rollButton)

	-- Timing-slider forge panel (#606): shown while a roll's slider
	-- runs and during the anvil reveal. Every child is positioned by
	-- scale inside this frame (text wraps/scales via label(), #604),
	-- so nothing drifts outside the box at any aspect. The marker
	-- oscillates up/down the left track past the green zone; the
	-- planet sits on the anvil and transforms tier by tier as the
	-- hammer strikes. Code-built primitives only, no copied assets.
	local forgePanel = Instance.new("Frame")
	forgePanel.Name = "ForgePanel"
	forgePanel.AnchorPoint = Vector2.new(0.5, 0.5)
	forgePanel.Position = UDim2.fromScale(0.5, 0.42)
	forgePanel.Size = UDim2.fromScale(0.44, 0.36)
	forgePanel.BackgroundColor3 = color(Theme.CounterDark)
	forgePanel.BackgroundTransparency = 0.1
	forgePanel.BorderSizePixel = 0
	forgePanel.ClipsDescendants = true
	forgePanel.Visible = false
	forgePanel.ZIndex = 4
	forgePanel.Parent = screenGui
	local forgeCorner = Instance.new("UICorner")
	forgeCorner.CornerRadius = UDim.new(0, 14)
	forgeCorner.Parent = forgePanel
	shade(forgePanel)
	outline(forgePanel, 4)

	local function forgePart(name: string, position: UDim2, size: UDim2, partColor: Color3, zIndex: number): Frame
		local part = Instance.new("Frame")
		part.Name = name
		part.AnchorPoint = Vector2.new(0.5, 0.5)
		part.Position = position
		part.Size = size
		part.BackgroundColor3 = partColor
		part.BorderSizePixel = 0
		part.ZIndex = zIndex
		part.Parent = forgePanel
		return part
	end

	-- Vertical slider track + green zone + marker (controller sets
	-- the zone band and marker height from the server slider).
	local forgeTrack =
		forgePart("SliderTrack", UDim2.fromScale(0.1, 0.56), UDim2.fromScale(0.06, 0.74), color(Theme.ForgeTrack), 5)
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0.5, 0)
	trackCorner.Parent = forgeTrack
	shade(forgeTrack)
	outline(forgeTrack, 2)
	local forgeGreenZone = Instance.new("Frame")
	forgeGreenZone.Name = "GreenZone"
	forgeGreenZone.AnchorPoint = Vector2.new(0.5, 0.5)
	forgeGreenZone.Position = UDim2.fromScale(0.5, 0.5)
	forgeGreenZone.Size = UDim2.fromScale(1, 0.18)
	forgeGreenZone.BackgroundColor3 = color(Theme.PopupGreen)
	forgeGreenZone.BackgroundTransparency = 0.25
	forgeGreenZone.BorderSizePixel = 0
	forgeGreenZone.ZIndex = 6
	forgeGreenZone.Parent = forgeTrack
	shade(forgeGreenZone)
	local forgeMarker = Instance.new("Frame")
	forgeMarker.Name = "Marker"
	forgeMarker.AnchorPoint = Vector2.new(0.5, 0.5)
	forgeMarker.Position = UDim2.fromScale(0.5, 1)
	forgeMarker.Size = UDim2.new(1.9, 0, 0, 6)
	forgeMarker.BackgroundColor3 = color(Theme.White)
	forgeMarker.BorderSizePixel = 0
	forgeMarker.ZIndex = 7
	forgeMarker.Parent = forgeTrack
	outline(forgeMarker, 1)

	-- Anvil (top plate, stem, base) with the planet resting on it.
	forgePart("AnvilBase", UDim2.fromScale(0.56, 0.82), UDim2.fromScale(0.34, 0.07), color(Theme.AnvilBase), 5)
	forgePart("AnvilStem", UDim2.fromScale(0.56, 0.76), UDim2.fromScale(0.12, 0.08), color(Theme.AnvilStem), 5)
	forgePart("AnvilTop", UDim2.fromScale(0.56, 0.71), UDim2.fromScale(0.44, 0.06), color(Theme.AnvilTop), 5)
	local forgePlanet =
		forgePart("Planet", UDim2.fromScale(0.56, 0.56), UDim2.fromOffset(52, 52), color(Theme.PlanetCommon), 6)
	local planetCorner = Instance.new("UICorner")
	planetCorner.CornerRadius = UDim.new(0.5, 0)
	planetCorner.Parent = forgePlanet
	outline(forgePlanet, 2)

	-- Hammer: handle frame the controller swings (Rotation tween),
	-- head across its top. Pivot is the handle centre.
	local forgeHammer =
		forgePart("Hammer", UDim2.fromScale(0.84, 0.5), UDim2.fromOffset(14, 96), color(Theme.HammerWood), 7)
	forgeHammer.Rotation = -35
	outline(forgeHammer, 2)
	local hammerHead = Instance.new("Frame")
	hammerHead.Name = "HammerHead"
	hammerHead.AnchorPoint = Vector2.new(0.5, 0.5)
	hammerHead.Position = UDim2.fromScale(0.5, 0.02)
	hammerHead.Size = UDim2.fromOffset(58, 24)
	hammerHead.BackgroundColor3 = color(Theme.HammerHead)
	hammerHead.BorderSizePixel = 0
	hammerHead.ZIndex = 7
	hammerHead.Parent = forgeHammer
	outline(hammerHead, 2)

	local forgeFeedbackLabel =
		label(forgePanel, "ForgeFeedback", UDim2.fromScale(0.5, 0.09), UDim2.fromScale(0.96, 0.16), 24)
	forgeFeedbackLabel.Text = "Click anywhere to hit the green zone!"
	forgeFeedbackLabel.ZIndex = 8
	local forgeTierLabel = label(forgePanel, "ForgeTier", UDim2.fromScale(0.56, 0.93), UDim2.fromScale(0.72, 0.12), 20)
	forgeTierLabel.Text = ""
	forgeTierLabel.ZIndex = 8

	-- Legacy whole-panel strike target, now inert (#632): the strike
	-- is click/tap/space anywhere, wired in the controller via
	-- UserInputService; keeping this button visible/active would make
	-- panel clicks count as processed HUD input and be ignored.
	local forgeStrikeButton = Instance.new("TextButton")
	forgeStrikeButton.Name = "StrikeButton"
	forgeStrikeButton.Size = UDim2.fromScale(1, 1)
	forgeStrikeButton.BackgroundTransparency = 1
	forgeStrikeButton.Text = ""
	forgeStrikeButton.AutoButtonColor = false
	forgeStrikeButton.ZIndex = 9
	forgeStrikeButton.Visible = false
	forgeStrikeButton.Active = false
	forgeStrikeButton.Parent = forgePanel

	-- Welcome Back modal (#525 visuals + #526 session payload,
	-- unified #535; green header since #723): exact server offline math for
	-- earnings already credited, CLAIM dismisses (never re-grants,
	-- no paid multiplier). Controller shows it once per join.
	local welcomePanel = Instance.new("Frame")
	welcomePanel.Name = "WelcomeBack"
	welcomePanel.AnchorPoint = Vector2.new(0.5, 0.5)
	welcomePanel.Position = UDim2.fromScale(0.5, 0.5)
	welcomePanel.Size = UDim2.fromScale(0.38, 0.36)
	welcomePanel.BackgroundColor3 = color(Theme.PanelBody)
	welcomePanel.BorderSizePixel = 0
	welcomePanel.ClipsDescendants = true
	welcomePanel.Visible = false
	welcomePanel.ZIndex = 10
	welcomePanel.Parent = screenGui
	local welcomeCorner = Instance.new("UICorner")
	welcomeCorner.CornerRadius = UDim.new(0, 16)
	welcomeCorner.Parent = welcomePanel
	shade(welcomePanel)
	outline(welcomePanel, 4)
	local welcomeHeader = Instance.new("Frame")
	welcomeHeader.Name = "Header"
	welcomeHeader.Size = UDim2.fromScale(1, 0.22)
	welcomeHeader.BackgroundColor3 = color(Theme.HeaderGreen)
	welcomeHeader.BorderSizePixel = 0
	welcomeHeader.ZIndex = 11
	welcomeHeader.Parent = welcomePanel
	shade(welcomeHeader)
	local welcomeTitle = label(welcomePanel, "Title", UDim2.fromScale(0.5, 0.11), UDim2.fromScale(0.9, 0.18), 30)
	welcomeTitle.Text = "WELCOME BACK!"
	welcomeTitle.ZIndex = 12
	local welcomeLabel = label(welcomePanel, "Earnings", UDim2.fromScale(0.5, 0.49), UDim2.fromScale(0.9, 0.46), 17)
	welcomeLabel.Text = ""
	welcomeLabel.ZIndex = 12
	local welcomeClaimButton = Instance.new("TextButton")
	welcomeClaimButton.Name = "ClaimButton"
	welcomeClaimButton.AnchorPoint = Vector2.new(0.5, 0)
	welcomeClaimButton.Position = UDim2.fromScale(0.5, 0.76)
	welcomeClaimButton.Size = UDim2.fromScale(0.5, 0.18)
	welcomeClaimButton.BackgroundColor3 = color(Theme.ShopGreen)
	welcomeClaimButton.Font = Enum.Font.FredokaOne
	welcomeClaimButton.Text = "CLAIM"
	welcomeClaimButton.TextColor3 = color(Theme.White)
	welcomeClaimButton.TextSize = 28
	fitText(welcomeClaimButton, 28)
	welcomeClaimButton.ZIndex = 12
	welcomeClaimButton.Parent = welcomePanel
	local claimCorner = Instance.new("UICorner")
	claimCorner.CornerRadius = UDim.new(0, 12)
	claimCorner.Parent = welcomeClaimButton
	shade(welcomeClaimButton)
	outline(welcomeClaimButton, 4)
	juiceButton(welcomeClaimButton)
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
		oddsLabel = oddsLabel,
		revealLabel = revealLabel,
		revealTierLabel = revealTierLabel,
		revealTierStroke = revealTierStroke,
		popups = popups,
		popupStrokes = popupStrokes,
		revealBackdrop = revealBackdrop,
		revealFlash = revealFlash,
		revealStroke = revealStroke,
		statusLabel = statusLabel,
		rollButton = rollButton,
		forgePanel = forgePanel,
		forgeGreenZone = forgeGreenZone,
		forgeMarker = forgeMarker,
		forgePlanet = forgePlanet,
		forgeHammer = forgeHammer,
		forgeFeedbackLabel = forgeFeedbackLabel,
		forgeTierLabel = forgeTierLabel,
		forgeStrikeButton = forgeStrikeButton,
	}
end

return Hud

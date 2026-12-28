--!strict
-- Code-generated Index (+ shard crafting, agent-board #585) +
-- upgrade-shop + Dark Matter tree + SELL/FUSE panels (#439/#634;
-- chunky genre restyle #525; style pass 1/5 #723): left-rail
-- one-saturated-color-each buttons with icon badges + a red notify
-- dot on SHOP while an upgrade is affordable, centered charcoal
-- modal panels with bright green headers and a red X, an Index
-- grid of rarity-tinted silhouette cards (??? + 1-in-N) with a
-- navy detail pane (tap selects, hover previews the tooltip,
-- #727) + completion progress, "-- SECTION --"
-- dividers, green primary / pink secondary / greyed inert rows.
-- No GUI instances are authored in Studio. Data comes from PanelMath;
-- wiring (remotes, state) lives in HudController.client.luau. Buying
-- sends the track name only — the server decides cost and level.
-- Cells/rows are created once and reused: StateSync pushes arrive
-- every economy tick, so render only updates text/color/visibility.

local TweenService = game:GetService("TweenService")

local PanelMath = require(script.Parent:WaitForChild("PanelMath"))
local Theme = require(script.Parent:WaitForChild("Theme"))

export type PanelRefs = {
	screenGui: ScreenGui,
	indexPanel: Frame,
	upgradePanel: Frame,
	dmPanel: Frame,
	dmHeader: TextLabel,
	completionLabel: TextLabel,
	progressFill: Frame,
	indexList: ScrollingFrame,
	upgradeList: ScrollingFrame,
	indexCells: { TextButton },
	indexDetail: TextLabel,
	craftButton: TextButton,
	mutationLabel: TextLabel,
	upgradeButtons: { TextButton },
	dmList: ScrollingFrame,
	dmButtons: { TextButton },
	sellFusePanel: Frame,
	sellFuseList: ScrollingFrame,
	sellFuseInstruction: TextLabel,
	sellFuseAction: TextButton,
	sellFuseButtons: { TextButton },
	shopNotifyDot: Frame,
}

local Panels = {}

local function color(rgb: Theme.Rgb): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

local function outline(parent: Instance, thickness: number, rgb: Theme.Rgb?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color(rgb or Theme.Outline)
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

-- Fit text to its own box (#727, same rule as Hud #604): wrap +
-- scale down (never above the design size) so panel text stays
-- inside its frame at narrow aspects instead of clipping.
local function fitText(textObject: TextLabel | TextButton, designSize: number)
	local maxSize, minSize = Theme.fittedTextSizeRange(designSize)
	textObject.TextWrapped = true
	textObject.TextScaled = true
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = maxSize
	constraint.MinTextSize = minSize
	constraint.Parent = textObject
end

local function makeLabel(parent: Instance, name: string, textSize: number): TextLabel
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = name
	textLabel.BackgroundTransparency = 1
	textLabel.Font = Enum.Font.FredokaOne
	textLabel.TextColor3 = color(Theme.White)
	textLabel.TextSize = textSize
	textLabel.TextStrokeTransparency = 0
	fitText(textLabel, textSize)
	outline(textLabel, 2)
	textLabel.Parent = parent
	return textLabel
end

-- Button hover/press juice (#725): UIScale tweens to the Theme
-- motion scales, restored on leave/release.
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

-- Panel open/close pop (#725): open scales up with a Back ease,
-- close shrinks then hides. Intended state lives in the PanelOpen
-- attribute (Visible lags during the close tween) and a generation
-- counter stops a stale close from hiding a reopened panel.
local function isPanelOpen(panel: Frame): boolean
	return panel:GetAttribute("PanelOpen") == true
end

local function setPanelVisible(panel: Frame, visible: boolean)
	local generation = ((panel:GetAttribute("PanelGeneration") or 0) :: number) + 1
	panel:SetAttribute("PanelGeneration", generation)
	panel:SetAttribute("PanelOpen", visible)
	local scale = panel:FindFirstChildOfClass("UIScale")
	if visible then
		panel.Visible = true
		if scale ~= nil then
			scale.Scale = Theme.PanelPopFromScale
			TweenService:Create(
				scale,
				TweenInfo.new(Theme.PanelOpenSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = 1 }
			):Play()
		end
	elseif scale ~= nil and panel.Visible then
		local tween = TweenService:Create(
			scale,
			TweenInfo.new(Theme.PanelCloseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Scale = Theme.PanelPopFromScale }
		)
		tween.Completed:Connect(function()
			if panel:GetAttribute("PanelGeneration") == generation then
				panel.Visible = false
			end
		end)
		tween:Play()
	else
		panel.Visible = false
	end
end

-- Left-rail chunky toggle (#525; #723): one saturated color each,
-- white icon badge (drawn shapes, #726; no copied art) above a
-- bold outlined label, red notify dot top-right (hidden unless a
-- render turns it on -- SHOP while an upgrade is affordable).
local function makeToggle(
	parent: Instance,
	name: string,
	text: string,
	icon: string,
	y: number,
	fill: Theme.Rgb
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AnchorPoint = Vector2.new(0.5, 0)
	button.Position = UDim2.fromScale(0.048, y)
	button.Size = UDim2.fromScale(0.08, 0.11)
	button.BackgroundColor3 = color(fill)
	button.Font = Enum.Font.FredokaOne
	button.Text = text
	button.TextColor3 = color(Theme.White)
	button.TextSize = 20
	button.TextWrapped = true
	button.TextYAlignment = Enum.TextYAlignment.Bottom
	fitText(button, 20)
	button.AutoButtonColor = true
	button.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = button
	shade(button)
	outline(button, 4)
	local badge = Instance.new("Frame")
	badge.Name = "IconBadge"
	badge.AnchorPoint = Vector2.new(0.5, 0)
	badge.Position = UDim2.fromScale(0.5, 0.07)
	badge.Size = UDim2.fromScale(0.44, 0.42)
	badge.BackgroundColor3 = color(Theme.White)
	badge.BorderSizePixel = 0
	badge.ZIndex = 2
	badge.Parent = button
	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0, 8)
	badgeCorner.Parent = badge
	shade(badge)
	outline(badge, 2)
	-- Drawn icon (#726): shape frames from Theme.iconShapes, in
	-- the toggle colour / gold / white / outline -- no letter
	-- glyph, no copied art.
	for _, shape in ipairs(Theme.iconShapes(icon)) do
		local piece = Instance.new("Frame")
		piece.Name = "IconShape"
		piece.Position = UDim2.fromScale(shape.x, shape.y)
		piece.Size = UDim2.fromScale(shape.w, shape.h)
		piece.BackgroundColor3 = color(
			if shape.fill == "accent"
				then Theme.Gold
				elseif shape.fill == "white" then Theme.White
				elseif shape.fill == "dark" then Theme.Outline
				else fill
		)
		piece.BorderSizePixel = 0
		piece.ZIndex = 3
		if shape.kind == "diamond" then
			piece.Rotation = 45
		end
		piece.Parent = badge
		local pieceCorner = Instance.new("UICorner")
		pieceCorner.CornerRadius = if shape.kind == "circle" then UDim.new(0.5, 0) else UDim.new(0, 3)
		pieceCorner.Parent = piece
	end
	local dot = Instance.new("Frame")
	dot.Name = "NotifyDot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.96, 0.04)
	dot.Size = UDim2.fromOffset(16, 16)
	dot.BackgroundColor3 = color(Theme.CloseRed)
	dot.BorderSizePixel = 0
	dot.Visible = false
	dot.ZIndex = 4
	dot.Parent = button
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(0.5, 0)
	dotCorner.Parent = dot
	shade(dot)
	outline(dot, 2)
	juiceButton(button)
	return button
end

-- "-- SECTION --" divider row for a list panel (#723).
local function makeDivider(parent: Instance, text: string)
	local divider = makeLabel(parent, "SectionDivider", 16)
	divider.Size = UDim2.new(1, -8, 0, 24)
	divider.LayoutOrder = 0
	divider.Text = Theme.sectionDivider(text)
	divider.TextColor3 = color(Theme.Gold)
	divider.ZIndex = 10
end

-- Centered modal with a colored header strip and red X close (#525).
local function makePanel(parent: Instance, name: string, title: string, header: Theme.Rgb): (Frame, ScrollingFrame)
	local panel = Instance.new("Frame")
	panel.Name = name
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.62, 0.8)
	panel.BackgroundColor3 = color(Theme.PanelBody)
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.ZIndex = 8
	panel.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = panel
	shade(panel)
	outline(panel, 4)
	local panelScale = Instance.new("UIScale")
	panelScale.Parent = panel

	local headerFrame = Instance.new("Frame")
	headerFrame.Name = "Header"
	headerFrame.Size = UDim2.fromScale(1, 0.11)
	headerFrame.BackgroundColor3 = color(header)
	headerFrame.BorderSizePixel = 0
	headerFrame.ZIndex = 9
	headerFrame.Parent = panel
	shade(headerFrame)
	local titleLabel = makeLabel(panel, "Title", 30)
	titleLabel.AnchorPoint = Vector2.new(0.5, 0)
	titleLabel.Position = UDim2.fromScale(0.5, 0.015)
	titleLabel.Size = UDim2.fromScale(0.8, 0.09)
	titleLabel.Text = title
	titleLabel.ZIndex = 10

	local close = Instance.new("TextButton")
	close.Name = "CloseButton"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.fromScale(0.985, 0.015)
	close.Size = UDim2.fromScale(0.07, 0.085)
	close.BackgroundColor3 = color(Theme.CloseRed)
	close.Font = Enum.Font.FredokaOne
	close.Text = "X"
	close.TextColor3 = color(Theme.White)
	close.TextSize = 26
	fitText(close, 26)
	close.ZIndex = 10
	close.Parent = panel
	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 10)
	closeCorner.Parent = close
	shade(close)
	outline(close, 4)
	juiceButton(close)
	close.Activated:Connect(function()
		setPanelVisible(panel, false)
	end)

	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.AnchorPoint = Vector2.new(0.5, 0)
	list.Position = UDim2.fromScale(0.5, 0.13)
	list.Size = UDim2.fromScale(0.94, 0.84)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.CanvasSize = UDim2.fromScale(0, 0)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.ZIndex = 9
	list.Parent = panel
	return panel, list
end

-- SELL/FUSE panel mode (#634), set by the rail toggles in build and
-- read by renderSellFuse below. Mode switches re-render rows/action
-- synchronously (#666) via these forwards, assigned where the render
-- state lives below, so the displayed action always matches the
-- operation a click dispatches instead of waiting for a StateSync.
local sellFuseMode: "Sell" | "Fuse" = "Sell"
local sellFuseRefs: PanelRefs? = nil
local clearSellFuseConfirm: () -> () = function() end
local renderSellFuseOnModeSwitch: ((PanelRefs) -> ())? = nil

function Panels.build(playerGui: PlayerGui): PanelRefs
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "StarforgePanels"
	screenGui.ResetOnSpawn = false

	local indexPanel, indexList = makePanel(screenGui, "IndexPanel", "INDEX", Theme.HeaderGreen)
	local upgradePanel, upgradeList = makePanel(screenGui, "UpgradePanel", "SHOP", Theme.HeaderGreen)
	local dmPanel, dmList = makePanel(screenGui, "DmTreePanel", "DARK MATTER", Theme.HeaderGreen)
	local sellFusePanel, sellFuseList = makePanel(screenGui, "SellFusePanel", "SELL / FUSE", Theme.HeaderGreen)

	-- Index grid (#525): 4 columns of silhouette cells; the list sits
	-- below completion/progress and above the detail pane.
	indexList.Position = UDim2.fromScale(0.5, 0.24)
	indexList.Size = UDim2.fromScale(0.94, 0.46)
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.new(0.235, 0, 0, 74)
	grid.CellPadding = UDim2.fromOffset(8, 8)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = indexList
	local dmLayout = Instance.new("UIListLayout")
	dmLayout.Padding = UDim.new(0, 6)
	dmLayout.SortOrder = Enum.SortOrder.LayoutOrder
	dmLayout.Parent = dmList
	-- Balance + unspent-multiplier headline above the DM rows (#584).
	dmList.Position = UDim2.fromScale(0.5, 0.19)
	dmList.Size = UDim2.fromScale(0.94, 0.78)
	local dmHeader = makeLabel(dmPanel, "DmHeader", 16)
	dmHeader.AnchorPoint = Vector2.new(0.5, 0)
	dmHeader.Position = UDim2.fromScale(0.5, 0.115)
	dmHeader.Size = UDim2.fromScale(0.94, 0.07)
	dmHeader.Text = "Dark Matter: -"
	dmHeader.TextWrapped = true
	dmHeader.ZIndex = 10
	-- SELL/FUSE panel (#634): instruction band, owned-body list, and
	-- the action/confirm button, all inside the panel frame. The
	-- SELL and FUSE rail toggles open it in the matching mode.
	sellFuseList.Position = UDim2.fromScale(0.5, 0.24)
	sellFuseList.Size = UDim2.fromScale(0.94, 0.52)
	local sellFuseLayout = Instance.new("UIListLayout")
	sellFuseLayout.Padding = UDim.new(0, 6)
	sellFuseLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sellFuseLayout.Parent = sellFuseList
	local sellFuseInstruction = makeLabel(sellFusePanel, "Instruction", 16)
	sellFuseInstruction.AnchorPoint = Vector2.new(0.5, 0)
	sellFuseInstruction.Position = UDim2.fromScale(0.5, 0.115)
	sellFuseInstruction.Size = UDim2.fromScale(0.94, 0.11)
	sellFuseInstruction.Text = "Tap an owned body"
	sellFuseInstruction.TextWrapped = true
	sellFuseInstruction.ZIndex = 10
	local sellFuseAction = Instance.new("TextButton")
	sellFuseAction.Name = "SellFuseAction"
	sellFuseAction.AnchorPoint = Vector2.new(0.5, 0)
	sellFuseAction.Position = UDim2.fromScale(0.5, 0.795)
	sellFuseAction.Size = UDim2.fromScale(0.8, 0.09)
	sellFuseAction.BackgroundColor3 = color(Theme.DisabledGrey)
	sellFuseAction.Font = Enum.Font.FredokaOne
	sellFuseAction.Text = "SELL"
	sellFuseAction.TextColor3 = color(Theme.White)
	sellFuseAction.TextSize = 16
	sellFuseAction.TextWrapped = true
	fitText(sellFuseAction, 16)
	sellFuseAction.Active = false
	sellFuseAction.AutoButtonColor = false
	sellFuseAction.ZIndex = 10
	sellFuseAction.Parent = sellFusePanel
	local sellFuseCorner = Instance.new("UICorner")
	sellFuseCorner.CornerRadius = UDim.new(0, 12)
	sellFuseCorner.Parent = sellFuseAction
	shade(sellFuseAction)
	outline(sellFuseAction, 4)
	juiceButton(sellFuseAction)
	local upgradeLayout = Instance.new("UIListLayout")
	upgradeLayout.Padding = UDim.new(0, 6)
	upgradeLayout.SortOrder = Enum.SortOrder.LayoutOrder
	upgradeLayout.Parent = upgradeList
	makeDivider(upgradeList, "Upgrades")
	makeDivider(dmList, "Dark Matter")
	makeDivider(sellFuseList, "Owned Bodies")

	-- Completion headline + progress bar above the Index grid.
	local completionLabel = makeLabel(indexPanel, "Completion", 18)
	completionLabel.AnchorPoint = Vector2.new(0.5, 0)
	completionLabel.Position = UDim2.fromScale(0.5, 0.12)
	completionLabel.Size = UDim2.fromScale(0.9, 0.05)
	completionLabel.Text = "Index: -"
	completionLabel.ZIndex = 10
	local progressBack = Instance.new("Frame")
	progressBack.Name = "ProgressBack"
	progressBack.AnchorPoint = Vector2.new(0.5, 0)
	progressBack.Position = UDim2.fromScale(0.5, 0.175)
	progressBack.Size = UDim2.fromScale(0.9, 0.035)
	progressBack.BackgroundColor3 = color(Theme.CounterDark)
	progressBack.BorderSizePixel = 0
	progressBack.ZIndex = 9
	progressBack.Parent = indexPanel
	local progressCorner = Instance.new("UICorner")
	progressCorner.CornerRadius = UDim.new(0.5, 0)
	progressCorner.Parent = progressBack
	shade(progressBack)
	outline(progressBack, 2)
	local progressFill = Instance.new("Frame")
	progressFill.Name = "ProgressFill"
	progressFill.Size = UDim2.fromScale(0, 1)
	progressFill.BackgroundColor3 = color(Theme.ShopGreen)
	progressFill.BorderSizePixel = 0
	progressFill.ZIndex = 10
	progressFill.Parent = progressBack
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.5, 0)
	fillCorner.Parent = progressFill
	shade(progressFill)

	-- Detail pane under the grid: tapped cell's 1-in-N / odds / income.
	local indexDetail = makeLabel(indexPanel, "Detail", 17)
	indexDetail.AnchorPoint = Vector2.new(0.5, 0)
	indexDetail.Position = UDim2.fromScale(0.5, 0.71)
	indexDetail.Size = UDim2.fromScale(0.94, 0.08)
	indexDetail.Text = "Tap a body for details"
	indexDetail.TextWrapped = true
	indexDetail.ZIndex = 10
	-- Dark navy tooltip-style detail pane (#723); renderIndex tints
	-- its text with the selected body's rarity color.
	indexDetail.BackgroundColor3 = color(Theme.TooltipNavy)
	indexDetail.BackgroundTransparency = 0.05
	local detailCorner = Instance.new("UICorner")
	detailCorner.CornerRadius = UDim.new(0, 10)
	detailCorner.Parent = indexDetail
	-- Gradient shading like every other card/panel (#807); makeLabel
	-- already gave the pane its text outline, so no second stroke.
	shade(indexDetail)
	-- Shard-craft button for the tapped Index cell (#585): two-click
	-- confirm like the DM tree; inert until a craftable missing body
	-- is selected and affordable. Wiring in renderIndex below.
	local craftButton = Instance.new("TextButton")
	craftButton.Name = "CraftButton"
	craftButton.AnchorPoint = Vector2.new(0.5, 0)
	craftButton.Position = UDim2.fromScale(0.5, 0.795)
	craftButton.Size = UDim2.fromScale(0.66, 0.07)
	craftButton.BackgroundColor3 = color(Theme.DisabledGrey)
	craftButton.Font = Enum.Font.FredokaOne
	craftButton.Text = "CRAFT: tap a missing Epic+ body"
	craftButton.TextColor3 = color(Theme.White)
	craftButton.TextSize = 16
	craftButton.TextWrapped = true
	fitText(craftButton, 16)
	craftButton.Active = false
	craftButton.AutoButtonColor = false
	craftButton.ZIndex = 10
	craftButton.Parent = indexPanel
	local craftCorner = Instance.new("UICorner")
	craftCorner.CornerRadius = UDim.new(0, 12)
	craftCorner.Parent = craftButton
	shade(craftButton)
	outline(craftButton, 4)
	juiceButton(craftButton)

	local mutationLabel = makeLabel(indexPanel, "Mutations", 14)
	mutationLabel.AnchorPoint = Vector2.new(0.5, 0)
	mutationLabel.Position = UDim2.fromScale(0.5, 0.885)
	mutationLabel.Size = UDim2.fromScale(0.94, 0.1)
	mutationLabel.Text = ""
	mutationLabel.TextWrapped = true
	mutationLabel.ZIndex = 10

	local shopToggle = makeToggle(screenGui, "UpgradeToggle", "SHOP", "shop", 0.26, Theme.ShopGreen)
	local indexToggle = makeToggle(screenGui, "IndexToggle", "INDEX", "index", 0.39, Theme.IndexBlue)
	local dmToggle = makeToggle(screenGui, "DmTreeToggle", "DM TREE", "dm", 0.52, Theme.HeaderPurple)
	local sellToggle = makeToggle(screenGui, "SellToggle", "SELL", "sell", 0.65, Theme.RailOrange)
	local fuseToggle = makeToggle(screenGui, "FuseToggle", "FUSE", "fuse", 0.78, Theme.RailPink)
	local shopNotifyDot = shopToggle:FindFirstChild("NotifyDot") :: Frame
	local function togglePanel(panel: Frame, others: { Frame })
		local opening = not isPanelOpen(panel)
		setPanelVisible(panel, opening)
		if opening then
			for _, other in ipairs(others) do
				setPanelVisible(other, false)
			end
		end
	end
	indexToggle.Activated:Connect(function()
		togglePanel(indexPanel, { upgradePanel, dmPanel, sellFusePanel })
	end)
	shopToggle.Activated:Connect(function()
		togglePanel(upgradePanel, { indexPanel, dmPanel, sellFusePanel })
	end)
	dmToggle.Activated:Connect(function()
		togglePanel(dmPanel, { indexPanel, upgradePanel, sellFusePanel })
	end)
	local function openSellFuse(mode: "Sell" | "Fuse")
		local wasVisible = isPanelOpen(sellFusePanel) and sellFuseMode == mode
		local modeChanged = sellFuseMode ~= mode
		sellFuseMode = mode
		setPanelVisible(sellFusePanel, not wasVisible)
		if not wasVisible then
			setPanelVisible(indexPanel, false)
			setPanelVisible(upgradePanel, false)
			setPanelVisible(dmPanel, false)
			if modeChanged then
				-- An armed confirm belongs to the other mode: drop
				-- it, then re-render rows/action now (#666) rather
				-- than on the next StateSync.
				clearSellFuseConfirm()
				local refs = sellFuseRefs
				local renderOnSwitch = renderSellFuseOnModeSwitch
				if refs ~= nil and renderOnSwitch ~= nil then
					renderOnSwitch(refs)
				else
					-- No state rendered yet: still show this mode's
					-- instruction/action, inert until data arrives.
					sellFuseInstruction.Text = if mode == "Sell"
						then "SELL: tap an owned body to see its Stardust value. Rare+ or mutated bodies ask to confirm."
						else "FUSE: tap 3 owned bodies of the same tier to preview the next-tier result. Highest mutation carries."
					sellFuseAction.Text = if mode == "Sell"
						then "SELL: tap an owned body"
						else "FUSE: tap 3 same-tier bodies (0/3)"
					sellFuseAction.Active = false
					sellFuseAction.AutoButtonColor = false
					sellFuseAction.BackgroundColor3 = color(Theme.DisabledGrey)
				end
			end
		end
	end
	sellToggle.Activated:Connect(function()
		openSellFuse("Sell")
	end)
	fuseToggle.Activated:Connect(function()
		openSellFuse("Fuse")
	end)

	screenGui.Parent = playerGui
	return {
		screenGui = screenGui,
		indexPanel = indexPanel,
		upgradePanel = upgradePanel,
		dmPanel = dmPanel,
		dmHeader = dmHeader,
		completionLabel = completionLabel,
		progressFill = progressFill,
		indexList = indexList,
		upgradeList = upgradeList,
		indexCells = {},
		indexDetail = indexDetail,
		craftButton = craftButton,
		mutationLabel = mutationLabel,
		upgradeButtons = {},
		dmList = dmList,
		dmButtons = {},
		sellFusePanel = sellFusePanel,
		sellFuseList = sellFuseList,
		sellFuseInstruction = sellFuseInstruction,
		sellFuseAction = sellFuseAction,
		sellFuseButtons = {},
		shopNotifyDot = shopNotifyDot,
	}
end

-- Last rendered Index data, for cell-tap detail without re-rendering.
-- Tier order mirrors Config.RarityTiers for rarity card tints.
local TIER_INDEX: { [string]: number } = {
	Common = 0,
	Uncommon = 1,
	Rare = 2,
	Epic = 3,
	Legendary = 4,
	Mythic = 5,
	Cosmic = 6,
	Singularity = 7,
	EventHorizon = 8,
}
local lastEntries: { PanelMath.IndexEntry } = {}
local lastFormat: (number) -> string = function(value: number): string
	return tostring(value)
end
local selectedCell = 0
-- Hover tooltip preview (#727, reference 12:22): hovering an Index
-- cell previews its detail in the navy pane without selecting it
-- (craft still acts on the tapped cell only); leaving restores
-- the selected cell's detail. Touch keeps tap-to-select.
local hoverCell = 0
local lastTierColors: { [string]: Color3 } = {}
-- Body armed for craft confirm (first click), crafted on second
-- click (#585), mirroring pendingDmNode below.
local pendingCraftBodyId: string? = nil
local lastCraftEnabled = false
local lastOnCraft: (string) -> () = function(_bodyId: string) end

local function detailText(entry: PanelMath.IndexEntry): string
	local oneIn = Theme.oneIn(entry.displayOddsPercent)
	-- True odds (#649 base, #619 range): base (no luck/pity) ->
	-- effective (no strike bonus) -> perfect strike (+5 luck);
	-- in-between strikes scale between the effective ends. The
	-- base -> effective -> perfect-strike panel is Studio-only
	-- since #633, so this detail line is where players see base.
	local oddsText = if oneIn ~= nil
		then string.format(
			"1 in %s (base %.4f%%, effective %.4f%%, perfect strike %.4f%%)",
			lastFormat(math.floor(oneIn + 0.5)),
			entry.displayBaseOddsPercent,
			entry.displayOddsPercent,
			entry.displayMaxBonusOddsPercent
		)
		else string.format(
			"base %.4f%%, effective %.4f%% (perfect strike %.4f%%)",
			entry.displayBaseOddsPercent,
			entry.displayOddsPercent,
			entry.displayMaxBonusOddsPercent
		)
	local craftText = ""
	if entry.craftCost ~= nil then
		craftText = string.format(
			" - craft %s Shards%s",
			lastFormat(entry.craftCost),
			if entry.craftAffordable then "" else " (not enough)"
		)
	end
	if entry.discovered then
		return string.format(
			"%s (%s) - %s - %s/s - best %s - rolled %d%s",
			entry.displayName,
			entry.tierDisplayName,
			oddsText,
			lastFormat(entry.incomePerSecond),
			entry.bestMutation or "None",
			entry.timesRolled,
			craftText
		)
	end
	return string.format("??? (%s) - %s - undiscovered%s", entry.tierDisplayName, oddsText, craftText)
end

-- Refresh the craft button from the selected cell (#585). Armed
-- state survives StateSync re-renders only while the same body
-- stays selected, unowned, and affordable.
local function refreshCraftButton(refs: PanelRefs)
	local button = refs.craftButton
	local entry = if selectedCell >= 1 then lastEntries[selectedCell] else nil
	if entry == nil or entry.craftCost == nil or not entry.craftAffordable then
		pendingCraftBodyId = nil
	end
	if entry == nil then
		button.Text = "CRAFT: tap a missing Epic+ body"
	elseif entry.owned then
		button.Text = "OWNED"
	elseif entry.craftCost == nil then
		button.Text = string.format("NOT CRAFTABLE (%s)", entry.tierDisplayName)
	elseif not entry.craftAffordable then
		button.Text = string.format(
			"CRAFT %s (%s) - %s Shards (not enough)",
			entry.displayName,
			entry.tierDisplayName,
			lastFormat(entry.craftCost)
		)
	elseif pendingCraftBodyId == entry.bodyId then
		button.Text = PanelMath.craftConfirmText(entry) or "CRAFT"
	else
		button.Text = string.format(
			"CRAFT %s (%s) - %s Shards",
			entry.displayName,
			entry.tierDisplayName,
			lastFormat(entry.craftCost)
		)
	end
	local active = lastCraftEnabled and entry ~= nil and entry.craftAffordable
	button.Active = active
	button.AutoButtonColor = active
	button.BackgroundColor3 = if entry ~= nil
			and pendingCraftBodyId == entry.bodyId
			and active
		then color(Theme.CloseRed)
		elseif active then color(Theme.buttonFill("secondary"))
		else color(Theme.DisabledGrey)
	button:SetAttribute("CraftBodyId", if entry ~= nil then entry.bodyId else nil)
	local confirmText = if entry ~= nil and entry.craftAffordable then PanelMath.craftConfirmText(entry) else nil
	button:SetAttribute("CraftArmedText", confirmText)
	if button:GetAttribute("CraftBound") ~= true then
		button:SetAttribute("CraftBound", true)
		button.Activated:Connect(function()
			local bodyId = button:GetAttribute("CraftBodyId")
			if typeof(bodyId) == "string" and button.Active then
				if pendingCraftBodyId == bodyId then
					pendingCraftBodyId = nil
					lastOnCraft(bodyId)
				else
					-- Arm only with the exact cost already on screen
					-- (same rule as the DM confirm, #599).
					local armedText = button:GetAttribute("CraftArmedText")
					if typeof(armedText) == "string" then
						pendingCraftBodyId = bodyId
						button.BackgroundColor3 = color(Theme.CloseRed)
						button.Text = armedText
					end
				end
			end
		end)
	end
end

local function showDetail(refs: PanelRefs, entry: PanelMath.IndexEntry)
	refs.indexDetail.Text = detailText(entry)
	refs.indexDetail.TextColor3 = lastTierColors[entry.tier] or color(Theme.White)
end

local function restoreDetail(refs: PanelRefs)
	local entry = if selectedCell >= 1 then lastEntries[selectedCell] else nil
	if entry ~= nil then
		showDetail(refs, entry)
	else
		refs.indexDetail.Text = "Tap a body for details"
		refs.indexDetail.TextColor3 = color(Theme.White)
	end
end

local function indexCell(refs: PanelRefs, index: number): TextButton
	local cell = refs.indexCells[index]
	if cell == nil then
		cell = Instance.new("TextButton")
		cell.Name = "Body" .. index
		cell.BackgroundColor3 = color(Theme.CounterDark)
		cell.Font = Enum.Font.FredokaOne
		cell.TextColor3 = color(Theme.White)
		cell.TextSize = 15
		cell.TextWrapped = true
		fitText(cell, 15)
		cell.LayoutOrder = index
		cell.ZIndex = 10
		cell.Parent = refs.indexList
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = cell
		shade(cell)
		outline(cell, 4)
		refs.indexCells[index] = cell
		cell.Activated:Connect(function()
			selectedCell = index
			local entry = lastEntries[index]
			if entry ~= nil then
				if pendingCraftBodyId ~= entry.bodyId then
					pendingCraftBodyId = nil
				end
				showDetail(refs, entry)
			end
			refreshCraftButton(refs)
		end)
		cell.MouseEnter:Connect(function()
			hoverCell = index
			local entry = lastEntries[index]
			if entry ~= nil then
				showDetail(refs, entry)
			end
		end)
		cell.MouseLeave:Connect(function()
			if hoverCell == index then
				hoverCell = 0
				restoreDetail(refs)
			end
		end)
	end
	return cell
end

-- Render the Index grid from PanelMath entries. Undiscovered bodies
-- are silhouette cells: "???" + tier + 1-in-N, rarity-colored outline
-- (DESIGN section 7); discovered cells show the name. The detail pane
-- and completion progress update from the same entries.
function Panels.renderIndex(
	refs: PanelRefs,
	entries: { PanelMath.IndexEntry },
	completion: { discovered: number, total: number, percent: number, milestonesReached: number },
	mutations: { PanelMath.MutationEntry },
	tierColors: { [string]: Color3 },
	formatNumber: (number) -> string,
	craftEnabled: boolean,
	onCraft: (string) -> ()
)
	lastEntries = entries
	lastTierColors = tierColors
	lastFormat = formatNumber
	lastCraftEnabled = craftEnabled
	lastOnCraft = onCraft
	refs.completionLabel.Text = string.format(
		"Index %d/%d (%.1f%%)  milestones %d",
		completion.discovered,
		completion.total,
		completion.percent,
		completion.milestonesReached
	)
	refs.progressFill.Size = UDim2.fromScale(math.clamp(completion.percent / 100, 0, 1), 1)
	for index, entry in ipairs(entries) do
		local cell = indexCell(refs, index)
		cell.Visible = true
		cell.BackgroundColor3 = color(Theme.rarityCard(TIER_INDEX[entry.tier] or 0))
		cell.TextColor3 = color(Theme.White)
		-- Thick dark stroke (#805); tier identity is the card fill.
		local stroke = cell:FindFirstChildOfClass("UIStroke")
		if stroke ~= nil then
			stroke.Color = color(Theme.Outline)
		end
		local oneIn = Theme.oneIn(entry.displayOddsPercent)
		local maxOneIn = Theme.oneIn(entry.displayMaxBonusOddsPercent)
		-- Odds range (#619): no-bonus 1-in-N, with the perfect-strike
		-- end after the dash when it differs at display precision.
		local oneInText: string
		if oneIn ~= nil and maxOneIn ~= nil then
			local noBonus = math.floor(oneIn + 0.5)
			local perfect = math.floor(maxOneIn + 0.5)
			oneInText = if noBonus ~= perfect
				then string.format("1 in %s-%s", formatNumber(perfect), formatNumber(noBonus))
				else string.format("1 in %s", formatNumber(noBonus))
		elseif entry.displayOddsPercent ~= entry.displayMaxBonusOddsPercent then
			oneInText = string.format("%.4f-%.4f%%", entry.displayOddsPercent, entry.displayMaxBonusOddsPercent)
		else
			oneInText = string.format("%.4f%%", entry.displayOddsPercent)
		end
		cell.Text = string.format("%s\n%s\n%s", entry.displayName, entry.tierDisplayName, oneInText)
	end
	for index = #entries + 1, #refs.indexCells do
		refs.indexCells[index].Visible = false
	end
	-- A hovered cell keeps its tooltip preview across StateSync
	-- re-renders; otherwise the selected cell's detail shows.
	if hoverCell >= 1 and entries[hoverCell] ~= nil then
		showDetail(refs, entries[hoverCell])
	elseif selectedCell >= 1 and entries[selectedCell] ~= nil then
		showDetail(refs, entries[selectedCell])
	end
	refreshCraftButton(refs)
	local mutationLines = {}
	for _, mutation in ipairs(mutations) do
		table.insert(
			mutationLines,
			string.format(
				"%s %.1f%% x%s%s",
				mutation.displayName,
				mutation.oddsPercent,
				formatNumber(mutation.incomeMultiplier),
				if mutation.discovered then "" else " ???"
			)
		)
	end
	refs.mutationLabel.TextColor3 = color(Theme.mutationAccent("Unstable"))
	refs.mutationLabel.Text = "Mutations: " .. table.concat(mutationLines, "  |  ")
end

local function upgradeButton(refs: PanelRefs, index: number): TextButton
	local button = refs.upgradeButtons[index]
	if button == nil then
		button = Instance.new("TextButton")
		button.Name = "Upgrade" .. index
		button.Size = UDim2.new(1, -8, 0, 52)
		button.BackgroundColor3 = color(Theme.DisabledGrey)
		button.Font = Enum.Font.FredokaOne
		button.TextColor3 = color(Theme.White)
		button.TextSize = 16
		button.TextWrapped = true
		fitText(button, 16)
		button.ZIndex = 10
		button.LayoutOrder = index
		button.Parent = refs.upgradeList
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = button
		shade(button)
		outline(button, 4)
		refs.upgradeButtons[index] = button
	end
	return button
end

-- Render upgrade rows and (re)bind buy clicks. `buyEnabled` is false
-- until the Upgrade remote exists / while a purchase is in flight;
-- unaffordable and maxed rows are inert. The click sends the track
-- name only; the server recomputes cost and level.
function Panels.renderUpgrades(
	refs: PanelRefs,
	rows: { PanelMath.UpgradeRow },
	buyEnabled: boolean,
	formatNumber: (number) -> string,
	onBuy: (PanelMath.TrackName) -> ()
)
	local anyAffordable = false
	for index, row in ipairs(rows) do
		if row.affordable and row.nextCost ~= nil then
			anyAffordable = true
		end
		local button = upgradeButton(refs, index)
		button.Visible = true
		local costLine: string
		if row.nextCost == nil then
			costLine = "MAX"
		elseif row.affordable then
			costLine = string.format("Next: %s Stardust", formatNumber(row.nextCost))
		else
			costLine = string.format("Next: %s Stardust (not enough)", formatNumber(row.nextCost))
		end
		button.Text =
			string.format("%s  Lv %d/%d\n%s\n%s", row.displayName, row.level, row.maxLevel, row.effect, costLine)
		local active = buyEnabled and row.affordable
		button.Active = active
		button.AutoButtonColor = active
		button.BackgroundColor3 = if active then color(Theme.ShopGreen) else color(Theme.DisabledGrey)
		button:SetAttribute("BuyTrack", row.track)
	end
	for index = #rows + 1, #refs.upgradeButtons do
		refs.upgradeButtons[index].Visible = false
	end
	refs.shopNotifyDot.Visible = anyAffordable
	-- One handler per button, connected once: it reads the current
	-- track attribute, so re-renders never stack handlers.
	for _, button in ipairs(refs.upgradeButtons) do
		if button:GetAttribute("BuyBound") ~= true then
			button:SetAttribute("BuyBound", true)
			button.Activated:Connect(function()
				local track = button:GetAttribute("BuyTrack")
				if typeof(track) == "string" and button.Active then
					onBuy(track :: PanelMath.TrackName)
				end
			end)
		end
	end
end

-- Node armed for confirm (first click), bought on second click (#584):
-- spending DM gives up its unspent x1.2-each income multiplier, so the
-- armed row shows the exact multiplier tradeoff before confirming.
local pendingDmNode: string? = nil

local function dmButton(refs: PanelRefs, index: number): TextButton
	local button = refs.dmButtons[index]
	if button == nil then
		button = Instance.new("TextButton")
		button.Name = "DmNode" .. index
		button.Size = UDim2.new(1, -8, 0, 52)
		button.BackgroundColor3 = color(Theme.DisabledGrey)
		button.Font = Enum.Font.FredokaOne
		button.TextColor3 = color(Theme.White)
		button.TextSize = 16
		button.TextWrapped = true
		fitText(button, 16)
		button.ZIndex = 10
		button.LayoutOrder = index
		button.Parent = refs.dmList
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = button
		shade(button)
		outline(button, 4)
		refs.dmButtons[index] = button
	end
	return button
end

-- Render DM tree rows and (re)bind buy clicks. First click on an
-- affordable row arms it (confirm text with the unspent-multiplier
-- tradeoff); second click sends the node name only -- the server
-- recomputes cost and rank. `buyEnabled` is false until the DmTree
-- remote exists / while a purchase is in flight.
function Panels.renderDmTree(
	refs: PanelRefs,
	rows: { PanelMath.DmTreeRow },
	darkMatter: number,
	buyEnabled: boolean,
	onBuy: (PanelMath.DmTreeNodeName) -> ()
)
	local heldMultiplier = if #rows > 0 then rows[1].multiplierBefore else 1
	refs.dmHeader.Text = string.format(
		"Dark Matter: %d (unspent = x%.2f income) - click a node, click again to confirm",
		darkMatter,
		heldMultiplier
	)
	for index, row in ipairs(rows) do
		local button = dmButton(refs, index)
		button.Visible = true
		local armed = pendingDmNode == row.node and row.affordable
		if pendingDmNode == row.node and not row.affordable then
			pendingDmNode = nil
		end
		local costLine: string
		if row.cost == nil then
			costLine = "MAX"
		elseif armed then
			costLine = PanelMath.dmConfirmText(row) or "MAX"
		elseif row.affordable then
			costLine = string.format("Next: %d DM", row.cost)
		else
			costLine = string.format("Next: %d DM (not enough)", row.cost)
		end
		button.Text =
			string.format("%s  Rank %d/%d\n%s\n%s", row.displayName, row.rank, row.maxRank, row.description, costLine)
		local active = buyEnabled and row.affordable
		button.Active = active
		button.AutoButtonColor = active
		button.BackgroundColor3 = if armed
			then color(Theme.CloseRed)
			elseif active then color(Theme.HeaderPurple)
			else color(Theme.DisabledGrey)
		button:SetAttribute("BuyNode", row.node)
		-- Full armed text for the click handler to apply synchronously
		-- on first click (#599); cleared when the row cannot be bought.
		local confirmText = if row.affordable then PanelMath.dmConfirmText(row) else nil
		button:SetAttribute(
			"ArmedText",
			if confirmText ~= nil
				then string.format(
					"%s  Rank %d/%d\n%s\n%s",
					row.displayName,
					row.rank,
					row.maxRank,
					row.description,
					confirmText
				)
				else nil
		)
	end
	for index = #rows + 1, #refs.dmButtons do
		refs.dmButtons[index].Visible = false
	end
	for _, button in ipairs(refs.dmButtons) do
		if button:GetAttribute("BuyBound") ~= true then
			button:SetAttribute("BuyBound", true)
			button.Activated:Connect(function()
				local node = button:GetAttribute("BuyNode")
				if typeof(node) == "string" and button.Active then
					if pendingDmNode == node then
						pendingDmNode = nil
						onBuy(node :: PanelMath.DmTreeNodeName)
					else
						-- Arm only with the tradeoff text already on
						-- screen (#599): apply the render-time armed
						-- text synchronously, never generic CONFIRM
						-- pending the next StateSync, so a fast second
						-- click cannot buy unseen. No armed text, no arm.
						local armedText = button:GetAttribute("ArmedText")
						if typeof(armedText) == "string" then
							pendingDmNode = node
							button.BackgroundColor3 = color(Theme.CloseRed)
							button.Text = armedText
						end
					end
				end
			end)
		end
	end
end

-- SELL/FUSE panel state (#634): selection + armed confirm survive
-- StateSync re-renders only while the same bodies stay owned/valid.
local lastSellFuseRows: { PanelMath.SellFuseRow } = {}
local lastSellFuseState: PanelMath.StateLike? = nil
local lastBodyNames: { [string]: string } = {}
local lastSellEnabled = false
local lastFuseEnabled = false
local lastOnSell: (string) -> () = function(_bodyId: string) end
local lastOnFuse: ({ string }) -> () = function(_bodyIds: { string }) end
local selectedSellBodyId: string? = nil
local selectedFuseBodyIds: { string } = {}
local pendingSellBodyId: string? = nil
local pendingFuseKey: string? = nil
clearSellFuseConfirm = function()
	pendingSellBodyId = nil
	pendingFuseKey = nil
end

local TIER_DISPLAY: { [string]: string } = {
	Common = "Common",
	Uncommon = "Uncommon",
	Rare = "Rare",
	Epic = "Epic",
	Legendary = "Legendary",
	Mythic = "Mythic",
	Cosmic = "Cosmic",
	Singularity = "Singularity",
	EventHorizon = "Event Horizon",
}

local function rowById(bodyId: string?): PanelMath.SellFuseRow?
	if bodyId == nil then
		return nil
	end
	for _, row in ipairs(lastSellFuseRows) do
		if row.bodyId == bodyId then
			return row
		end
	end
	return nil
end

local function fuseKey(bodyIds: { string }): string
	local sorted = table.clone(bodyIds)
	table.sort(sorted)
	return table.concat(sorted, ",")
end

-- Refresh instruction + action button from the current selection.
-- Sell shows the exact value before any click; Rare+/mutated bodies
-- arm a CONFIRM on first click. Fuse shows the exact previewed
-- result (PanelMath.fusePreview, the server's own math) and always
-- arms a CONFIRM before consuming bodies.
local function refreshSellFuse(refs: PanelRefs)
	local button = refs.sellFuseAction
	if sellFuseMode == "Sell" then
		refs.sellFuseInstruction.Text =
			"SELL: tap an owned body to see its Stardust value. Rare+ or mutated bodies ask to confirm."
		local row = rowById(selectedSellBodyId)
		if row == nil then
			selectedSellBodyId = nil
			pendingSellBodyId = nil
			button.Text = if #lastSellFuseRows == 0
				then "No bodies yet - forge some first"
				else "SELL: tap an owned body"
			button.Active = false
			button.AutoButtonColor = false
			button.BackgroundColor3 = color(Theme.DisabledGrey)
			return
		end
		local armed = pendingSellBodyId == row.bodyId
		button.Text = if armed
			then PanelMath.sellConfirmText(row, lastFormat(row.sellValue))
			else string.format("SELL %s for %s Stardust", row.displayName, lastFormat(row.sellValue))
		button.Active = lastSellEnabled
		button.AutoButtonColor = lastSellEnabled
		button.BackgroundColor3 = if armed and lastSellEnabled
			then color(Theme.CloseRed)
			elseif lastSellEnabled then color(Theme.ShopGreen)
			else color(Theme.DisabledGrey)
		return
	end
	refs.sellFuseInstruction.Text =
		"FUSE: tap 3 owned bodies of the same tier to preview the next-tier result. Highest mutation carries."
	-- Drop selections that are no longer owned.
	local owned: { [string]: boolean } = {}
	for _, row in ipairs(lastSellFuseRows) do
		owned[row.bodyId] = true
	end
	local kept: { string } = {}
	for _, bodyId in ipairs(selectedFuseBodyIds) do
		if owned[bodyId] then
			table.insert(kept, bodyId)
		end
	end
	selectedFuseBodyIds = kept
	if pendingFuseKey ~= nil and pendingFuseKey ~= fuseKey(selectedFuseBodyIds) then
		pendingFuseKey = nil
	end
	if #selectedFuseBodyIds < 3 or lastSellFuseState == nil then
		button.Text = string.format("FUSE: tap 3 same-tier bodies (%d/3)", #selectedFuseBodyIds)
		button.Active = false
		button.AutoButtonColor = false
		button.BackgroundColor3 = color(Theme.DisabledGrey)
		return
	end
	local preview = PanelMath.fusePreview(lastSellFuseState :: PanelMath.StateLike, selectedFuseBodyIds)
	if not preview.ok then
		pendingFuseKey = nil
		button.Text = if preview.error == "TopTier"
			then "Singularity and Event Horizon cannot fuse up"
			else "FUSE: pick 3 owned bodies of the same tier"
		button.Active = false
		button.AutoButtonColor = false
		button.BackgroundColor3 = color(Theme.DisabledGrey)
		return
	end
	local resultName = lastBodyNames[preview.resultBodyId or ""] or preview.resultBodyId or "?"
	local resultTier: string = preview.resultTier or "?"
	local previewText = PanelMath.fusePreviewText(
		preview,
		resultName,
		TIER_DISPLAY[resultTier] or resultTier,
		lastFormat
	) or "FUSE"
	local armed = pendingFuseKey == fuseKey(selectedFuseBodyIds)
	button.Text = if armed then "CONFIRM: " .. previewText .. " (click again)" else previewText .. " - click to confirm"
	button.Active = lastFuseEnabled
	button.AutoButtonColor = lastFuseEnabled
	button.BackgroundColor3 = if armed and lastFuseEnabled
		then color(Theme.CloseRed)
		elseif lastFuseEnabled then color(Theme.buttonFill("secondary"))
		else color(Theme.DisabledGrey)
end

local renderSellFuseRows: (refs: PanelRefs) -> ()

local function sellFuseButton(refs: PanelRefs, index: number): TextButton
	local existingButton = refs.sellFuseButtons[index]
	if existingButton ~= nil then
		return existingButton
	end
	do
		local button = Instance.new("TextButton")
		button.Name = "OwnedBody" .. index
		button.Size = UDim2.new(1, -8, 0, 44)
		button.BackgroundColor3 = color(Theme.DisabledGrey)
		button.Font = Enum.Font.FredokaOne
		button.TextColor3 = color(Theme.White)
		button.TextSize = 15
		button.TextWrapped = true
		fitText(button, 15)
		button.ZIndex = 10
		button.LayoutOrder = index
		button.Parent = refs.sellFuseList
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = button
		shade(button)
		outline(button, 4)
		refs.sellFuseButtons[index] = button
		button.Activated:Connect(function()
			local bodyId = button:GetAttribute("BodyId")
			if typeof(bodyId) ~= "string" then
				return
			end
			if sellFuseMode == "Sell" then
				if selectedSellBodyId ~= bodyId then
					pendingSellBodyId = nil
				end
				selectedSellBodyId = bodyId
			else
				pendingFuseKey = nil
				local existing = table.find(selectedFuseBodyIds, bodyId)
				if existing ~= nil then
					table.remove(selectedFuseBodyIds, existing)
				else
					local row = rowById(bodyId)
					local first = rowById(selectedFuseBodyIds[1])
					if row ~= nil and first ~= nil and row.tier ~= first.tier then
						-- Mixed tiers can never fuse: restart the
						-- selection at the tapped body (the server
						-- still rejects mixed selections itself).
						selectedFuseBodyIds = { bodyId }
					elseif #selectedFuseBodyIds < 3 then
						table.insert(selectedFuseBodyIds, bodyId)
					end
				end
			end
			renderSellFuseRows(refs)
		end)
		return button
	end
end

-- Re-render only the row buttons + action from the last render's
-- data (selection taps do not wait for the next StateSync).
renderSellFuseRows = function(refs: PanelRefs)
	for index, row in ipairs(lastSellFuseRows) do
		local button = sellFuseButton(refs, index)
		button.Visible = true
		local selected = if sellFuseMode == "Sell"
			then selectedSellBodyId == row.bodyId
			else table.find(selectedFuseBodyIds, row.bodyId) ~= nil
		local mutationText = if row.mutation ~= "None" then ", " .. row.mutation else ""
		local orbitText = if row.slotted then " [orbit]" else ""
		button.Text = if sellFuseMode == "Sell"
			then string.format(
				"%s%s (%s%s)%s - sell %s Stardust",
				if selected then "> " else "",
				row.displayName,
				row.tierDisplayName,
				mutationText,
				orbitText,
				lastFormat(row.sellValue)
			)
			else string.format(
				"%s%s (%s%s)%s - %s/s",
				if selected then "[x] " else "[ ] ",
				row.displayName,
				row.tierDisplayName,
				mutationText,
				orbitText,
				lastFormat(row.incomePerSecond)
			)
		button.BackgroundColor3 = if selected
			then color(if sellFuseMode == "Sell" then Theme.ShopGreen else Theme.buttonFill("secondary"))
			else color(Theme.DisabledGrey)
		button:SetAttribute("BodyId", row.bodyId)
	end
	for index = #lastSellFuseRows + 1, #refs.sellFuseButtons do
		refs.sellFuseButtons[index].Visible = false
	end
	refreshSellFuse(refs)
end
Panels.renderSellFuseRows = renderSellFuseRows
renderSellFuseOnModeSwitch = renderSellFuseRows

-- Render the SELL/FUSE panel from PanelMath rows (#634). Clicks send
-- body ids only; the server recomputes value/result and checks
-- ownership/tier/forge state. `sellEnabled`/`fuseEnabled` are false
-- until the remotes exist / while a request is in flight.
function Panels.renderSellFuse(
	refs: PanelRefs,
	rows: { PanelMath.SellFuseRow },
	state: PanelMath.StateLike,
	bodyNames: { [string]: string },
	formatNumber: (number) -> string,
	sellEnabled: boolean,
	fuseEnabled: boolean,
	onSell: (string) -> (),
	onFuse: ({ string }) -> ()
)
	lastSellFuseRows = rows
	lastSellFuseState = state
	lastBodyNames = bodyNames
	lastFormat = formatNumber
	lastSellEnabled = sellEnabled
	lastFuseEnabled = fuseEnabled
	lastOnSell = onSell
	lastOnFuse = onFuse
	sellFuseRefs = refs
	local action = refs.sellFuseAction
	if action:GetAttribute("SellFuseBound") ~= true then
		action:SetAttribute("SellFuseBound", true)
		action.Activated:Connect(function()
			if not action.Active then
				return
			end
			if sellFuseMode == "Sell" then
				local row = rowById(selectedSellBodyId)
				if row == nil then
					return
				end
				if row.needsConfirm and pendingSellBodyId ~= row.bodyId then
					pendingSellBodyId = row.bodyId
					refreshSellFuse(refs)
					return
				end
				pendingSellBodyId = nil
				selectedSellBodyId = nil
				lastOnSell(row.bodyId)
			else
				if #selectedFuseBodyIds ~= 3 then
					return
				end
				if pendingFuseKey ~= fuseKey(selectedFuseBodyIds) then
					pendingFuseKey = fuseKey(selectedFuseBodyIds)
					refreshSellFuse(refs)
					return
				end
				pendingFuseKey = nil
				local bodyIds = table.clone(selectedFuseBodyIds)
				selectedFuseBodyIds = {}
				lastOnFuse(bodyIds)
			end
		end)
	end
	renderSellFuseRows(refs)
end

return Panels

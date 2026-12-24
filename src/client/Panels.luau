--!strict
-- Code-generated Index + upgrade-shop panels (agent-board #439): toggle
-- buttons, a collection panel (completion headline + progress bar, body
-- rows, mutation rows) and an upgrade panel (one buy button per track).
-- No GUI instances are authored in Studio. Data comes from PanelMath;
-- wiring (remotes, state) lives in HudController.client.luau. Buying
-- sends the track name only — the server decides cost and level.
-- Rows are created once and reused: StateSync pushes arrive every
-- economy tick, so render only updates text/color/visibility.

local PanelMath = require(script.Parent:WaitForChild("PanelMath"))

export type PanelRefs = {
	screenGui: ScreenGui,
	indexPanel: Frame,
	upgradePanel: Frame,
	completionLabel: TextLabel,
	progressFill: Frame,
	indexList: ScrollingFrame,
	upgradeList: ScrollingFrame,
	indexRows: { TextLabel },
	mutationRows: { TextLabel },
	upgradeButtons: { TextButton },
}

local Panels = {}

local function makeLabel(parent: Instance, name: string, textSize: number): TextLabel
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = name
	textLabel.BackgroundTransparency = 1
	textLabel.Font = Enum.Font.GothamBold
	textLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	textLabel.TextSize = textSize
	textLabel.TextStrokeTransparency = 0.6
	textLabel.Parent = parent
	return textLabel
end

local function makeToggle(parent: Instance, name: string, text: string, y: number): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AnchorPoint = Vector2.new(0.5, 0)
	button.Position = UDim2.fromScale(0.92, y)
	button.Size = UDim2.fromScale(0.14, 0.05)
	button.BackgroundColor3 = Color3.fromRGB(50, 45, 110)
	button.Font = Enum.Font.GothamBold
	button.Text = text
	button.TextColor3 = Color3.fromRGB(255, 255, 255)
	button.TextSize = 16
	button.AutoButtonColor = true
	button.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = button
	return button
end

local function makePanel(parent: Instance, name: string, title: string): (Frame, ScrollingFrame)
	local panel = Instance.new("Frame")
	panel.Name = name
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Position = UDim2.fromScale(0.99, 0.14)
	panel.Size = UDim2.fromScale(0.34, 0.72)
	panel.BackgroundColor3 = Color3.fromRGB(18, 16, 38)
	panel.BackgroundTransparency = 0.15
	panel.Visible = false
	panel.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = panel

	local titleLabel = makeLabel(panel, "Title", 20)
	titleLabel.AnchorPoint = Vector2.new(0.5, 0)
	titleLabel.Position = UDim2.fromScale(0.5, 0.01)
	titleLabel.Size = UDim2.fromScale(0.9, 0.06)
	titleLabel.Text = title

	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.AnchorPoint = Vector2.new(0.5, 0)
	list.Position = UDim2.fromScale(0.5, 0.16)
	list.Size = UDim2.fromScale(0.94, 0.82)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.CanvasSize = UDim2.fromScale(0, 0)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	return panel, list
end

function Panels.build(playerGui: PlayerGui): PanelRefs
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "StarforgePanels"
	screenGui.ResetOnSpawn = false

	local indexPanel, indexList = makePanel(screenGui, "IndexPanel", "Index")
	local upgradePanel, upgradeList = makePanel(screenGui, "UpgradePanel", "Upgrades")

	-- Completion headline + progress bar above the Index list.
	local completionLabel = makeLabel(indexPanel, "Completion", 15)
	completionLabel.AnchorPoint = Vector2.new(0.5, 0)
	completionLabel.Position = UDim2.fromScale(0.5, 0.07)
	completionLabel.Size = UDim2.fromScale(0.9, 0.04)
	completionLabel.Text = "Index: -"
	local progressBack = Instance.new("Frame")
	progressBack.Name = "ProgressBack"
	progressBack.AnchorPoint = Vector2.new(0.5, 0)
	progressBack.Position = UDim2.fromScale(0.5, 0.115)
	progressBack.Size = UDim2.fromScale(0.9, 0.025)
	progressBack.BackgroundColor3 = Color3.fromRGB(60, 55, 100)
	progressBack.BorderSizePixel = 0
	progressBack.Parent = indexPanel
	local progressFill = Instance.new("Frame")
	progressFill.Name = "ProgressFill"
	progressFill.Size = UDim2.fromScale(0, 1)
	progressFill.BackgroundColor3 = Color3.fromRGB(120, 220, 160)
	progressFill.BorderSizePixel = 0
	progressFill.Parent = progressBack

	local indexToggle = makeToggle(screenGui, "IndexToggle", "INDEX", 0.02)
	local upgradeToggle = makeToggle(screenGui, "UpgradeToggle", "UPGRADES", 0.08)
	indexToggle.Activated:Connect(function()
		indexPanel.Visible = not indexPanel.Visible
		if indexPanel.Visible then
			upgradePanel.Visible = false
		end
	end)
	upgradeToggle.Activated:Connect(function()
		upgradePanel.Visible = not upgradePanel.Visible
		if upgradePanel.Visible then
			indexPanel.Visible = false
		end
	end)

	screenGui.Parent = playerGui
	return {
		screenGui = screenGui,
		indexPanel = indexPanel,
		upgradePanel = upgradePanel,
		completionLabel = completionLabel,
		progressFill = progressFill,
		indexList = indexList,
		upgradeList = upgradeList,
		indexRows = {},
		mutationRows = {},
		upgradeButtons = {},
	}
end

local function indexRow(refs: PanelRefs, index: number): TextLabel
	local row = refs.indexRows[index]
	if row == nil then
		row = makeLabel(refs.indexList, "Body" .. index, 13)
		row.Size = UDim2.new(1, -8, 0, 34)
		row.Font = Enum.Font.Code
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextYAlignment = Enum.TextYAlignment.Top
		row.LayoutOrder = index
		refs.indexRows[index] = row
	end
	return row
end

local function mutationRow(refs: PanelRefs, index: number, offset: number): TextLabel
	local row = refs.mutationRows[index]
	if row == nil then
		row = makeLabel(refs.indexList, "Mutation" .. index, 13)
		row.Size = UDim2.new(1, -8, 0, 20)
		row.Font = Enum.Font.Code
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.LayoutOrder = offset + index
		refs.mutationRows[index] = row
	end
	return row
end

-- Render the Index from PanelMath entries. Undiscovered bodies show
-- "???" with tier + current effective odds only (DESIGN section 7);
-- discovered rows add income, best mutation, and times rolled.
function Panels.renderIndex(
	refs: PanelRefs,
	entries: { PanelMath.IndexEntry },
	completion: { discovered: number, total: number, percent: number, milestonesReached: number },
	mutations: { PanelMath.MutationEntry },
	tierColors: { [string]: Color3 },
	formatNumber: (number) -> string
)
	refs.completionLabel.Text = string.format(
		"Index %d/%d (%.1f%%)  milestones %d",
		completion.discovered,
		completion.total,
		completion.percent,
		completion.milestonesReached
	)
	refs.progressFill.Size = UDim2.fromScale(math.clamp(completion.percent / 100, 0, 1), 1)
	for index, entry in ipairs(entries) do
		local row = indexRow(refs, index)
		row.Visible = true
		row.TextColor3 = tierColors[entry.tier] or Color3.new(1, 1, 1)
		if entry.discovered then
			row.Text = string.format(
				"%s (%s)\n%s/s  best %s  rolled %d  odds %.4f%%",
				entry.displayName,
				entry.tierDisplayName,
				formatNumber(entry.incomePerSecond),
				entry.bestMutation or "None",
				entry.timesRolled,
				entry.oddsPercent
			)
		else
			row.Text = string.format("??? (%s)\nodds %.4f%%", entry.tierDisplayName, entry.oddsPercent)
		end
	end
	for index = #entries + 1, #refs.indexRows do
		refs.indexRows[index].Visible = false
	end
	for index, mutation in ipairs(mutations) do
		local row = mutationRow(refs, index, #entries)
		row.Visible = true
		row.Text = string.format(
			"Mutation: %s  %.1f%%  income x%s",
			mutation.displayName,
			mutation.oddsPercent,
			formatNumber(mutation.incomeMultiplier)
		)
	end
	for index = #mutations + 1, #refs.mutationRows do
		refs.mutationRows[index].Visible = false
	end
end

local function upgradeButton(refs: PanelRefs, index: number): TextButton
	local button = refs.upgradeButtons[index]
	if button == nil then
		button = Instance.new("TextButton")
		button.Name = "Upgrade" .. index
		button.Size = UDim2.new(1, -8, 0, 52)
		button.BackgroundColor3 = Color3.fromRGB(50, 45, 110)
		button.Font = Enum.Font.GothamBold
		button.TextColor3 = Color3.fromRGB(255, 255, 255)
		button.TextSize = 14
		button.LayoutOrder = index
		button.Parent = refs.upgradeList
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = button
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
	for index, row in ipairs(rows) do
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
		button.Text = string.format(
			"%s  Lv %d/%d\n%s\n%s",
			row.displayName,
			row.level,
			row.maxLevel,
			row.effect,
			costLine
		)
		local active = buyEnabled and row.affordable
		button.Active = active
		button.AutoButtonColor = active
		button.BackgroundColor3 = if active
			then Color3.fromRGB(45, 120, 80)
			else Color3.fromRGB(50, 45, 110)
		button:SetAttribute("BuyTrack", row.track)
	end
	for index = #rows + 1, #refs.upgradeButtons do
		refs.upgradeButtons[index].Visible = false
	end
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

return Panels

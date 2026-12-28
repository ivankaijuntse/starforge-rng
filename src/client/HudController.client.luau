--!strict
-- HUD controller + roll UI wiring (T11, agent-board #417; moved to
-- StarterPlayerScripts in the #431 fix round). StarterPlayerScripts
-- LocalScripts run once and are not replaced on respawn, unlike
-- StarterGui scripts, so this wiring stays connected to the HUD for
-- the whole session.
-- All UI is code-generated (Hud.luau, Panels.luau for the Index +
-- upgrade shop, agent-board #439). The client sends intent only (roll,
-- or an upgrade track name); the server decides rarity, currency, cost,
-- and ownership (T2 contract). Remotes are bound when they appear and
-- buttons stay disabled with a status line until then — odds/Index
-- display works from state alone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))
local Hud = require(script.Parent:WaitForChild("Hud"))
local HudMath = require(script.Parent:WaitForChild("HudMath"))
local Panels = require(script.Parent:WaitForChild("Panels"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local PanelMath = require(script.Parent:WaitForChild("PanelMath"))
local Odds = require(ReplicatedStorage:WaitForChild("Odds"))
local ForgeMath = require(ReplicatedStorage:WaitForChild("ForgeMath"))
local RarityData = require(ReplicatedStorage:WaitForChild("RarityData"))

type PlayerState = Types.PlayerState

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

-- This controller runs once (StarterPlayerScripts persists across
-- respawn) and the HUD ScreenGui has ResetOnSpawn = false, so the same
-- wired HUD survives every respawn. Destroy any stale copy first so
-- exactly one HUD exists.
for _, child in playerGui:GetChildren() do
	if (child.Name == "StarforgeHud" or child.Name == "StarforgePanels") and child:IsA("ScreenGui") then
		child:Destroy()
	end
end

-- Odds panel is a Studio-only dev window (#633): audit found it
-- was visible to every player with no gate, so gate it here.
local hud = Hud.build(playerGui, HudMath.oddsPanelVisible(RunService:IsStudio()))
local panels = Panels.build(playerGui)
-- Floating gain popups (#725): round-robin over Hud's fixed pool;
-- each rises + fades, generation-guarded so reuse never gets
-- hidden by the previous popup's timer. Server numbers only.
local popupIndex = 0
local popupGenerations: { [number]: number } = {}
local function spawnPopup(text: string, popupColor: Color3, yScale: number?)
	local profile = HudMath.popupProfile()
	popupIndex = popupIndex % #hud.popups + 1
	local index = popupIndex
	local popup = hud.popups[index]
	popupGenerations[index] = (popupGenerations[index] or 0) + 1
	local generation = popupGenerations[index]
	local startY = yScale or 0.58
	popup.Text = text
	popup.TextColor3 = popupColor
	popup.Position = UDim2.fromScale(0.42 + (index % 3) * 0.08, startY)
	popup.TextTransparency = 0
	popup.TextStrokeTransparency = 0
	-- Restore the outline with the text (#746): UIStroke.Transparency
	-- does not follow TextTransparency, so it fades separately below.
	local popupStroke = hud.popupStrokes[index]
	popupStroke.Transparency = 0
	popup.Visible = true
	TweenService:Create(popup, TweenInfo.new(profile.seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.42 + (index % 3) * 0.08, startY - profile.riseScale),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	TweenService:Create(
		popupStroke,
		TweenInfo.new(profile.seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	):Play()
	task.delay(profile.seconds, function()
		if popupGenerations[index] == generation then
			popup.Visible = false
		end
	end)
end

local latestRevision = -1
local currentState: PlayerState? = nil
local rollRemote: RemoteFunction? = nil
local upgradeRemote: RemoteFunction? = nil
local dmTreeRemote: RemoteFunction? = nil
local craftRemote: RemoteFunction? = nil
local sellRemote: RemoteFunction? = nil
local fuseRemote: RemoteFunction? = nil
local rolling = false
local buying = false
local revealTween: Tween? = nil
local revealFadeTween: Tween? = nil
local revealTierFadeTween: Tween? = nil
local revealTierStrokeFadeTween: Tween? = nil
local revealFlashTween: Tween? = nil
local revealStrokeTween: Tween? = nil
local revealGeneration = 0
-- Session info (#526): server-computed friend boost + offline quote,
-- display only. The Welcome Back modal shows once per join even
-- though every StateSync push repeats the session fields.
local currentFriendBoostPercent = 0
local welcomeShown = false

-- Rarity identity colors come from RarityData accentColor (#498), the
-- same source the orbit renderer/Index use, so a tier is one color
-- everywhere instead of a second hand-kept HUD palette.
local TIER_COLORS: { [string]: Color3 } = {}
for _, visual in ipairs(RarityData.TierVisuals) do
	TIER_COLORS[visual.tier] = Color3.fromRGB(visual.accentColor.r, visual.accentColor.g, visual.accentColor.b)
end

-- Popup/forge colours come from the one Theme palette (#727).
local function themeColor(rgb: Theme.Rgb): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

-- Assigned below; renderState passes it to the upgrade panel buttons.
local buyUpgrade: (PanelMath.TrackName) -> ()
local buyDmNode: (PanelMath.DmTreeNodeName) -> ()
local craftBody: (string) -> ()
local sellBody: (string) -> ()
local fuseBodies: ({ string }) -> ()

-- Body display names for the fuse preview result (#634), which may
-- be a body the player does not own yet.
local BODY_NAMES: { [string]: string } = {}
for _, body in ipairs(Config.Bodies) do
	BODY_NAMES[body.id] = body.name
end

local function renderState(state: PlayerState)
	currentState = state
	-- Bottom-left counters (#525): currency, income/shards/DM, luck.
	-- Income estimate includes the server-counted friend boost (#526).
	hud.stardustLabel.Text = string.format("Stardust: %s", HudMath.formatNumber(state.stardust))
	hud.statsLabel.Text = string.format(
		"+%s/sec  Shards %s  DM %s",
		HudMath.formatNumber(HudMath.incomePerSecond(state, Config, currentFriendBoostPercent)),
		HudMath.formatNumber(state.shards),
		HudMath.formatNumber(state.darkMatter)
	)
	-- Pity is invisible (#497): no counters anywhere in the HUD. The
	-- mechanic still runs server-side and still feeds effective odds
	-- below; only its display is gone. Luck stays visible.
	local epicHardPity = HudMath.epicHardPityRolls(state, Config)
	hud.luckLabel.Text = string.format(
		"Luck: %d pts  Rolls: %s",
		HudMath.luckPoints(state, Config),
		HudMath.formatNumber(state.lifetime.rolls)
	)
	-- Odds for the Studio-only dev panel (#633) and the player-facing
	-- Index come from the shared Odds module (the same math
	-- the server rolls with); each column's displayPercent sums to
	-- exactly 100.0000. The timing strike adds a conditional
	-- 0..+5 one-roll luck bonus (#619), so the true effective odds
	-- are a range: no-bonus effective -> perfect-strike effective,
	-- with in-between strikes scaling between them. Both ends are
	-- disclosed; neither is presented as the single true odds.
	local baseOdds = Odds.effectiveOdds(0, { sinceEpic = 0, sinceLegendary = 0 })
	local strikeOdds = Odds.strikeOddsRange(HudMath.luckPoints(state, Config), state.pity, {
		epicHardPityRolls = epicHardPity,
	})
	local effectiveOdds = strikeOdds.noBonus
	local lines = { "Odds: base -> effective -> perfect strike" }
	for index, odds in ipairs(effectiveOdds) do
		local line = string.format(
			"%s %.4f%% -> %.4f%% -> %.4f%%",
			Config.RarityTiers[index].displayName,
			baseOdds[index].displayPercent,
			odds.displayPercent,
			strikeOdds.maxBonus[index].displayPercent
		)
		table.insert(lines, line)
	end
	table.insert(
		lines,
		string.format(
			"(effective = no strike bonus; perfect strike = +%d luck, in-between strikes scale between)",
			strikeOdds.maxBonusPoints
		)
	)
	local mutations = {}
	for _, mutation in ipairs(Config.Mutations) do
		if mutation.id ~= "None" then
			table.insert(mutations, string.format("%s %.1f%%", mutation.name, mutation.oddsPercent))
		end
	end
	table.insert(lines, "Mutations: " .. table.concat(mutations, ", "))
	table.insert(lines, "(excl. temporary Supernova luck)")
	hud.oddsLabel.Text = table.concat(lines, "\n")
	-- Index + upgrade shop (#439): display from the same state/odds.
	-- Per-body odds split the tier's exact percent evenly: true base
	-- (no luck/pity, #649 -- the Index detail is the player-facing
	-- base disclosure now the odds panel is Studio-only) and the
	-- effective percent at both ends of the strike-bonus range (#619).
	local tierPercents: { [string]: number } = {}
	local maxBonusTierPercents: { [string]: number } = {}
	local baseTierPercents: { [string]: number } = {}
	for index, odds in ipairs(effectiveOdds) do
		tierPercents[odds.tier] = odds.percent
		maxBonusTierPercents[odds.tier] = strikeOdds.maxBonus[index].percent
		baseTierPercents[odds.tier] = baseOdds[index].percent
	end
	Panels.renderIndex(
		panels,
		PanelMath.indexEntries(state, Config, tierPercents, maxBonusTierPercents, baseTierPercents),
		PanelMath.indexCompletion(state, Config),
		PanelMath.mutationEntries(state, Config),
		TIER_COLORS,
		HudMath.formatNumber,
		craftRemote ~= nil and not buying,
		craftBody
	)
	Panels.renderUpgrades(
		panels,
		PanelMath.upgradeRows(state, Config),
		upgradeRemote ~= nil and not buying,
		HudMath.formatNumber,
		buyUpgrade
	)
	Panels.renderDmTree(
		panels,
		PanelMath.dmTreeRows(state, Config),
		state.darkMatter,
		dmTreeRemote ~= nil and not buying,
		buyDmNode
	)
	-- SELL/FUSE panel (#634): owned bodies with exact sell values /
	-- fuse preview from the shared SellFuse math; clicks send ids.
	Panels.renderSellFuse(
		panels,
		PanelMath.sellFuseRows(state, Config),
		state,
		BODY_NAMES,
		HudMath.formatNumber,
		sellRemote ~= nil and not buying,
		fuseRemote ~= nil and not buying,
		sellBody,
		fuseBodies
	)
end

-- Buy one upgrade level: send the track name only; the server computes
-- cost/level and returns fresh state (or an error code to surface).
buyUpgrade = function(track: PanelMath.TrackName)
	if buying or upgradeRemote == nil then
		return
	end
	buying = true
	if currentState ~= nil then
		renderState(currentState)
	end
	local remote = upgradeRemote :: RemoteFunction
	local ok, response = pcall(function(): any
		return remote:InvokeServer({ track = track })
	end)
	buying = false
	if ok and typeof(response) == "table" then
		if typeof(response.state) == "table" then
			renderState(response.state :: PlayerState)
		elseif currentState ~= nil then
			renderState(currentState)
		end
		if response.ok then
			hud.statusLabel.Text = string.format(
				"Upgraded %s to Lv %s (-%s Stardust)",
				tostring(response.track or track),
				tostring(response.newLevel or "?"),
				HudMath.formatNumber(if typeof(response.costPaid) == "number" then response.costPaid else 0)
			)
		else
			hud.statusLabel.Text = "Upgrade failed: " .. tostring(response.error or "unknown")
		end
	else
		if currentState ~= nil then
			renderState(currentState)
		end
		hud.statusLabel.Text = "Upgrade failed: no response from server"
	end
end

-- Buy one DM tree rank (agent-board #584): the panel already ran its
-- two-click confirm showing the unspent-multiplier tradeoff; send the
-- node name only, the server computes cost/rank and returns state.
buyDmNode = function(node: PanelMath.DmTreeNodeName)
	if buying or dmTreeRemote == nil then
		return
	end
	buying = true
	if currentState ~= nil then
		renderState(currentState)
	end
	local remote = dmTreeRemote :: RemoteFunction
	local ok, response = pcall(function(): any
		return remote:InvokeServer({ node = node })
	end)
	buying = false
	if ok and typeof(response) == "table" then
		if typeof(response.state) == "table" then
			renderState(response.state :: PlayerState)
		elseif currentState ~= nil then
			renderState(currentState)
		end
		if response.ok then
			hud.statusLabel.Text = string.format(
				"Bought %s rank %s (-%s DM)",
				tostring(response.node or node),
				tostring(response.newRank or "?"),
				HudMath.formatNumber(if typeof(response.costPaid) == "number" then response.costPaid else 0)
			)
		else
			hud.statusLabel.Text = "DM purchase failed: " .. tostring(response.error or "unknown")
		end
	else
		if currentState ~= nil then
			renderState(currentState)
		end
		hud.statusLabel.Text = "DM purchase failed: no response from server"
	end
end

-- Craft one chosen missing body with Star Shards (agent-board #585):
-- the Index panel already ran its two-click confirm showing the
-- exact cost; send the body id only, the server computes tier/cost
-- and checks ownership/shards, returning fresh state.
craftBody = function(bodyId: string)
	if buying or craftRemote == nil then
		return
	end
	buying = true
	if currentState ~= nil then
		renderState(currentState)
	end
	local remote = craftRemote :: RemoteFunction
	local ok, response = pcall(function(): any
		return remote:InvokeServer({ bodyId = bodyId })
	end)
	buying = false
	if ok and typeof(response) == "table" then
		if typeof(response.state) == "table" then
			renderState(response.state :: PlayerState)
		elseif currentState ~= nil then
			renderState(currentState)
		end
		if response.ok then
			local body = Config.bodyById(bodyId)
			hud.statusLabel.Text = string.format(
				"Crafted %s (-%s Shards)%s",
				if body ~= nil then body.name else bodyId,
				HudMath.formatNumber(if typeof(response.costPaid) == "number" then response.costPaid else 0),
				if response.slotted == true then " - slotted" else ""
			)
		else
			hud.statusLabel.Text = "Craft failed: " .. tostring(response.error or "unknown")
		end
	else
		if currentState ~= nil then
			renderState(currentState)
		end
		hud.statusLabel.Text = "Craft failed: no response from server"
	end
end

-- Sell one owned body (agent-board #634): the SELL panel already
-- showed the exact value (and ran the two-step confirm for Rare+ /
-- mutated bodies); send the body id only, the server recomputes the
-- value and checks ownership/forge state, returning fresh state.
sellBody = function(bodyId: string)
	if buying or sellRemote == nil then
		return
	end
	buying = true
	if currentState ~= nil then
		renderState(currentState)
	end
	local remote = sellRemote :: RemoteFunction
	local ok, response = pcall(function(): any
		return remote:InvokeServer({ bodyId = bodyId })
	end)
	buying = false
	if ok and typeof(response) == "table" then
		if typeof(response.state) == "table" then
			renderState(response.state :: PlayerState)
		elseif currentState ~= nil then
			renderState(currentState)
		end
		if response.ok then
			local body = Config.bodyById(bodyId)
			spawnPopup(
				HudMath.gainPopupText(if typeof(response.value) == "number" then response.value else 0, "Stardust"),
				themeColor(Theme.Gold),
				0.5
			)
			hud.statusLabel.Text = string.format(
				"Sold %s (+%s Stardust)",
				if body ~= nil then body.name else bodyId,
				HudMath.formatNumber(if typeof(response.value) == "number" then response.value else 0)
			)
		else
			hud.statusLabel.Text = "Sell failed: " .. tostring(response.error or "unknown")
		end
	else
		if currentState ~= nil then
			renderState(currentState)
		end
		hud.statusLabel.Text = "Sell failed: no response from server"
	end
end

-- Fuse three same-tier owned bodies into the next tier (#634): the
-- FUSE panel already previewed the exact result and ran its
-- confirm; send the ids only, the server revalidates everything.
fuseBodies = function(bodyIds: { string })
	if buying or fuseRemote == nil then
		return
	end
	buying = true
	if currentState ~= nil then
		renderState(currentState)
	end
	local remote = fuseRemote :: RemoteFunction
	local ok, response = pcall(function(): any
		return remote:InvokeServer({ bodyIds = bodyIds })
	end)
	buying = false
	if ok and typeof(response) == "table" then
		if typeof(response.state) == "table" then
			renderState(response.state :: PlayerState)
		elseif currentState ~= nil then
			renderState(currentState)
		end
		if response.ok then
			local resultId = if typeof(response.resultBodyId) == "string" then response.resultBodyId else ""
			local body = Config.bodyById(resultId)
			local extra = ""
			if typeof(response.salvageStardust) == "number" and response.salvageStardust > 0 then
				extra = string.format(
					" (+%s Stardust, +%s Shards)",
					HudMath.formatNumber(response.salvageStardust),
					HudMath.formatNumber(if typeof(response.shardsGained) == "number" then response.shardsGained else 0)
				)
			elseif response.mutationUpgrade == true then
				extra = " (mutation upgrade)"
			end
			spawnPopup(
				if typeof(response.salvageStardust) == "number" and response.salvageStardust > 0
					then HudMath.gainPopupText(response.salvageStardust, "Stardust")
					else "FUSED!",
				themeColor(Theme.RailPink),
				0.5
			)
			hud.statusLabel.Text = string.format(
				"Fused into %s%s%s",
				if body ~= nil then body.name else resultId,
				extra,
				if response.slotted == true then " - slotted" else ""
			)
		else
			hud.statusLabel.Text = "Fuse failed: " .. tostring(response.error or "unknown")
		end
	else
		if currentState ~= nil then
			renderState(currentState)
		end
		hud.statusLabel.Text = "Fuse failed: no response from server"
	end
end

-- Session info from a StateSync/GetState payload (#526): validate the
-- numbers before display (the server computed them; a malformed
-- payload degrades to solo/no-modal, never to a client-chosen boost).
local function applySession(session: any)
	if typeof(session) ~= "table" then
		return
	end
	local function num(value: any): number
		return if typeof(value) == "number" and value == value and value ~= math.huge then value else 0
	end
	currentFriendBoostPercent = math.max(num(session.friendBoostPercent), 0)
	hud.friendBoostLabel.Text = HudMath.friendBoostText(num(session.friendCount), currentFriendBoostPercent)
	local offlineAmount = num(session.offlineAmount)
	if offlineAmount > 0 and not welcomeShown then
		welcomeShown = true
		hud.welcomeLabel.Text = HudMath.welcomeBackText(
			offlineAmount,
			num(session.offlineCreditedSeconds),
			num(session.offlineElapsedSeconds),
			num(session.offlineCapHours),
			num(session.offlineRateFraction)
		)
		hud.welcomePanel.Visible = true
	end
end

-- Validate the whole payload shape (#586) before rendering any of it:
-- a malformed push is ignored, never partially applied.
local function applySync(sync: any)
	if not Types.isStateSync(sync) then
		return
	end
	local payload = sync :: Types.StateSync
	if payload.revision < latestRevision then
		return
	end
	latestRevision = payload.revision
	applySession(payload.session)
	renderState(payload.state)
end

local function showReveal(outcome: any)
	local body = Config.bodyById(outcome.bodyId)
	local name = if body ~= nil then body.name else tostring(outcome.bodyId)
	local tier = Config.tierByName(outcome.tier)
	local text = string.format("%s (%s)", name, if tier ~= nil then tier.displayName else tostring(outcome.tier))
	if outcome.mutation ~= nil and outcome.mutation ~= "None" then
		text ..= " - " .. tostring(outcome.mutation)
	end
	if outcome.isNewDiscovery then
		text ..= "  NEW!"
	end
	if typeof(outcome.duplicateStardust) == "number" and outcome.duplicateStardust > 0 then
		text ..= string.format("  +%s Stardust", HudMath.formatNumber(outcome.duplicateStardust))
	end
	if typeof(outcome.shardsGained) == "number" and outcome.shardsGained > 0 then
		text ..= string.format("  +%s Shards", HudMath.formatNumber(outcome.shardsGained))
	end
	-- Reveal feel scales with tier (#485): common rolls pop quick and
	-- small, Epic+ rolls pop bigger over a tinted backdrop and hold
	-- longer, then fade instead of staying on screen forever. A new
	-- roll bumps the generation so a stale fade never clears it.
	local tierRank = 1
	for index, tierEntry in ipairs(Config.RarityTiers) do
		if tierEntry.name == outcome.tier then
			tierRank = index
		end
	end
	-- Rare+ reveals show odds (#497): presentation-exaggerated 10x
	-- rarer than the true base tier odds (HudMath.revealOdds; true
	-- odds and pity unchanged, disclosed in NOTES.md).
	local tierEntry = Config.RarityTiers[tierRank]
	if tierEntry ~= nil then
		local revealOdds = HudMath.revealOdds(tierRank, tierEntry.weight / 10_000)
		if revealOdds ~= nil then
			text ..= string.format("  1 in %s", HudMath.formatNumber(math.floor(revealOdds.oneIn + 0.5)))
		end
	end
	local profile = HudMath.revealProfile(tierRank, Config.RevealSeconds)
	revealGeneration += 1
	local generation = revealGeneration
	local tierColor = TIER_COLORS[outcome.tier] or Color3.new(1, 1, 1)
	hud.revealLabel.Text = text
	hud.revealLabel.TextColor3 = tierColor
	hud.revealLabel.TextTransparency = 0
	hud.revealLabel.TextStrokeTransparency = profile.strokeTransparency
	-- Big floating rarity word (#725), tier-coloured, pops with
	-- the reveal line and fades with it below.
	hud.revealTierLabel.Text = string.upper(if tier ~= nil then tier.displayName else tostring(outcome.tier))
	hud.revealTierLabel.TextColor3 = tierColor
	hud.revealTierLabel.TextTransparency = 0
	hud.revealTierLabel.TextStrokeTransparency = profile.strokeTransparency
	-- Restore the rarity-word outline with the text (#746).
	hud.revealTierStroke.Transparency = 0
	hud.revealTierLabel.TextSize = profile.fromSize
	TweenService:Create(
		hud.revealTierLabel,
		TweenInfo.new(profile.seconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ TextSize = profile.toSize + 14 }
	):Play()
	if typeof(outcome.duplicateStardust) == "number" and outcome.duplicateStardust > 0 then
		spawnPopup(HudMath.gainPopupText(outcome.duplicateStardust, "Stardust"), themeColor(Theme.Gold), 0.5)
	end
	if typeof(outcome.shardsGained) == "number" and outcome.shardsGained > 0 then
		spawnPopup(HudMath.gainPopupText(outcome.shardsGained, "Shards"), themeColor(Theme.TitleCyan), 0.54)
	end
	hud.revealBackdrop.BackgroundColor3 = tierColor:Lerp(Color3.new(0, 0, 0), 0.75)
	hud.revealBackdrop.BackgroundTransparency = profile.backdropTransparency
	-- Expanding ring flash (#498), Epic+ only via the profile: starts
	-- small/bright in the tier color and grows while fading out.
	if revealFlashTween ~= nil then
		revealFlashTween:Cancel()
	end
	if revealStrokeTween ~= nil then
		revealStrokeTween:Cancel()
	end
	hud.revealFlash.Size = UDim2.fromOffset(40, 40)
	hud.revealStroke.Color = tierColor
	hud.revealStroke.Transparency = profile.flashTransparency
	local flashTween = TweenService:Create(
		hud.revealFlash,
		TweenInfo.new(profile.seconds + profile.holdSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = UDim2.fromOffset(520, 520) }
	)
	revealFlashTween = flashTween
	flashTween:Play()
	local strokeTween = TweenService:Create(
		hud.revealStroke,
		TweenInfo.new(profile.seconds + profile.holdSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	)
	revealStrokeTween = strokeTween
	strokeTween:Play()
	if revealTween ~= nil then
		revealTween:Cancel()
	end
	if revealFadeTween ~= nil then
		revealFadeTween:Cancel()
	end
	if revealTierFadeTween ~= nil then
		revealTierFadeTween:Cancel()
	end
	if revealTierStrokeFadeTween ~= nil then
		revealTierStrokeFadeTween:Cancel()
	end
	hud.revealLabel.TextSize = profile.fromSize
	local tween = TweenService:Create(
		hud.revealLabel,
		TweenInfo.new(profile.seconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ TextSize = profile.toSize }
	)
	revealTween = tween
	tween:Play()
	task.delay(profile.seconds + profile.holdSeconds, function()
		if generation ~= revealGeneration then
			return
		end
		local fade = TweenService:Create(
			hud.revealLabel,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ TextTransparency = 1, TextStrokeTransparency = 1 }
		)
		revealFadeTween = fade
		fade:Play()
		TweenService:Create(
			hud.revealBackdrop,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		):Play()
		local tierFade = TweenService:Create(
			hud.revealTierLabel,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ TextTransparency = 1, TextStrokeTransparency = 1 }
		)
		revealTierFadeTween = tierFade
		tierFade:Play()
		-- Fade the outline too (#746), else the dark rarity-word
		-- stroke stays on screen after the text is gone.
		local tierStrokeFade = TweenService:Create(
			hud.revealTierStroke,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Transparency = 1 }
		)
		revealTierStrokeFadeTween = tierStrokeFade
		tierStrokeFade:Play()
	end)
end

local function setRollEnabled(enabled: boolean, text: string)
	hud.rollButton.Active = enabled
	hud.rollButton.AutoButtonColor = enabled
	hud.rollButton.Text = text
end

setRollEnabled(false, "FORGE")
renderState(Types.defaultPlayerState())

-- Anvil reveal (#606): one hammer strike per tier from Common to
-- the rolled tier, the planet taking each tier's colour/size/label
-- per strike; the final strike lands the actual body via showReveal
-- (name/rarity/NEW/Rare+ odds unchanged). The grant already happened
-- server-side at strike time -- this is reveal-only and yields for
-- the server-reported animation seconds, during which FORGE stays
-- locked (the server enforces the same lock).
local function playForgeAnimation(outcome: any)
	local finalIndex = 0
	for index, tierEntry in ipairs(Config.RarityTiers) do
		if tierEntry.name == outcome.tier then
			finalIndex = index - 1
		end
	end
	local sequence = ForgeMath.tierSequence(finalIndex)
	local totalSeconds = ForgeMath.animationSeconds(finalIndex)
	if typeof(outcome.animationSeconds) == "number" and outcome.animationSeconds > 0 then
		totalSeconds = outcome.animationSeconds
	end
	local interval = totalSeconds / #sequence
	for _, tierIndex in ipairs(sequence) do
		local visual = RarityData.TierVisuals[tierIndex + 1]
		local tierEntry = Config.RarityTiers[tierIndex + 1]
		hud.forgePlanet.BackgroundColor3 = Color3.fromRGB(visual.color.r, visual.color.g, visual.color.b)
		local diameter = 40 + tierIndex * 9
		-- Tier-up pop (#725): overshoot by the impact profile, then
		-- settle to the tier size inside the strike pause.
		local impact = ForgeMath.impactProfile(tierIndex)
		local popped = diameter * impact.popScale
		hud.forgePlanet.Size = UDim2.fromOffset(popped, popped)
		TweenService:Create(
			hud.forgePlanet,
			TweenInfo.new(math.min(impact.settleSeconds, interval), Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Size = UDim2.fromOffset(diameter, diameter) }
		):Play()
		hud.forgeTierLabel.Text = tierEntry.displayName
		hud.forgeTierLabel.TextColor3 = TIER_COLORS[visual.tier] or Color3.new(1, 1, 1)
		-- Hammer swing + impact: fast down-stroke, then recover.
		local swingSeconds = math.min(0.22, interval * 0.3)
		TweenService:Create(
			hud.forgeHammer,
			TweenInfo.new(swingSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Rotation = 18 }
		):Play()
		task.wait(swingSeconds)
		TweenService:Create(
			hud.forgeHammer,
			TweenInfo.new(math.max(interval - swingSeconds, 0.01), Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Rotation = -35 }
		):Play()
		task.wait(math.max(interval - swingSeconds, 0))
	end
	showReveal(outcome)
	task.wait(0.6)
	hud.forgePanel.Visible = false
end

-- One manual roll (#606): FORGE starts the server-owned timing
-- slider, the player strikes (panel click/tap or space) and the
-- server scores it from its own clock -- the client sends no
-- position or accuracy, only { action = "strike" }. Yields through
-- the slider, the anvil animation, and the remaining lock/cooldown
-- countdown. Caller guarantees not rolling and rollRemote bound.
-- Rolling is manual only (#607): nothing repeats this on a timer;
-- the slider timeout strike is part of the same single roll.
local function requestRoll()
	rolling = true
	setRollEnabled(false, "...")
	local remote = rollRemote :: RemoteFunction
	local cooldown = Config.BaseRollCooldownSeconds
	if currentState ~= nil then
		cooldown = HudMath.cooldownSeconds(currentState, Config)
	end
	local startOk, startResponse = pcall(function(): any
		return remote:InvokeServer({ action = "start" })
	end)
	if not startOk or typeof(startResponse) ~= "table" or not startResponse.ok then
		if startOk and typeof(startResponse) == "table" then
			if typeof(startResponse.state) == "table" then
				renderState(startResponse.state :: PlayerState)
			end
			if typeof(startResponse.cooldownSeconds) == "number" then
				cooldown = startResponse.cooldownSeconds
			end
			hud.statusLabel.Text = "Forge failed: " .. tostring(startResponse.error or "unknown")
		else
			hud.statusLabel.Text = "Forge failed: no response from server"
		end
	else
		-- Slider display from the server-chosen zone; the marker is
		-- animated from the same ForgeMath the server scores with.
		local slider = startResponse.slider
		local zoneCenter = if typeof(slider) == "table" and typeof(slider.zoneCenter) == "number"
			then slider.zoneCenter
			else 0.5
		local zoneHalfWidth = if typeof(slider) == "table" and typeof(slider.zoneHalfWidth) == "number"
			then slider.zoneHalfWidth
			else Config.ForgeGreenZoneHalfWidth
		local windowSeconds = if typeof(slider) == "table" and typeof(slider.windowSeconds) == "number"
			then slider.windowSeconds
			else Config.ForgeSliderWindowSeconds
		-- Server-stamped start in replicated server time (#619): the
		-- displayed marker phases from this stamp, so however long
		-- the start response took to arrive, what the player sees is
		-- the phase the server scores. Nil only against an older
		-- server; then fall back to local receipt time.
		local startedAtServerTime = if typeof(slider) == "table"
				and typeof(slider.startedAtServerTime) == "number"
			then slider.startedAtServerTime
			else nil
		hud.forgeGreenZone.Position = UDim2.fromScale(0.5, 1 - zoneCenter)
		hud.forgeGreenZone.Size = UDim2.fromScale(1, zoneHalfWidth * 2)
		hud.forgeFeedbackLabel.Text = "Click anywhere to hit the green zone!"
		hud.forgeTierLabel.Text = ""
		hud.forgePlanet.BackgroundColor3 = themeColor(Theme.PlanetCommon)
		hud.forgePlanet.Size = UDim2.fromOffset(40, 40)
		hud.forgeHammer.Rotation = -35
		hud.forgePanel.Visible = true
		setRollEnabled(false, "STRIKE!")
		-- Click anywhere to hit (#632): mouse click, tap, or space
		-- anywhere strikes; input the game already processed (HUD
		-- button clicks, chat) never does, so HUD buttons cannot
		-- double-fire. The FORGE click that started this slider
		-- happened before this connection existed.
		local struck = false
		local inputConnection = UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if ForgeMath.shouldStrike(processed, input.UserInputType.Name, input.KeyCode.Name) then
				struck = true
			end
		end)
		local sliderStart = os.clock()
		local function sliderElapsed(): number
			local stamp = startedAtServerTime
			if stamp ~= nil then
				return ForgeMath.elapsedSeconds(workspace:GetServerTimeNow(), stamp)
			end
			return os.clock() - sliderStart
		end
		while not struck and sliderElapsed() < windowSeconds do
			local position = ForgeMath.markerPosition(sliderElapsed())
			hud.forgeMarker.Position = UDim2.fromScale(0.5, 1 - position)
			task.wait()
		end
		inputConnection:Disconnect()
		-- Strike (or window timeout, which the server scores as a
		-- no-bonus MISS): intent only, no position sent. A strike
		-- inside the gate's 0.05s minimum invoke interval after start
		-- returns RateLimited with the slider still pending (#621):
		-- keep the panel up and retry the same intent-only strike
		-- (bounded, HudMath.strikeRetryDelaySeconds) so the roll is
		-- scored/collected here instead of granted unseen by the
		-- timeout backstop. Any other result ends the loop as before.
		-- any: untrusted wire response, shape-checked by the caller.
		local function invokeStrike(): (boolean, any)
			local strikeAttempt = 0
			while true do
				strikeAttempt += 1
				local strikeOk, strikeResponse = pcall(function(): any
					return remote:InvokeServer({ action = "strike" })
				end)
				local retryDelay: number? = nil
				if strikeOk and typeof(strikeResponse) == "table" and not strikeResponse.ok then
					retryDelay = HudMath.strikeRetryDelaySeconds(
						strikeAttempt,
						if typeof(strikeResponse.error) == "string" then strikeResponse.error else nil
					)
				end
				if retryDelay == nil then
					return strikeOk, strikeResponse
				end
				task.wait(retryDelay)
			end
		end
		local ok, response = invokeStrike()
		if ok and typeof(response) == "table" then
			if typeof(response.state) == "table" then
				renderState(response.state :: PlayerState)
			end
			if typeof(response.cooldownSeconds) == "number" then
				cooldown = response.cooldownSeconds
			end
			if response.ok and typeof(response.outcome) == "table" then
				local outcome = response.outcome
				local bonus = if typeof(outcome.luckBonusPoints) == "number" then outcome.luckBonusPoints else 0
				hud.forgeFeedbackLabel.Text = if bonus > 0
					then string.format("%s! +%.1f luck", tostring(outcome.strikeGrade or ""), bonus)
					else string.format("%s - no bonus", tostring(outcome.strikeGrade or "MISS"))
				if bonus > 0 then
					spawnPopup(string.format("+%.1f luck", bonus), themeColor(Theme.PopupGreen), 0.3)
				end
				hud.statusLabel.Text = ""
				-- The lock runs from the strike; the animation plays
				-- inside it, then the countdown below waits out any
				-- remainder.
				local lockDeadline = os.clock() + cooldown
				playForgeAnimation(outcome)
				cooldown = math.max(lockDeadline - os.clock(), 0)
			else
				hud.forgePanel.Visible = false
				hud.statusLabel.Text = "Forge failed: " .. tostring(response.error or "unknown")
			end
		else
			hud.forgePanel.Visible = false
			hud.statusLabel.Text = "Forge failed: no response from server"
		end
	end
	-- Deadline-based countdown: remaining time comes from elapsed
	-- clock time, not fixed decrements, so short cooldowns (the
	-- 0.25s minimum) are honored instead of quantized to ticks.
	local deadline = os.clock() + cooldown
	while true do
		local remaining = HudMath.cooldownRemaining(deadline, os.clock())
		if remaining <= 0 then
			break
		end
		setRollEnabled(false, string.format("%.1fs", remaining))
		task.wait(math.min(0.1, remaining))
	end
	rolling = false
	setRollEnabled(rollRemote ~= nil, "FORGE")
end

hud.rollButton.Activated:Connect(function()
	if rolling or rollRemote == nil then
		return
	end
	task.spawn(function()
		requestRoll()
	end)
end)

-- Bind Roll/GetState/StateSync when the server creates them.
task.spawn(function()
	while true do
		local roll = ReplicatedStorage:FindFirstChild(Remotes.RollName)
		local sync = ReplicatedStorage:FindFirstChild(Remotes.StateSyncName)
		local get = ReplicatedStorage:FindFirstChild(Remotes.GetStateName)
		local ready = roll ~= nil
			and roll:IsA("RemoteFunction")
			and sync ~= nil
			and sync:IsA("RemoteEvent")
			and get ~= nil
			and get:IsA("RemoteFunction")
		if ready then
			rollRemote = roll :: RemoteFunction
			(sync :: RemoteEvent).OnClientEvent:Connect(applySync)
			local ok, response = pcall(function(): any
				return (get :: RemoteFunction):InvokeServer({})
			end)
			if ok then
				applySync(response)
			end
			hud.statusLabel.Text = ""
			setRollEnabled(not rolling, "FORGE")
			return
		end
		task.wait(1)
	end
end)

-- Bind Upgrade separately: its server handler lands independently of
-- Roll/GetState/StateSync, and shop buttons stay inert until it exists.
task.spawn(function()
	while true do
		local upgrade = ReplicatedStorage:FindFirstChild(Remotes.UpgradeName)
		if upgrade ~= nil and upgrade:IsA("RemoteFunction") then
			upgradeRemote = upgrade :: RemoteFunction
			local state = currentState
			if state ~= nil then
				renderState(state)
			end
			return
		end
		task.wait(1)
	end
end)

-- Bind Craft separately, same pattern as Upgrade (#585): the Index
-- craft button stays inert until the server handler exists.
task.spawn(function()
	while true do
		local craft = ReplicatedStorage:FindFirstChild(Remotes.CraftName)
		if craft ~= nil and craft:IsA("RemoteFunction") then
			craftRemote = craft :: RemoteFunction
			local state = currentState
			if state ~= nil then
				renderState(state)
			end
			return
		end
		task.wait(1)
	end
end)

-- Bind DmTree separately, same pattern as Upgrade (#584): DM rows stay
-- inert until the server handler exists.
task.spawn(function()
	while true do
		local dmTree = ReplicatedStorage:FindFirstChild(Remotes.DmTreeName)
		if dmTree ~= nil and dmTree:IsA("RemoteFunction") then
			dmTreeRemote = dmTree :: RemoteFunction
			local state = currentState
			if state ~= nil then
				renderState(state)
			end
			return
		end
		task.wait(1)
	end
end)

-- Bind Sell/Fuse separately, same pattern as Craft (#634): the
-- SELL/FUSE panel buttons stay inert until the handlers exist.
task.spawn(function()
	while true do
		local sell = ReplicatedStorage:FindFirstChild(Remotes.SellName)
		local fuse = ReplicatedStorage:FindFirstChild(Remotes.FuseName)
		if sell ~= nil and sell:IsA("RemoteFunction") and fuse ~= nil and fuse:IsA("RemoteFunction") then
			sellRemote = sell :: RemoteFunction
			fuseRemote = fuse :: RemoteFunction
			local state = currentState
			if state ~= nil then
				renderState(state)
			end
			return
		end
		task.wait(1)
	end
end)

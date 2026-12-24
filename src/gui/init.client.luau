--!strict
-- GUI entry point (StarterGui) + roll UI wiring (T11, agent-board #417).
-- All UI is code-generated (Hud.luau). The client sends roll intent only;
-- the server decides rarity, currency, and ownership (T2 contract).
-- Server handlers for Roll/GetState/StateSync land in later tasks, so
-- remotes are bound when they appear and the button stays disabled with
-- a status line until then — odds/pity display works from state alone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))
local Hud = require(script:WaitForChild("Hud"))
local HudMath = require(script:WaitForChild("HudMath"))
local Odds = require(ReplicatedStorage:WaitForChild("Odds"))

type PlayerState = Types.PlayerState

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

-- ResetOnSpawn is false so the HUD survives respawn, but this StarterGui
-- script re-runs on every spawn. Reuse the existing HUD (its wiring from
-- the first run is still connected) instead of stacking copies.
local existingHud: ScreenGui? = nil
for _, child in playerGui:GetChildren() do
	if child.Name == "StarforgeHud" and child:IsA("ScreenGui") then
		if existingHud == nil then
			existingHud = child :: ScreenGui
		else
			child:Destroy()
		end
	end
end
if existingHud ~= nil then
	existingHud.ResetOnSpawn = false
	return
end

local hud = Hud.build(playerGui)
local latestRevision = -1
local currentState: PlayerState? = nil
local rollRemote: RemoteFunction? = nil
local rolling = false
local revealTween: Tween? = nil

local TIER_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(200, 200, 210),
	Uncommon = Color3.fromRGB(110, 220, 130),
	Rare = Color3.fromRGB(80, 160, 255),
	Epic = Color3.fromRGB(190, 110, 255),
	Legendary = Color3.fromRGB(255, 190, 60),
	Mythic = Color3.fromRGB(255, 90, 160),
	Cosmic = Color3.fromRGB(90, 240, 255),
	Singularity = Color3.fromRGB(160, 140, 255),
	EventHorizon = Color3.fromRGB(255, 255, 255),
}

local function renderState(state: PlayerState)
	currentState = state
	hud.stardustLabel.Text = string.format(
		"Stardust: %s  (+%s/sec)  Shards: %s  Dark Matter: %s",
		HudMath.formatNumber(state.stardust),
		HudMath.formatNumber(HudMath.incomePerSecond(state, Config)),
		HudMath.formatNumber(state.shards),
		HudMath.formatNumber(state.darkMatter)
	)
	local epicHardPity = HudMath.epicHardPityRolls(state, Config)
	hud.pityLabel.Text = string.format(
		"Epic pity: %d/%d   Legendary pity: %d/%d   Luck: %d pts",
		state.pity.sinceEpic,
		epicHardPity,
		state.pity.sinceLegendary,
		Config.LegendaryHardPityRolls,
		HudMath.luckPoints(state, Config)
	)
	-- Disclosed odds come from the shared Odds module (the same math the
	-- server rolls with); displayPercent sums to exactly 100.0000.
	local baseOdds = Odds.effectiveOdds(0, { sinceEpic = 0, sinceLegendary = 0 })
	local effectiveOdds = Odds.effectiveOdds(HudMath.luckPoints(state, Config), state.pity, {
		epicHardPityRolls = epicHardPity,
	})
	local lines = { "Odds (base -> effective)" }
	for index, odds in ipairs(effectiveOdds) do
		local line = string.format(
			"%s %.4f%% -> %.4f%%",
			Config.RarityTiers[index].displayName,
			baseOdds[index].displayPercent,
			odds.displayPercent
		)
		table.insert(lines, line)
	end
	local mutations = {}
	for _, mutation in ipairs(Config.Mutations) do
		if mutation.id ~= "None" then
			table.insert(mutations, string.format("%s %.1f%%", mutation.name, mutation.oddsPercent))
		end
	end
	table.insert(lines, "Mutations: " .. table.concat(mutations, ", "))
	table.insert(lines, "(excl. temporary Supernova luck)")
	hud.oddsLabel.Text = table.concat(lines, "\n")
end

local function applySync(sync: any)
	if typeof(sync) ~= "table" or typeof(sync.state) ~= "table" or typeof(sync.revision) ~= "number" then
		return
	end
	if sync.state.version ~= Types.SchemaVersion or sync.revision < latestRevision then
		return
	end
	latestRevision = sync.revision
	renderState(sync.state :: PlayerState)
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
	hud.revealLabel.Text = text
	hud.revealLabel.TextColor3 = TIER_COLORS[outcome.tier] or Color3.new(1, 1, 1)
	if revealTween ~= nil then
		revealTween:Cancel()
	end
	hud.revealLabel.TextSize = 16
	local tween = TweenService:Create(
		hud.revealLabel,
		TweenInfo.new(Config.RevealSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ TextSize = 34 }
	)
	revealTween = tween
	tween:Play()
end

local function setRollEnabled(enabled: boolean, text: string)
	hud.rollButton.Active = enabled
	hud.rollButton.AutoButtonColor = enabled
	hud.rollButton.Text = text
end

setRollEnabled(false, "ROLL")
renderState(Types.defaultPlayerState())

hud.rollButton.Activated:Connect(function()
	if rolling or rollRemote == nil then
		return
	end
	rolling = true
	setRollEnabled(false, "...")
	local remote = rollRemote :: RemoteFunction
	local ok, response = pcall(function(): any
		return remote:InvokeServer({})
	end)
	local cooldown = Config.BaseRollCooldownSeconds
	if currentState ~= nil then
		cooldown = HudMath.cooldownSeconds(currentState, Config)
	end
	if ok and typeof(response) == "table" then
		if typeof(response.state) == "table" then
			renderState(response.state :: PlayerState)
		end
		if response.ok and typeof(response.outcome) == "table" then
			showReveal(response.outcome)
			hud.statusLabel.Text = ""
		else
			hud.statusLabel.Text = "Roll failed: " .. tostring(response.error or "unknown")
		end
		if typeof(response.cooldownSeconds) == "number" then
			cooldown = response.cooldownSeconds
		end
	else
		hud.statusLabel.Text = "Roll failed: no response from server"
	end
	task.spawn(function()
		local remaining = cooldown
		while remaining > 0 do
			setRollEnabled(false, string.format("%.1fs", remaining))
			task.wait(0.1)
			remaining -= 0.1
		end
		rolling = false
		setRollEnabled(rollRemote ~= nil, "ROLL")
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
			setRollEnabled(not rolling, "ROLL")
			return
		end
		task.wait(1)
	end
end)

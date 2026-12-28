--!strict
-- Version label (agent-board #495): small "v<Config.Version>" text in the
-- bottom-right corner so players and bug reports can name the build.
-- Its own LocalScript + ScreenGui (ResetOnSpawn = false, runs once from
-- StarterPlayerScripts) so it never touches the HUD wiring; the version
-- string comes only from the single Config.Version constant.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Theme = require(script.Parent:WaitForChild("Theme"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

for _, child in playerGui:GetChildren() do
	if child.Name == "StarforgeVersion" and child:IsA("ScreenGui") then
		child:Destroy()
	end
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "StarforgeVersion"
screenGui.ResetOnSpawn = false

local versionLabel = Instance.new("TextLabel")
versionLabel.Name = "VersionLabel"
versionLabel.AnchorPoint = Vector2.new(1, 1)
versionLabel.Position = UDim2.new(1, -8, 1, -8)
versionLabel.Size = UDim2.fromOffset(120, 18)
versionLabel.BackgroundTransparency = 1
versionLabel.Font = Enum.Font.FredokaOne
versionLabel.Text = "v" .. Config.Version
versionLabel.TextColor3 = Color3.fromRGB(Theme.VersionText.r, Theme.VersionText.g, Theme.VersionText.b)
versionLabel.TextSize = 13
versionLabel.TextStrokeTransparency = 0
-- Brainrot final (#807): same chunky dark text outline as HUD labels.
local versionStroke = Instance.new("UIStroke")
versionStroke.Color = Color3.fromRGB(Theme.Outline.r, Theme.Outline.g, Theme.Outline.b)
versionStroke.Thickness = 2
versionStroke.Parent = versionLabel
versionLabel.TextXAlignment = Enum.TextXAlignment.Right
versionLabel.TextYAlignment = Enum.TextYAlignment.Bottom
versionLabel.Parent = screenGui

screenGui.Parent = playerGui

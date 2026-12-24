--!strict
-- GUI entry point (StarterGui). All UI is code-generated; no GUI instances
-- are authored in Studio. The scaffold ships a placeholder HUD label only.

local Players = game:GetService("Players")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "StarforgeHud"
screenGui.ResetOnSpawn = false

local label = Instance.new("TextLabel")
label.Name = "Title"
label.AnchorPoint = Vector2.new(0.5, 0)
label.Position = UDim2.fromScale(0.5, 0.02)
label.Size = UDim2.fromScale(0.6, 0.08)
label.BackgroundTransparency = 1
label.Font = Enum.Font.GothamBold
label.Text = "Starforge RNG"
label.TextColor3 = Color3.fromRGB(255, 255, 255)
label.TextScaled = true
label.Parent = screenGui

screenGui.Parent = playerGui

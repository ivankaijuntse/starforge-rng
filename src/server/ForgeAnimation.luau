--!strict
-- Player-model forge hitting (agent-board #632): when a forge roll
-- starts, the owner's character steps to the anvil at their plot
-- forge, hammer in hand, and after the timing strike hammers the
-- planet on the anvil once per tier (Common first, stopping at the
-- rolled tier) with the lengthened pauses from Config. Everything
-- here is server-driven -- stance, hammer, shoulder/hammer joint
-- tweens, planet colour/size -- so other players see the hitting,
-- not just the owner. Reveal-only: the grant already landed exactly
-- once at strike time in RollCore, and nothing here can lose or
-- duplicate it. Original position/control restore afterwards;
-- death, reset, or disconnect mid-forge cleans the session up
-- without touching the new character or the grant. Playback is
-- bound to the session id begin() returned for that roll (#639):
-- a session that already ended (or a newer roll's session) never
-- plays, so a retained timeout outcome cannot replay and a
-- replacement character is never teleported/frozen by an old roll.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local ForgeMath = require(ReplicatedStorage:WaitForChild("ForgeMath"))
local PlotLayout = require(ReplicatedStorage:WaitForChild("PlotLayout"))
local RarityData = require(ReplicatedStorage:WaitForChild("RarityData"))

type Session = {
	id: number,
	character: Model,
	humanoid: Humanoid,
	center: PlotLayout.PlotCenter,
	originalCFrame: CFrame,
	walkSpeed: number,
	jumpHeight: number,
	jumpPower: number,
	useJumpPower: boolean,
	autoRotate: boolean,
	shoulder: Motor6D?,
	shoulderC0: CFrame?,
	hammer: Model?,
	hammerMotor: Motor6D?,
	hammerMotorC0: CFrame?,
	planet: Part?,
	chunks: { Part },
	sparks: ParticleEmitter?,
	fxTweens: { Tween },
	playing: boolean,
	diedConnection: RBXScriptConnection?,
}

local sessions: { [Player]: Session } = {}
local nextSessionId = 0

local ForgeAnimation = {}

-- The owner's plot model + centre, found by the attributes
-- PlotService stamps (OwnerUserId / CenterX / CenterZ).
local function findPlot(player: Player): (Model?, PlotLayout.PlotCenter?)
	local folder = Workspace:FindFirstChild("StarforgePlots")
	if folder == nil then
		return nil, nil
	end
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("Model") and child:GetAttribute("OwnerUserId") == player.UserId then
			local centerX = child:GetAttribute("CenterX")
			local centerZ = child:GetAttribute("CenterZ")
			if typeof(centerX) == "number" and typeof(centerZ) == "number" then
				return child, { x = centerX, z = centerZ }
			end
			return child, nil
		end
	end
	return nil, nil
end

-- Planet resting on the anvil at a tier: colour/size climb with
-- each strike; tier 0 grey is also the resting/reset state.
local function setPlanet(session: Session, tierIndex: number)
	local planet = session.planet
	if planet == nil or planet.Parent == nil then
		return
	end
	local visual = RarityData.TierVisuals[tierIndex + 1]
	local diameter = ForgeMath.planetDiameterStuds(tierIndex)
	local anvilX, anvilTopY, anvilZ = PlotLayout.forgeAnvilPosition(session.center)
	planet.Size = Vector3.new(diameter, diameter, diameter)
	planet.CFrame = CFrame.new(anvilX, anvilTopY + diameter / 2, anvilZ)
	if visual ~= nil then
		planet.Color = Color3.fromRGB(visual.color.r, visual.color.g, visual.color.b)
		planet.Material = if tierIndex >= 3 then Enum.Material.Neon else Enum.Material.SmoothPlastic
	end
end

local function makeHammerPart(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	return part
end

-- Code-built hammer in the right hand (R15 RightHand, R6 Right Arm):
-- handle + head joined by a WeldConstraint, the handle joined to the
-- hand by a Motor6D whose C0 the swing tweens. Server-created, so it
-- replicates to every player; destroyed with the session.
local function equipHammer(session: Session)
	local hand = session.character:FindFirstChild("RightHand") or session.character:FindFirstChild("Right Arm")
	if hand == nil or not hand:IsA("BasePart") then
		return
	end
	local motorC0 = CFrame.new(0, -0.2, -0.1) * CFrame.Angles(math.rad(-65), 0, 0)
	local handleCFrame = hand.CFrame * motorC0
	local handle = makeHammerPart(
		"Handle",
		Vector3.new(0.28, 2.6, 0.28),
		handleCFrame,
		Color3.fromRGB(150, 105, 60),
		Enum.Material.Wood
	)
	local head = makeHammerPart(
		"Head",
		Vector3.new(1.5, 0.55, 0.55),
		handleCFrame * CFrame.new(0, 1.35, 0),
		Color3.fromRGB(140, 148, 165),
		Enum.Material.Metal
	)
	local hammer = Instance.new("Model")
	hammer.Name = "StarforgeHammer"
	handle.Parent = hammer
	head.Parent = hammer
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = head
	weld.Parent = handle
	local motor = Instance.new("Motor6D")
	motor.Name = "HammerMotor"
	motor.Part0 = hand
	motor.Part1 = handle
	motor.C0 = motorC0
	motor.Parent = handle
	hammer.Parent = session.character
	session.hammer = hammer
	session.hammerMotor = motor
	session.hammerMotorC0 = motorC0
end

local function findShoulder(character: Model): Motor6D?
	for _, descendant in ipairs(character:GetDescendants()) do
		if
			descendant:IsA("Motor6D") and (descendant.Name == "RightShoulder" or descendant.Name == "Right Shoulder")
		then
			return descendant
		end
	end
	return nil
end

-- Impact pool (#725): chunky blocks + a spark emitter created once
-- per session (pool size = the impact cap), reused every tier hit
-- and destroyed with the session -- no per-hit allocation, no
-- per-frame rebuilds. Chunks are anchored/collision-free visuals.
local function makeImpactPool(session: Session, plot: Model)
	local planet = session.planet
	if planet == nil then
		return
	end
	local cap = ForgeMath.impactProfile(8).chunkCount
	for index = 1, cap do
		local chunk = Instance.new("Part")
		chunk.Name = "ForgeChunk" .. index
		chunk.Size = Vector3.new(0.28, 0.28, 0.28)
		chunk.Anchored = true
		chunk.CanCollide = false
		chunk.CanQuery = false
		chunk.CanTouch = false
		chunk.Transparency = 1
		chunk.Parent = plot
		table.insert(session.chunks, chunk)
	end
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "ForgeSparks"
	sparks.Rate = 0
	sparks.Lifetime = NumberRange.new(0.3, 0.55)
	sparks.Speed = NumberRange.new(5, 9)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 2
	sparks.Acceleration = Vector3.new(0, -18, 0)
	sparks.LightEmission = 0.6
	sparks.Size = NumberSequence.new(0.16)
	sparks.Parent = planet
	session.sparks = sparks
end

-- One tier hit lands (#725): planet pops (overshoot, settle back
-- on the anvil), pooled chunks burst out in tier colour and settle
-- around the anvil fading, sparks emit once. Counts/scale come
-- from ForgeMath.impactProfile (capped); grant/timing untouched.
local function burstImpact(session: Session, tierIndex: number)
	local planet = session.planet
	if planet == nil or planet.Parent == nil then
		return
	end
	for _, tween in ipairs(session.fxTweens) do
		tween:Cancel()
	end
	session.fxTweens = {}
	local profile = ForgeMath.impactProfile(tierIndex)
	local visual = RarityData.TierVisuals[tierIndex + 1]
	local accent = if visual ~= nil
		then Color3.fromRGB(visual.accentColor.r, visual.accentColor.g, visual.accentColor.b)
		else Color3.new(1, 1, 1)
	local anvilX, anvilTopY, anvilZ = PlotLayout.forgeAnvilPosition(session.center)
	local diameter = ForgeMath.planetDiameterStuds(tierIndex)
	local popped = diameter * profile.popScale
	planet.Size = Vector3.new(popped, popped, popped)
	planet.CFrame = CFrame.new(anvilX, anvilTopY + popped / 2, anvilZ)
	local settle = TweenService:Create(
		planet,
		TweenInfo.new(profile.settleSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(diameter, diameter, diameter),
			CFrame = CFrame.new(anvilX, anvilTopY + diameter / 2, anvilZ),
		}
	)
	table.insert(session.fxTweens, settle)
	settle:Play()
	for index, chunk in ipairs(session.chunks) do
		if index > profile.chunkCount then
			chunk.Transparency = 1
		else
			local angle = index * 2.39996 -- golden angle: even burst
			local distance = 1.1 + (index % 4) * 0.4
			chunk.Color = accent
			chunk.Material = if tierIndex >= 3 then Enum.Material.Neon else Enum.Material.SmoothPlastic
			chunk.Transparency = 0
			chunk.CFrame = CFrame.new(anvilX, anvilTopY + diameter, anvilZ)
			local tween = TweenService:Create(
				chunk,
				TweenInfo.new(profile.settleSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{
					CFrame = CFrame.new(
						anvilX + math.cos(angle) * distance,
						anvilTopY + 0.14,
						anvilZ + math.sin(angle) * distance
					) * CFrame.Angles(angle, angle * 2, 0),
					Transparency = 0.85,
				}
			)
			table.insert(session.fxTweens, tween)
			tween:Play()
		end
	end
	local sparks = session.sparks
	if sparks ~= nil then
		sparks.Color = ColorSequence.new(accent)
		sparks:Emit(profile.sparkCount)
	end
end

-- End a session: hammer removed, shoulder restored, planet reset,
-- and -- only if this is still the player's living character --
-- control and (unless the character died/left) position restored.
-- Idempotent; safe from death/disconnect/safety-timeout paths.
local function endSession(player: Player, restorePosition: boolean)
	local session = sessions[player]
	if session == nil then
		return
	end
	sessions[player] = nil
	if session.diedConnection ~= nil then
		session.diedConnection:Disconnect()
	end
	for _, tween in ipairs(session.fxTweens) do
		tween:Cancel()
	end
	for _, chunk in ipairs(session.chunks) do
		chunk:Destroy()
	end
	if session.sparks ~= nil then
		session.sparks:Destroy()
	end
	if session.hammer ~= nil then
		session.hammer:Destroy()
	end
	if session.shoulder ~= nil and session.shoulder.Parent ~= nil and session.shoulderC0 ~= nil then
		session.shoulder.C0 = session.shoulderC0
	end
	setPlanet(session, 0)
	if player.Character == session.character and session.humanoid.Health > 0 then
		session.humanoid.WalkSpeed = session.walkSpeed
		session.humanoid.JumpHeight = session.jumpHeight
		session.humanoid.JumpPower = session.jumpPower
		session.humanoid.UseJumpPower = session.useJumpPower
		session.humanoid.AutoRotate = session.autoRotate
		if restorePosition then
			session.character:PivotTo(session.originalCFrame)
		end
	end
end

-- End the frozen stance for one roll's session (#639). A stale id
-- (session already ended, or a newer roll's session is current)
-- and a session already playing its reveal are left alone.
function ForgeAnimation.cancel(player: Player, sessionId: number?)
	local session = sessions[player]
	if session == nil or session.id ~= sessionId or session.playing then
		return
	end
	endSession(player, true)
end

-- Slider started: stand the character at their plot anvil facing
-- the forge, hammer equipped, control frozen for the timing phase
-- and the tier hits. Returns the new session's id, which the
-- caller passes back to play/cancel so playback stays bound to
-- this roll (#639); nil when no session was created (a session is
-- already current, or no living character/plot -- the roll itself
-- proceeds exactly as before, just without the character hitting).
function ForgeAnimation.begin(player: Player): number?
	if sessions[player] ~= nil then
		return nil
	end
	local character = player.Character
	if character == nil then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or root == nil or not root:IsA("BasePart") or humanoid.Health <= 0 then
		return nil
	end
	local plot, center = findPlot(player)
	if plot == nil or center == nil then
		return nil
	end
	nextSessionId += 1
	local planet = plot:FindFirstChild("ForgePlanet")
	local shoulder = findShoulder(character)
	local session: Session = {
		id = nextSessionId,
		character = character,
		humanoid = humanoid,
		center = center,
		originalCFrame = root.CFrame,
		walkSpeed = humanoid.WalkSpeed,
		jumpHeight = humanoid.JumpHeight,
		jumpPower = humanoid.JumpPower,
		useJumpPower = humanoid.UseJumpPower,
		autoRotate = humanoid.AutoRotate,
		shoulder = shoulder,
		shoulderC0 = if shoulder ~= nil then shoulder.C0 else nil,
		hammer = nil,
		hammerMotor = nil,
		hammerMotorC0 = nil,
		planet = if planet ~= nil and planet:IsA("Part") then planet else nil,
		chunks = {},
		sparks = nil,
		fxTweens = {},
		playing = false,
		diedConnection = nil,
	}
	sessions[player] = session
	session.diedConnection = humanoid.Died:Connect(function()
		endSession(player, false)
	end)
	humanoid.WalkSpeed = 0
	-- Zero BOTH jump properties (#639): JumpHeight only governs
	-- UseJumpPower=false humanoids, so a JumpPower-mode character
	-- could still jump the frozen stance with the space strike.
	humanoid.JumpHeight = 0
	humanoid.JumpPower = 0
	humanoid.AutoRotate = false
	root.AssemblyLinearVelocity = Vector3.zero
	local standX, standY, standZ = PlotLayout.forgeStandPosition(center)
	character:PivotTo(CFrame.lookAt(Vector3.new(standX, standY, standZ), Vector3.new(center.x, standY, center.z)))
	equipHammer(session)
	setPlanet(session, 0)
	makeImpactPool(session, plot)
	-- Safety net: a slider that never resolves (and never times out
	-- into play) must not leave the character frozen at the anvil.
	task.delay(Config.ForgeSliderWindowSeconds + Config.ForgeAnimationCapSeconds + 3, function()
		if sessions[player] == session and not session.playing then
			endSession(player, true)
		end
	end)
	return session.id
end

local function tweenJoint(joint: Motor6D?, baseC0: CFrame?, angle: number, seconds: number)
	if joint == nil or baseC0 == nil or joint.Parent == nil then
		return
	end
	TweenService:Create(
		joint,
		TweenInfo.new(math.max(seconds, 0.01), Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ C0 = baseC0 * CFrame.Angles(angle, 0, 0) }
	):Play()
end

-- Strike landed (or timeout-completed): one hammer hit per tier
-- from Common to the final tier, planet climbing with each hit,
-- then restore. Runs in its own thread; the grant is already done.
-- Bound to the session begin() created for this roll (#639): if
-- that session already ended (death/reset/disconnect, or the
-- timeout playback already finished and this is the retained
-- outcome being collected) or a newer roll's session is current,
-- skip playback entirely -- never begin() a fresh session here,
-- which would teleport/freeze the replacement character or
-- replay the retained timeout animation.
function ForgeAnimation.play(player: Player, finalTierIndex: number, sessionId: number?)
	local session = sessions[player]
	local currentId = if session ~= nil then session.id else nil
	local playing = if session ~= nil then session.playing else false
	if session == nil or not ForgeMath.forgeSessionCanPlay(sessionId, currentId, playing) then
		return
	end
	session.playing = true
	task.spawn(function()
		local interval = ForgeMath.strikeIntervalSeconds(finalTierIndex)
		local downSeconds = math.min(0.22, interval * 0.3)
		-- Start raised, then per tier: fast down-stroke to the hit,
		-- slow recover through the rest of the pause.
		tweenJoint(session.shoulder, session.shoulderC0, ForgeMath.hammerSwingRadians(0), 0.1)
		tweenJoint(session.hammerMotor, session.hammerMotorC0, ForgeMath.hammerSwingRadians(0), 0.1)
		for _, tierIndex in ipairs(ForgeMath.tierSequence(finalTierIndex)) do
			if sessions[player] ~= session then
				return
			end
			tweenJoint(session.shoulder, session.shoulderC0, ForgeMath.hammerSwingRadians(0.25), downSeconds)
			tweenJoint(session.hammerMotor, session.hammerMotorC0, ForgeMath.hammerSwingRadians(0.25), downSeconds)
			task.wait(downSeconds)
			if sessions[player] ~= session then
				return
			end
			setPlanet(session, tierIndex)
			burstImpact(session, tierIndex)
			tweenJoint(
				session.shoulder,
				session.shoulderC0,
				ForgeMath.hammerSwingRadians(1),
				math.max(interval - downSeconds, 0.01)
			)
			tweenJoint(
				session.hammerMotor,
				session.hammerMotorC0,
				ForgeMath.hammerSwingRadians(1),
				math.max(interval - downSeconds, 0.01)
			)
			task.wait(math.max(interval - downSeconds, 0))
		end
		task.wait(0.35)
		if sessions[player] == session then
			endSession(player, true)
		end
	end)
end

-- True while this player's character is in a forge session (slider
-- stance or anvil playback). Sell/fuse gate on this plus the
-- RollService-stamped ForgeState lock (#634), which also covers
-- rolls with no character session (dead/no plot).
function ForgeAnimation.isForging(player: Player): boolean
	return sessions[player] ~= nil
end

Players.PlayerRemoving:Connect(function(player: Player)
	endSession(player, false)
end)

return ForgeAnimation

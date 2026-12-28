--!strict
-- Timing-slider + anvil forge math (agent-board #606, owner correction
-- 2026-12-25: rolling IS a timing minigame). Pure logic shared by the
-- server (authoritative: it owns the slider start time, speed, and
-- green-zone position, and computes the marker position from server
-- elapsed time when the strike request arrives -- a client-reported
-- position/accuracy is never accepted) and the client (display only:
-- it animates the marker from the same functions so what the player
-- sees is what the server scores, within the stated latency
-- tolerance). Tuning lives in Config.luau; no DataModel APIs, so Lune
-- tests pin this headless.
--
-- The strike grades the roll's one-roll luck bonus: centre of the
-- green zone = the maximum bonus, inside the zone scales down with
-- distance, outside = no bonus and no penalty below base luck. The
-- bonus is free skill, never sold (no paid luck, ever), and the
-- existing 40-point luck cap still applies on top of it. After the
-- strike, the anvil sequence reveals the rolled tier one strike at a
-- time: Common first, +1 tier per strike, stopping exactly at the
-- final tier (strikes = final tier index + 1).

local Config = (
	if script then require(script.Parent.Config) else require("./Config")
) :: typeof(require(script.Parent.Config))

export type StrikeGrade = "PERFECT" | "GREAT" | "GOOD" | "MISS"

export type StrikeResult = {
	-- Marker position the server scored, 0 (bottom) .. 1 (top).
	position: number,
	-- Distance from the green-zone centre, same units.
	distance: number,
	grade: StrikeGrade,
	-- One-roll luck bonus points granted (0 outside the green zone).
	luckBonusPoints: number,
}

local ForgeMath = {}

-- Marker position after `elapsedSeconds` of slider time: a triangle
-- wave 0 -> 1 -> 0 with Config.ForgeSliderPeriodSeconds per full
-- up-and-down cycle, starting at the bottom (0) moving up. Negative
-- or NaN elapsed reads as the start position, never NaN out.
function ForgeMath.markerPosition(elapsedSeconds: number): number
	if elapsedSeconds ~= elapsedSeconds or elapsedSeconds <= 0 then
		return 0
	end
	local phase = (elapsedSeconds % Config.ForgeSliderPeriodSeconds) / Config.ForgeSliderPeriodSeconds
	if phase < 0.5 then
		return phase * 2
	end
	return 2 - phase * 2
end

-- Slider elapsed seconds from the server-owned start timestamp
-- (agent-board #619): the server stamps the slider start in
-- replicated server time (workspace:GetServerTimeNow(), which
-- Roblox synchronizes to clients) and returns that stamp in the
-- start response; the client derives elapsed as its own
-- GetServerTimeNow() minus the stamp, so start-response transit
-- latency does not shift the displayed phase behind the phase the
-- server scores (only the strike's own transit remains, which the
-- 0.12s tolerance covers). Pure so tests pin latency invariance;
-- a missing/NaN/future stamp reads as 0, never negative or NaN.
function ForgeMath.elapsedSeconds(serverNow: number, startedAtServerTime: number): number
	if serverNow ~= serverNow or startedAtServerTime ~= startedAtServerTime then
		return 0
	end
	return math.max(serverNow - startedAtServerTime, 0)
end

-- Displayed marker position at replicated server time `serverNow`
-- for a slider the server stamped at `startedAtServerTime`: the
-- same phase the server scores at that instant, however long the
-- start response took to reach the client (#619).
function ForgeMath.markerPositionAtServerTime(serverNow: number, startedAtServerTime: number): number
	return ForgeMath.markerPosition(ForgeMath.elapsedSeconds(serverNow, startedAtServerTime))
end

-- Luck bonus for a strike `distance` from the green-zone centre:
-- Config.ForgeMaxLuckBonusPoints at the centre, scaling linearly to
-- 0 at the zone edge, and 0 (never negative) outside the zone.
function ForgeMath.bonusForDistance(distance: number): number
	if distance ~= distance or distance >= Config.ForgeGreenZoneHalfWidth then
		return 0
	end
	local closeness = 1 - math.max(distance, 0) / Config.ForgeGreenZoneHalfWidth
	return Config.ForgeMaxLuckBonusPoints * closeness
end

-- Immediate-feedback grade for the same distance (learnable timing).
function ForgeMath.gradeForDistance(distance: number): StrikeGrade
	if distance ~= distance or distance >= Config.ForgeGreenZoneHalfWidth then
		return "MISS"
	elseif distance <= Config.ForgePerfectHalfWidth then
		return "PERFECT"
	elseif distance <= Config.ForgeGreatHalfWidth then
		return "GREAT"
	end
	return "GOOD"
end

-- Score a strike the server received `elapsedSeconds` after it
-- started the slider, against the server-chosen `zoneCenter`. The
-- stated latency tolerance (Config.ForgeStrikeLatencyToleranceSeconds)
-- scores the closest approach to the centre over the window ending
-- at arrival, so ordinary network delay does not move the marker
-- past where the player saw it; the window is sampled finely enough
-- that the scored position is the true closest approach at slider
-- speed. Nothing client-supplied enters this computation.
function ForgeMath.evaluateStrike(elapsedSeconds: number, zoneCenter: number): StrikeResult
	local tolerance = Config.ForgeStrikeLatencyToleranceSeconds
	local bestPosition = ForgeMath.markerPosition(elapsedSeconds)
	local bestDistance = math.abs(bestPosition - zoneCenter)
	local samples = 24
	for i = 1, samples do
		local at = elapsedSeconds - tolerance * i / samples
		if at < 0 then
			break
		end
		local position = ForgeMath.markerPosition(at)
		local distance = math.abs(position - zoneCenter)
		if distance < bestDistance then
			bestPosition = position
			bestDistance = distance
		end
	end
	return {
		position = bestPosition,
		distance = bestDistance,
		grade = ForgeMath.gradeForDistance(bestDistance),
		luckBonusPoints = ForgeMath.bonusForDistance(bestDistance),
	}
end

-- Green-zone centre for a server random01 draw, kept inside
-- [Config.ForgeZoneCenterMin, Config.ForgeZoneCenterMax] so the
-- whole zone always fits on the slider.
function ForgeMath.zoneCenterFor(random01: number): number
	local clamped = if random01 == random01 then math.clamp(random01, 0, 1) else 0
	return Config.ForgeZoneCenterMin + clamped * (Config.ForgeZoneCenterMax - Config.ForgeZoneCenterMin)
end

-- Tier indices the anvil sequence shows for a final 0-based tier
-- index: Common (0) first, +1 per strike, stopping exactly at the
-- final tier. Out-of-range indices clamp to the real tier range.
function ForgeMath.tierSequence(finalTierIndex: number): { number }
	local last = #Config.RarityTiers - 1
	local final = if finalTierIndex == finalTierIndex then math.clamp(math.floor(finalTierIndex), 0, last) else 0
	local sequence: { number } = {}
	for index = 0, final do
		table.insert(sequence, index)
	end
	return sequence
end

-- Seconds between anvil strikes for a final tier: the base interval,
-- shortened only as needed so the whole sequence never exceeds
-- Config.ForgeAnimationCapSeconds (top tiers never feel stuck).
function ForgeMath.strikeIntervalSeconds(finalTierIndex: number): number
	local strikes = #ForgeMath.tierSequence(finalTierIndex)
	return math.min(Config.ForgeStrikeIntervalSeconds, Config.ForgeAnimationCapSeconds / strikes)
end

-- Total anvil-sequence seconds (strikes x interval); the server lock
-- and the client animation both use this, so rolling stays locked
-- for exactly the reveal the player watches.
function ForgeMath.animationSeconds(finalTierIndex: number): number
	return #ForgeMath.tierSequence(finalTierIndex) * ForgeMath.strikeIntervalSeconds(finalTierIndex)
end
-- Click-anywhere strike input (agent-board #632): during the timing
-- phase a mouse click, a tap, or space anywhere strikes. Input the
-- game already processed (a HUD button click, chat typing) never
-- strikes, so HUD buttons cannot double-fire the strike. Pure
-- string-in/bool-out so Lune tests pin it; the client passes
-- InputObject.UserInputType.Name / KeyCode.Name.
function ForgeMath.shouldStrike(processed: boolean, inputType: string, keyCode: string): boolean
	if processed then
		return false
	end
	return inputType == "MouseButton1" or inputType == "Touch" or (inputType == "Keyboard" and keyCode == "Space")
end

-- Shoulder/hammer swing offset in radians at `phase` (0..1) through
-- one strike interval (#632): raised (-0.85) at the start, a fast
-- down-stroke to the hit (0.45) by phase 0.25, then a slow recover
-- back to raised over the rest of the (lengthened) pause. The server
-- tweens the character's shoulder/hammer joints through these
-- offsets so every player sees the same swing; NaN reads as raised.
function ForgeMath.hammerSwingRadians(phase: number): number
	local raised = -0.85
	local hit = 0.45
	if phase ~= phase or phase <= 0 then
		return raised
	end
	if phase < 0.25 then
		return raised + (hit - raised) * (phase / 0.25)
	end
	local recover = math.min((phase - 0.25) / 0.75, 1)
	return hit + (raised - hit) * recover
end

-- Diameter in studs of the planet resting on the plot anvil at a
-- 0-based tier index (#632): grows one step per tier strike, capped
-- at the top tier so it never swallows the anvil.
function ForgeMath.planetDiameterStuds(tierIndex: number): number
	local last = #Config.RarityTiers - 1
	local clamped = if tierIndex == tierIndex then math.clamp(math.floor(tierIndex), 0, last) else 0
	return 0.9 + clamped * 0.18
end

-- Session-bound forge playback (agent-board #639): play() may run
-- only for the exact session begin() created for that roll, and
-- only once. A nil expected id (begin created no session), a nil
-- current id (that session already ended -- death/reset/disconnect,
-- or its timeout playback already finished and this is the retained
-- outcome being collected), a mismatched id (a newer roll's
-- session is current), or an already-playing session all skip
-- playback instead of teleporting/freezing a replacement character
-- or replaying a retained timeout animation. Pure so Lune pins it;
-- ForgeAnimation supplies the ids.
function ForgeMath.forgeSessionCanPlay(expectedSessionId: number?, currentSessionId: number?, playing: boolean): boolean
	return expectedSessionId ~= nil
		and currentSessionId ~= nil
		and expectedSessionId == currentSessionId
		and not playing
end

export type ImpactProfile = {
	chunkCount: number, -- pooled chunky blocks burst per hit
	sparkCount: number, -- one-shot spark particles emitted per hit
	popScale: number, -- planet overshoot scale on tier-up
	settleSeconds: number, -- chunk fly/settle + planet pop duration
}

-- Hammer-impact feedback by tier (agent-board #725, style pass
-- 3/5): every tier hit bursts chunky blocks + sparks and pops the
-- planet, bigger/hotter up the ladder, hard-capped so a top-tier
-- sequence never floods the plot (pool size = the cap). Pure so
-- Lune pins monotonicity/caps; ForgeAnimation only renders it.
-- Timing/slider/luck logic above is untouched by this profile.
function ForgeMath.impactProfile(tierIndex: number): ImpactProfile
	local last = #Config.RarityTiers - 1
	local clamped = if tierIndex == tierIndex then math.clamp(math.floor(tierIndex), 0, last) else 0
	return {
		chunkCount = math.min(6 + clamped, 14),
		sparkCount = math.min(8 + clamped * 3, 32),
		popScale = 1.18 + clamped * 0.03,
		settleSeconds = 0.45,
	}
end

return ForgeMath

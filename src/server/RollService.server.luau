--!strict
-- Roll service wiring (T5, agent-board #436; registry integration fix
-- round #458): creates the StarforgeRoll remote and get-or-creates the
-- shared StarforgeGetState / StarforgeStateSync remotes (EconomyService
-- pattern), so there is exactly one instance of each and the revision
-- counter is the PlayerStates registry's. Player state is the one
-- registry state the economy tick and UpgradeService mutate -- no
-- private state/revision tables here. All outcome logic is the pure
-- core in RollCore.luau beside this script; the client sends only
-- { action = "start" | "strike" } intent (agent-board #606 timing
-- slider) and never decides rarity, currency, ownership, or its own
-- strike accuracy -- the server owns the slider and scores the
-- strike from its own clock. The grant lands at strike time, before
-- the client anvil reveal, and the StateSync push below plus
-- DataService autosave/save-on-leave cover disconnects mid-animation.
-- A slider left unstuck past its window is completed here as a
-- no-bonus strike exactly once (RollCore.completeExpiredRoll); its
-- outcome is retained in the gate (#619) so the client's strike
-- invoke still returns it for the reveal instead of NoPendingRoll.
-- The slider start is stamped in replicated server time
-- (workspace:GetServerTimeNow()) and returned in the start
-- response (#619) so the client phases the displayed marker from
-- the server stamp, not from when the response happened to arrive;
-- scoring still uses only this server's own clock.
--
-- GetState handler ownership: EconomyService solely owns the handler
-- (HandlerCore.newGetStateHandler, 1s throttle, handlers.spec-pinned).
-- This script only get-or-creates the remote and never assigns
-- OnServerInvoke, so it cannot replace that handler (board #467).
--
-- NotLoaded gate (T8 integration): if a DataService module is present
-- beside this script, roll invokes gate on DataService.isLoaded(player)
-- via a dynamic FindFirstChild lookup, so this still runs before T8
-- merges. Not loaded returns ok=false, error=NotLoaded with no state
-- mutation and no cooldown/rate-limit consumption (RollCore pins it).
-- DataService is the sole registrar of player state (board #473): this
-- service registers NO pre-load default on join, so no handler that
-- reads PlayerStates.get (prestige included) can reach a default the
-- load would replace; pre-load state is simply absent (nil).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local RemoteFactory = require(script.Parent:WaitForChild("RemoteFactory"))
local RollCore = require(script.Parent:WaitForChild("RollCore"))
local ForgeAnimation = require(script.Parent:WaitForChild("ForgeAnimation"))
local ForgeState = require(script.Parent:WaitForChild("ForgeState"))

type Gate = RollCore.Gate

local rng = Random.new()
local gates: { [Player]: Gate } = {}
-- ForgeAnimation session id per player for the current/last roll
-- (#639): captured at slider start and passed to play/cancel so
-- playback stays bound to that roll's session; a retained timeout
-- outcome collected after its playback finished carries the old
-- id and is skipped instead of replaying. Cleared on leave;
-- overwritten by the next slider start.
local forgeSessions: { [Player]: number } = {}

local stateSync = RemoteFactory.getOrCreateEvent(Remotes.StateSyncName)
RemoteFactory.getOrCreateFunction(Remotes.GetStateName)

local function pushSync(player: Player)
	PlayerStates.bumpRevision(player)
	local payload = PlayerStates.syncPayload(player, os.time())
	if payload ~= nil then
		stateSync:FireClient(player, payload)
	end
end

-- True when no DataService is present (pre-T8) or the player's save
-- has loaded. Looked up per invoke so T8 landing needs no change here.
local function isLoaded(player: Player): boolean
	local dataServiceModule = script.Parent:FindFirstChild("DataService")
	if dataServiceModule == nil then
		return true
	end
	local dataService = require(dataServiceModule) :: { isLoaded: (Player) -> boolean }
	return dataService.isLoaded(player)
end

-- Created last: the HUD binds once Roll + GetState + StateSync all
-- exist, so Roll appearing means the full set is ready. StarforgeRoll
-- is the only new remote this service creates.
local roll = RemoteFactory.getOrCreateFunction(Remotes.RollName)
roll.OnServerInvoke = function(player: Player, request: any): any
	local state = PlayerStates.get(player)
	if state == nil then
		return { ok = false, error = "NotLoaded", serverTime = os.time(), cooldownSeconds = 0 }
	end
	local gate: Gate = gates[player] or {}
	gates[player] = gate
	local valid = Types.isRollRequest(request)
	-- Untrusted input: only read `action` after the exact-shape
	-- validator passes; anything else is an invalid begin (counts
	-- toward the rate limit, touches no pending slider).
	local action = if valid then (request :: { action: string }).action else "start"
	local result: RollCore.AttemptResult
	-- Session bound to the roll this invoke may complete (#639):
	-- the pending slider's, or the retained timeout outcome's.
	local forgeSessionId: number? = forgeSessions[player]
	if action == "strike" then
		result = RollCore.strikeRoll(state, gate, valid, {
			tier = rng:NextNumber(),
			body = rng:NextNumber(),
			mutation = rng:NextNumber(),
		}, os.clock(), isLoaded(player))
	else
		-- Stamp both clocks together (#619): os.clock() is the
		-- scoring clock the gate keeps; GetServerTimeNow() is the
		-- replicated reference the client phases its display from.
		local beginAt = os.clock()
		local beginAtServerTime = workspace:GetServerTimeNow()
		result = RollCore.beginRoll(state, gate, valid, rng:NextNumber(), beginAt, isLoaded(player), beginAtServerTime)
		local pending = gate.pending
		if result.ok and pending ~= nil then
			-- Forge in flight (#634): sell/fuse refuse until the
			-- strike/timeout stamps the animation lock below; the
			-- +1s covers the timeout backstop's own delay.
			ForgeState.markUntil(
				player,
				beginAt + (if result.slider ~= nil then result.slider.windowSeconds else 0) + 1
			)
			-- Slider started: move the character to their plot anvil,
			-- hammer in hand, for the timing + tier-hit sequence
			-- (#632), and bind this roll to that session (#639).
			-- Reveal-only; the grant logic is untouched. Nil (no
			-- living character/plot, or a session already current)
			-- simply means no character hitting for this roll.
			forgeSessionId = ForgeAnimation.begin(player)
			forgeSessions[player] = forgeSessionId
			local sessionId = forgeSessionId
			-- Timeout backstop: if this exact slider is still pending
			-- when its window expires, complete it as a no-bonus
			-- strike, push the new state, and retain the outcome in
			-- the gate (#619) for the client's strike invoke to
			-- collect for the reveal. A strike or a newer slider
			-- makes this a no-op (startedAt no longer matches).
			local startedAt = pending.startedAt
			local slider = result.slider
			local windowSeconds = if slider ~= nil then slider.windowSeconds else 0
			task.delay(windowSeconds + 0.5, function()
				local currentPending = gate.pending
				if gates[player] ~= gate or currentPending == nil or currentPending.startedAt ~= startedAt then
					return
				end
				if PlayerStates.get(player) ~= state then
					return
				end
				local expired = RollCore.completeExpiredRoll(state, gate, {
					tier = rng:NextNumber(),
					body = rng:NextNumber(),
					mutation = rng:NextNumber(),
				}, os.clock())
				if expired.ok then
					ForgeState.markUntil(player, os.clock() + expired.cooldownSeconds)
					pushSync(player)
					-- The character still hammers the anvil for a
					-- timeout-completed roll (#632), exactly once.
					local outcome = expired.outcome
					if outcome ~= nil then
						ForgeAnimation.play(player, outcome.animationStrikes - 1, sessionId)
					end
				end
			end)
		end
	end
	if result.ok and result.outcome ~= nil then
		-- Animation lock (#634): cooldownSeconds is the full lock on a
		-- fresh strike and the remaining lock on a retained timeout
		-- outcome, so this stamp never extends past the real reveal.
		ForgeState.markUntil(player, os.clock() + result.cooldownSeconds)
		pushSync(player)
		-- Bound to this roll's session (#639): a retained timeout
		-- outcome whose playback already ran carries the old id
		-- and is skipped, never replayed on a fresh session.
		ForgeAnimation.play(player, result.outcome.animationStrikes - 1, forgeSessionId)
	elseif action == "strike" and not result.ok and result.error ~= "RateLimited" then
		ForgeState.clear(player)
		-- A strike that did not land (and is not the retryable
		-- rate-limit case, #621) ends this roll's forge stance
		-- cleanly; a stale id leaves any newer session alone.
		ForgeAnimation.cancel(player, forgeSessionId)
	end
	return {
		ok = result.ok,
		error = result.error,
		slider = result.slider,
		outcome = result.outcome,
		state = state,
		serverTime = os.time(),
		cooldownSeconds = result.cooldownSeconds,
	}
end

-- No join handler: DataService registers the loaded save (sole
-- registrar, board #473); registering a default here would make a
-- pre-load state reachable by handlers without an isLoaded gate.
Players.PlayerRemoving:Connect(function(player: Player)
	-- Only this service's gate/rate-limit entries: registry removal is
	-- owned by Economy/DataService. A pending unscored slider is
	-- abandoned with the gate (nothing granted, no cooldown spent);
	-- a struck roll was already granted and saved by DataService.
	gates[player] = nil
	forgeSessions[player] = nil
	ForgeState.clear(player)
end)

print("[Starforge] roll service ready")

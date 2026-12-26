--!strict
-- Stardust tick + offline gains wiring (T6, agent-board #437) and the
-- friend boost (agent-board #526/#635: +15% income per friend in
-- this server, capped at +50%, counted here from the roster via
-- IsFriendsWithAsync -- the client only displays the count/percent
-- pushed in session info, and can never claim a boost itself).
-- The math is pure in Economy.luau; this script owns the 1s tick loop, the
-- GetState/StateSync remotes, and every timestamp (server clock only --
-- clients never supply amounts or times, AGENTS.md).
--
-- State ownership seam: PlayerStates is the in-memory registry and
-- DataService (T8) is its only registrar: it registers the loaded
-- save and credits offline gains against it. This service registers
-- no pre-load default, so no progress is made on a state the load
-- would replace; the tick and GetState only touch players whose
-- save DataService has loaded (isLoaded). On leave lastSeenAt is
-- stamped before unregistering; DataService saves from its own
-- record without depending on this handler's order.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))

local DataService = require(script.Parent:WaitForChild("DataService"))
local Economy = require(script.Parent:WaitForChild("Economy"))
local HandlerCore = require(script.Parent:WaitForChild("HandlerCore"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))
local RemoteFactory = require(script.Parent:WaitForChild("RemoteFactory"))

local TICK_SECONDS = 1

local stateSync = RemoteFactory.getOrCreateEvent(Remotes.StateSyncName)
local getState = RemoteFactory.getOrCreateFunction(Remotes.GetStateName)

local function pushState(player: Player)
	local payload = PlayerStates.syncPayload(player, os.time())
	if payload ~= nil then
		stateSync:FireClient(player, payload)
	end
end

-- Friend boost (#526): pair results cached by sorted UserId pair for
-- this server's lifetime; pairs involving a joining player are always
-- re-checked fresh, leaves just recount from the cache. Counts feed
-- the tick multiplier and the session info the HUD label renders.
local friendPairs: { [string]: boolean } = {}
local friendCounts: { [Player]: number } = {}

local function pairKey(aUserId: number, bUserId: number): string
	local low = math.min(aUserId, bUserId)
	local high = math.max(aUserId, bUserId)
	return string.format("%d:%d", low, high)
end

local function publishFriendBoost(player: Player)
	local count = friendCounts[player] or 0
	local percent = Economy.friendBoostPercent(count, Config)
	local session = PlayerStates.session(player)
	if session ~= nil and session.friendCount == count and session.friendBoostPercent == percent then
		return
	end
	PlayerStates.setSession(player, { friendCount = count, friendBoostPercent = percent })
	-- Push immediately when loaded so the label/income update on join
	-- and leave, not only on the next income tick.
	if DataService.isLoaded(player) then
		PlayerStates.bumpRevision(player)
		pushState(player)
	end
end

local function recountFriends(excluding: Player?)
	local roster = Players:GetPlayers()
	local rosterUserIds: { number } = {}
	for _, player in ipairs(roster) do
		if player ~= excluding then
			table.insert(rosterUserIds, player.UserId)
		end
	end
	for _, player in ipairs(roster) do
		if player ~= excluding then
			-- Pure counting (Economy.countFriendsInServer, #635): only
			-- server-checked friend pairs in this roster count.
			friendCounts[player] = Economy.countFriendsInServer(player.UserId, rosterUserIds, function(a, b)
				return friendPairs[pairKey(a, b)] == true
			end)
			publishFriendBoost(player)
		end
	end
end

-- Yields (IsFriendsWithAsync); call inside task.spawn. A failed check
-- (Studio simulated players, API error) counts as not-friends, never
-- as a boost. Negative UserIds are Studio simulations: skip the call.
local function checkFriendPair(a: Player, b: Player)
	if a.UserId <= 0 or b.UserId <= 0 then
		friendPairs[pairKey(a.UserId, b.UserId)] = false
		return
	end
	local ok, areFriends = pcall(function(): boolean
		return a:IsFriendsWithAsync(b.UserId)
	end)
	friendPairs[pairKey(a.UserId, b.UserId)] = ok and areFriends == true
end

-- Reject/throttle logic is pure in HandlerCore (board #449) so Lune
-- specs pin it; this script supplies the server clocks only.
local getStateHandler = HandlerCore.newGetStateHandler({
	isEmptyRequest = Types.isEmptyRequest,
	isLoaded = DataService.isLoaded,
	syncPayload = PlayerStates.syncPayload,
})

getState.OnServerInvoke = function(player: Player, request: any): any
	return getStateHandler.invoke(player, request, os.clock(), function()
		return os.time()
	end)
end

-- Join handler, also run below for players already connected before
-- this script's WaitForChild yields finished (Studio solo / fast
-- join). It registers nothing: DataService loads the save, registers
-- it, credits offline gains, and pushes the initial StateSync when
-- loading finishes (agent-board #466). If that already finished
-- before this script started, push the loaded state once here too;
-- a duplicate push carries the same revision and is harmless.
local function onPlayerAdded(player: Player)
	if DataService.isLoaded(player) then
		pushState(player)
	end
	-- Publish the current count at once (label shows +0% solo), then
	-- re-check this player's pairs fresh and recount everyone.
	publishFriendBoost(player)
	task.spawn(function()
		for _, other in ipairs(Players:GetPlayers()) do
			if other ~= player then
				checkFriendPair(player, other)
			end
		end
		recountFriends(nil)
	end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	local state = PlayerStates.get(player)
	if state ~= nil then
		state.lastSeenAt = os.time()
	end
	PlayerStates.remove(player)
	getStateHandler.forget(player)
	-- Friend boost drops for everyone who counted the leaver. The
	-- leaver may still be in GetPlayers() during this event, so
	-- recount explicitly excluding them.
	friendCounts[player] = nil
	recountFriends(player)
end)

-- 1s income tick over server elapsed time (drift-corrected: dt is
-- measured, not assumed). Balance pushes ride StateSync each tick a
-- player actually gained; idle zero-rate players get no push spam.
task.spawn(function()
	local lastTickAt = os.clock()
	while true do
		task.wait(TICK_SECONDS)
		local now = os.clock()
		local elapsed = now - lastTickAt
		lastTickAt = now
		PlayerStates.forEach(function(player: Player, state: any)
			-- Only loaded saves tick: a registered-but-unloaded (or
			-- lock-lost) player must not accrue progress DataService
			-- will replace or refuse to save.
			if DataService.isLoaded(player) and Economy.tick(state, Config, elapsed, friendCounts[player] or 0) > 0 then
				PlayerStates.bumpRevision(player)
				pushState(player)
			end
		end)
	end
end)

print("[Starforge] economy service ready")

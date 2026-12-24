--!strict
-- DataStore persistence with session locking (T8, agent-board #438;
-- docs/DESIGN.md section 11). The pure save-parsing/lock/backoff rules
-- live in DataSchema.luau (Lune-tested); this module owns the DataStore
-- calls, the load/save lifecycle, and every timestamp (server clock
-- only -- clients never supply amounts, rarities, or times).
--
-- Lifecycle: Persistence.server.luau calls start() once. On join the
-- save is loaded under a session lock via UpdateAsync; the loaded state
-- is registered into PlayerStates (T6 seam, agent-board #437) -- no
-- service registers a pre-load default, so nothing progresses on a
-- state the load would replace -- offline gains are settled inside
-- the load transform, before the lock envelope stamps lastSeenAt
-- (Economy.applyOffline; board #473), so the committed checkpoint
-- already contains the credit and leaving during load, or an
-- ambiguous-error retry that re-reads the committed envelope, can
-- neither discard nor double-credit the absence -- and an
-- initial StateSync is pushed so a client whose GetState pull raced
-- the load (and a zero-income player the tick never pushes to) still
-- receives the saved state (agent-board #466). Autosave refreshes
-- the lock every minute; leaving and BindToClose save and release
-- the lock. The lock identity is unique per player connection and
-- retained on the record for that connection's saves (#466): a
-- same-server rejoin never shares ownership with the previous
-- connection, so its pending final save can neither overwrite nor
-- unlock the new session.
--
-- Never overwrite good data with defaults:
-- - A player whose save is locked by another live session, corrupt, or
--   from a newer schema version is kicked with a rejoin message and is
--   never played on (or saved from) a default state.
-- - A save only writes while this session still holds the lock; if the
--   lock was stolen (this server stalled past the lock timeout), the
--   write aborts and the player is kicked instead of clobbering the
--   other session's progress.
-- - Load/save DataStore errors retry with DataSchema.backoffSeconds.
--
-- Studio: DataStore API access is usually off, so start() uses an
-- in-memory mock store there (same UpdateAsync transform semantics);
-- progress lasts for the Studio session only and the mock is announced
-- in the output so it is never mistaken for real persistence.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))

local DataSchema = require(script.Parent:WaitForChild("DataSchema"))
local Economy = require(script.Parent:WaitForChild("Economy"))

local AUTOSAVE_SECONDS = 60
local MAX_LOAD_ATTEMPTS = 5
local MAX_SAVE_ATTEMPTS = 4
-- BindToClose gets ~30s from the engine; stop waiting before that.
local BIND_TO_CLOSE_WAIT_SECONDS = 25

type Record = {
	state: DataSchema.PlayerStateLike,
	status: DataSchema.LoadStatus,
	loaded: boolean,
	saving: boolean,
	-- Per-connection lock identity (see header); every save this
	-- connection makes -- autosave, final, BindToClose -- uses it.
	sessionId: string,
}

local records: { [Player]: Record } = {}
-- any: the real DataStore and the Studio mock share the UpdateAsync
-- shape but no common Luau type.
local store: any = nil
local usingMockStore = false
local serverSessionId = ""
local started = false

local DataService = {}

local function deepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for key, item in pairs(value) do
		copy[key] = deepCopy(item)
	end
	return copy
end

-- In-memory stand-in with DataStore UpdateAsync semantics: the
-- transform sees a copy of the stored value, returning nil cancels the
-- update, and the returned value is copied in (no aliasing).
local function mockStore(): any
	local data: { [string]: any } = {}
	return {
		UpdateAsync = function(_self: any, key: string, transform: (old: any) -> any): any
			local newValue = transform(deepCopy(data[key]))
			if newValue ~= nil then
				data[key] = deepCopy(newValue)
			end
			return deepCopy(data[key])
		end,
	}
end

-- PlayerStates (T6) is the in-memory registry other services mutate.
-- It is looked up dynamically so this module also runs before that PR
-- lands; without it, records here are the registry.
local function playerStates(): any
	local module = script.Parent:FindFirstChild("PlayerStates")
	if module == nil then
		return nil
	end
	-- pcall'd: luau-lsp cannot resolve a dynamic require path, and a
	-- broken registry module must not take persistence down with it.
	local ok, registry = pcall(require, module :: ModuleScript)
	return if ok then registry else nil
end

-- Fresh lock identity for one join. Generated once per loadPlayer
-- call and retained across its load retries (a retry after an
-- ambiguous UpdateAsync error must still recognize its own lock)
-- and on the record for that connection's saves.
local function newConnectionSessionId(player: Player): string
	return DataSchema.sessionIdFor(serverSessionId, player.UserId, HttpService:GenerateGUID(false))
end

-- Studio simulated players have negative UserIds; only the mock store
-- accepts them (DataSchema.mockKeyForUserId). Real DataStore keys keep
-- the strict positive-id validation.
local function keyFor(player: Player): string
	if usingMockStore then
		return DataSchema.mockKeyForUserId(player.UserId)
	end
	return DataSchema.keyForUserId(player.UserId)
end

-- The live state to save: the registry's table when present (services
-- may have replaced it), else the table this module loaded. Both point
-- at the same table in the normal flow, so in-place mutation by other
-- services is what gets saved either way.
local function liveState(player: Player, record: Record): DataSchema.PlayerStateLike
	local registry = playerStates()
	if registry ~= nil then
		local registered = registry.get(player)
		if typeof(registered) == "table" then
			return registered
		end
	end
	return record.state
end

function DataService.isLoaded(player: Player): boolean
	local record = records[player]
	return record ~= nil and record.loaded
end

function DataService.getState(player: Player): DataSchema.PlayerStateLike?
	local record = records[player]
	if record == nil or not record.loaded then
		return nil
	end
	return liveState(player, record)
end

-- Initial StateSync once loading finishes (agent-board #466): the
-- client's one GetState pull can race the async load and return nil,
-- and neither client retries, while the economy tick only pushes on
-- positive income -- a zero-income player would never see their
-- saved state. Push the registered payload (post offline credit,
-- revision already bumped) directly; a client that binds after this
-- push still covers itself with its GetState pull, which by then
-- returns the loaded payload.
local function pushInitialStateSync(player: Player, state: DataSchema.PlayerStateLike, registry: any)
	if player.Parent == nil then
		return
	end
	local existing = ReplicatedStorage:FindFirstChild(Remotes.StateSyncName)
	local stateSync: RemoteEvent
	if existing ~= nil then
		stateSync = existing :: RemoteEvent
	else
		local event = Instance.new("RemoteEvent")
		event.Name = Remotes.StateSyncName
		event.Parent = ReplicatedStorage
		stateSync = event
	end
	local payload = if registry ~= nil then registry.syncPayload(player, os.time()) else nil
	if payload == nil then
		payload = {
			state = state,
			serverTime = os.time(),
			revision = 0,
			session = if registry ~= nil then registry.session(player) else nil,
		}
	end
	stateSync:FireClient(player, payload)
end

-- One UpdateAsync attempt at taking the lock and loading. Returns
-- (state, status, offlineQuote) on success, or (nil, reason, nil)
-- where reason is "locked" / "future-version" / "corrupt" / "error".
local function tryLoad(player: Player, sessionId: string): (DataSchema.PlayerStateLike?, string, Economy.OfflineQuote?)
	local key = keyFor(player)
	local outcomeState: DataSchema.PlayerStateLike? = nil
	local outcomeReason = "error"
	local outcomeQuote: Economy.OfflineQuote? = nil
	local ok, err = pcall(function()
		store:UpdateAsync(key, function(old: any): any
			-- UpdateAsync may re-run the transform; only the final
			-- invocation's outcome describes the committed (or
			-- cancelled) update. Reset first so an earlier run that
			-- acquired cannot mark the player loaded when a later
			-- re-run cancels on another session's lock.
			outcomeState = nil
			outcomeReason = "error"
			outcomeQuote = nil
			local now = os.time()
			if DataSchema.lockDecision(old, sessionId, now) == "locked" then
				outcomeReason = "locked"
				return nil -- cancel: another live session owns this save
			end
			local state, status = DataSchema.parseSave(old)
			if state == nil or not DataSchema.canOverwrite(status) then
				outcomeReason = status
				return nil -- cancel: never overwrite unreadable/newer data
			end
			-- Settle offline credit BEFORE buildEnvelope stamps the
			-- lastSeenAt checkpoint (board #473): the committed lock
			-- envelope then already contains the credited stardust,
			-- so leaving during load (or a retry re-reading this
			-- committed envelope after an ambiguous error, where the
			-- fresh checkpoint quotes a zero absence) cannot discard
			-- the absence earnings. Each transform re-run re-parses
			-- `old`, so crediting here never double-credits.
			local quote = Economy.applyOffline(state, Config, now)
			local envelope = DataSchema.buildEnvelope(state, sessionId, now, true)
			if envelope == nil then
				outcomeReason = "corrupt"
				return nil -- cancel: refuse to publish an unbuilt save
			end
			outcomeState = state
			outcomeReason = status
			outcomeQuote = quote
			return envelope
		end)
	end)
	if not ok then
		warn(string.format("[Starforge] DataStore load failed for %s: %s", player.Name, tostring(err)))
		return nil, "error", nil
	end
	return outcomeState, outcomeReason, outcomeQuote
end

local function loadPlayer(player: Player)
	local sessionId = newConnectionSessionId(player)
	for attempt = 1, MAX_LOAD_ATTEMPTS do
		if player.Parent == nil then
			return -- left while loading; nothing was registered
		end
		local state, reason, quote = tryLoad(player, sessionId)
		if state ~= nil then
			local record: Record = {
				state = state,
				status = if reason == "new" then "new" else "loaded",
				loaded = true,
				saving = false,
				sessionId = sessionId,
			}
			records[player] = record
			if player.Parent == nil then
				-- Left during the load: release the lock we just took
				-- instead of holding the save hostage until it goes stale.
				DataService.savePlayer(player, true)
				records[player] = nil
				return
			end
			local registry = playerStates()
			if registry ~= nil then
				registry.register(player, state)
				-- Publish the settled offline quote as transient session
				-- info (agent-board #526) so the initial StateSync / a
				-- later GetState pull can show the Welcome Back modal
				-- with the exact server-computed math. Never persisted:
				-- the credit itself already landed in the checkpoint
				-- envelope inside tryLoad (board #473).
				if quote ~= nil then
					registry.setSession(player, {
						offlineAmount = quote.amount,
						offlineCreditedSeconds = quote.creditedSeconds,
						offlineElapsedSeconds = quote.elapsedSeconds,
						offlineCapHours = quote.capHours,
						offlineRateFraction = quote.rateFraction,
					})
				end
			end
			-- Offline gains were already settled inside tryLoad,
			-- before the checkpoint envelope was built (board #473);
			-- here we only log the quote it returned.
			if quote ~= nil and quote.amount > 0 then
				print(
					string.format(
						"[Starforge] %s offline gains %.0f stardust (%.0fs credited)",
						player.Name,
						quote.amount,
						quote.creditedSeconds
					)
				)
			end
			if registry ~= nil then
				registry.bumpRevision(player)
			end
			pushInitialStateSync(player, state, registry)
			print(string.format("[Starforge] loaded save for %s (%s)", player.Name, reason))
			return
		end
		if reason == "future-version" or reason == "corrupt" then
			-- Playing on defaults here would eventually save over the
			-- real save. Refuse the session instead.
			player:Kick("Your save could not be loaded safely. Please rejoin; if this persists, contact support.")
			return
		end
		-- "locked" (other session may release) or "error": back off and
		-- retry; never fall back to a default state.
		if attempt < MAX_LOAD_ATTEMPTS then
			task.wait(DataSchema.backoffSeconds(attempt))
		end
	end
	player:Kick("Your save is in use by another server or could not be loaded. Please rejoin in a minute.")
end

-- Save one player. releaseLock=true is the final save (leave/close):
-- the envelope is written without a session lock so the next server can
-- load immediately. Returns true when the write landed.
function DataService.savePlayer(player: Player, releaseLock: boolean): boolean
	local record = records[player]
	if record == nil or not record.loaded then
		return false
	end
	while record.saving do
		task.wait(0.1)
	end
	record.saving = true
	local key = keyFor(player)
	local sessionId = record.sessionId
	local saved = false
	local lockLost = false
	for attempt = 1, MAX_SAVE_ATTEMPTS do
		local aborted = false
		local ok, err = pcall(function()
			store:UpdateAsync(key, function(old: any): any
				-- Reset per transform re-run (see tryLoad): only the
				-- final invocation decides whether the write landed
				-- or the lock was lost.
				aborted = false
				lockLost = false
				local now = os.time()
				if DataSchema.saveDecision(old, sessionId) ~= "save" then
					-- Exact ownership only: an unlocked or
					-- foreign-locked (even stale) value means another
					-- session took over after our lock timed out;
					-- writing now would overwrite its newer save.
					aborted = true
					lockLost = true
					return nil -- cancel: this session no longer owns the save
				end
				local _, status = DataSchema.parseSave(old)
				if not DataSchema.canOverwrite(status) then
					aborted = true
					return nil -- cancel: stored value became unreadable/newer
				end
				local envelope = DataSchema.buildEnvelope(liveState(player, record), sessionId, now, not releaseLock)
				if envelope == nil then
					aborted = true
					return nil
				end
				return envelope
			end)
		end)
		if ok then
			saved = not aborted
			break
		end
		warn(string.format("[Starforge] DataStore save failed for %s: %s", player.Name, tostring(err)))
		if attempt < MAX_SAVE_ATTEMPTS then
			task.wait(DataSchema.backoffSeconds(attempt))
		end
	end
	record.saving = false
	if lockLost then
		-- Our lock went stale and another session took over; anything
		-- this session does now would diverge from the real save.
		record.loaded = false
		if player.Parent ~= nil then
			player:Kick("Your save was taken over by another server. Please rejoin.")
		end
	end
	return saved
end

function DataService.start()
	if started then
		return
	end
	started = true
	serverSessionId = HttpService:GenerateGUID(false)
	if RunService:IsStudio() then
		usingMockStore = true
		store = mockStore()
		print("[Starforge] Studio: DataService using in-memory mock store (no real persistence)")
	else
		store = DataStoreService:GetDataStore(DataSchema.StoreName)
	end

	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(loadPlayer, player)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(loadPlayer, player)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		DataService.savePlayer(player, true)
		records[player] = nil
		local registry = playerStates()
		if registry ~= nil then
			registry.remove(player)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for player, record in pairs(records) do
				if record.loaded then
					task.spawn(DataService.savePlayer, player, false)
				end
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for player, record in pairs(records) do
			if record.loaded then
				pending += 1
				task.spawn(function()
					DataService.savePlayer(player, true)
					pending -= 1
				end)
			end
		end
		local deadline = os.clock() + BIND_TO_CLOSE_WAIT_SECONDS
		while pending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)

	print("[Starforge] DataService ready (session-locked DataStore persistence)")
end

return DataService

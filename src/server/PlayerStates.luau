--!strict
-- In-memory player-state registry (T6, agent-board #437): the seam
-- between the server services that read/mutate Types.PlayerState
-- (economy tick, upgrades, roll) and persistence. DataStore (T8) owns
-- loading/saving and replaces the default state via register() once a
-- save loads; until then EconomyService registers a fresh default on
-- join so the loop is playable, and registerIfAbsent keeps parallel
-- services from wiping each other's state. Revisions increase
-- monotonically per player within a session so clients can drop stale
-- StateSync pushes (Types.StateSync). No DataModel dependencies: keys
-- are Player instances on the server, plain values in Lune tests.

-- Mirrors Types.SessionInfo (agent-board #526): transient, server-
-- computed, never persisted. Partial updates merge field by field so
-- DataService (offline quote) and EconomyService (friend boost) can
-- each own their half without clobbering the other.
export type SessionInfo = {
	offlineAmount: number,
	offlineCreditedSeconds: number,
	offlineElapsedSeconds: number,
	offlineCapHours: number,
	offlineRateFraction: number,
	friendCount: number,
	friendBoostPercent: number,
}

-- Partial form for setSession merges: every field optional, so callers
-- update only their half with full SessionInfo field checking and no
-- type escape (agent-board #529).
export type PartialSessionInfo = {
	offlineAmount: number?,
	offlineCreditedSeconds: number?,
	offlineElapsedSeconds: number?,
	offlineCapHours: number?,
	offlineRateFraction: number?,
	friendCount: number?,
	friendBoostPercent: number?,
}

export type StateSyncPayload = {
	state: any,
	serverTime: number,
	revision: number,
	session: SessionInfo?,
}

type Entry = {
	state: any,
	revision: number,
	session: SessionInfo?,
}

local entries: { [any]: Entry } = {}

local PlayerStates = {}

-- Register (or replace, e.g. DataStore load landing) a player's state.
-- Replacement keeps the revision counter running so pushes stay
-- monotonic across the swap.
function PlayerStates.register(key: any, state: any)
	local existing = entries[key]
	entries[key] = {
		state = state,
		revision = if existing then existing.revision else 0,
		-- Session info set before the save loaded (friend boost) or by
		-- the load itself (offline quote) survives registration.
		session = if existing then existing.session else nil,
	}
end

-- Merge transient session fields (see SessionInfo above). Creates a
-- session-only entry when the save has not loaded yet; get() still
-- returns nil and syncPayload still returns nil until register()
-- lands a state, so no service can progress a pre-load default.
function PlayerStates.setSession(key: any, fields: PartialSessionInfo)
	local existing = entries[key]
	local entry: Entry = if existing then existing else { state = nil, revision = 0, session = nil }
	entries[key] = entry
	local existingSession = entry.session
	local session: SessionInfo = if existingSession
		then existingSession
		else {
			offlineAmount = 0,
			offlineCreditedSeconds = 0,
			offlineElapsedSeconds = 0,
			offlineCapHours = 0,
			offlineRateFraction = 0,
			friendCount = 0,
			friendBoostPercent = 0,
		}
	entry.session = session
	if fields.offlineAmount ~= nil then
		session.offlineAmount = fields.offlineAmount
	end
	if fields.offlineCreditedSeconds ~= nil then
		session.offlineCreditedSeconds = fields.offlineCreditedSeconds
	end
	if fields.offlineElapsedSeconds ~= nil then
		session.offlineElapsedSeconds = fields.offlineElapsedSeconds
	end
	if fields.offlineCapHours ~= nil then
		session.offlineCapHours = fields.offlineCapHours
	end
	if fields.offlineRateFraction ~= nil then
		session.offlineRateFraction = fields.offlineRateFraction
	end
	if fields.friendCount ~= nil then
		session.friendCount = fields.friendCount
	end
	if fields.friendBoostPercent ~= nil then
		session.friendBoostPercent = fields.friendBoostPercent
	end
end

function PlayerStates.session(key: any): SessionInfo?
	local entry = entries[key]
	return if entry then entry.session else nil
end

-- Register only when nothing is registered yet. Returns true when this
-- call registered. Join handlers use this so whichever service runs
-- first wins and later defaults never overwrite live progress.
function PlayerStates.registerIfAbsent(key: any, state: any): boolean
	local existing = entries[key]
	if existing ~= nil and existing.state ~= nil then
		return false
	end
	entries[key] = {
		state = state,
		revision = if existing then existing.revision else 0,
		session = if existing then existing.session else nil,
	}
	return true
end

function PlayerStates.get(key: any): any
	local entry = entries[key]
	return if entry then entry.state else nil
end

function PlayerStates.remove(key: any)
	entries[key] = nil
end

function PlayerStates.revision(key: any): number
	local entry = entries[key]
	return if entry then entry.revision else 0
end

-- Mark the state changed; returns the new revision for the push that
-- follows. Unknown keys bump nothing and return 0.
function PlayerStates.bumpRevision(key: any): number
	local entry = entries[key]
	if entry == nil then
		return 0
	end
	entry.revision += 1
	return entry.revision
end

-- Types.StateSync payload for GetState responses and StateSync pushes.
-- serverTime is supplied by the caller (server clock only).
function PlayerStates.syncPayload(key: any, serverTime: number): StateSyncPayload?
	local entry = entries[key]
	if entry == nil or entry.state == nil then
		return nil
	end
	return {
		state = entry.state,
		serverTime = serverTime,
		revision = entry.revision,
		session = entry.session,
	}
end

-- Visit every registered (key, state) with a loaded state (session-only
-- entries are skipped). Keys are snapshotted first so a callback may
-- register/remove without disturbing the iteration.
function PlayerStates.forEach(callback: (key: any, state: any) -> ())
	local keys = {}
	for key in pairs(entries) do
		table.insert(keys, key)
	end
	for _, key in ipairs(keys) do
		local entry = entries[key]
		if entry ~= nil and entry.state ~= nil then
			callback(key, entry.state)
		end
	end
end

return PlayerStates

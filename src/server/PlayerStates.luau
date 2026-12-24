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

export type StateSyncPayload = {
	state: any,
	serverTime: number,
	revision: number,
	offlineEarnings: { amount: number, creditedSeconds: number }?,
}

type Entry = {
	state: any,
	revision: number,
	offlineEarnings: { amount: number, creditedSeconds: number }?,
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
	}
end

-- Register only when nothing is registered yet. Returns true when this
-- call registered. Join handlers use this so whichever service runs
-- first wins and later defaults never overwrite live progress.
function PlayerStates.registerIfAbsent(key: any, state: any): boolean
	if entries[key] ~= nil then
		return false
	end
	entries[key] = { state = state, revision = 0 }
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

-- Record the offline earnings credited on load (#525) so the first
-- sync payloads can drive the Welcome Back modal. Server-set only;
-- the amount was already credited, the client CLAIM just dismisses.
function PlayerStates.setOfflineEarnings(key: any, amount: number, creditedSeconds: number)
	local entry = entries[key]
	if entry ~= nil and amount > 0 then
		entry.offlineEarnings = { amount = amount, creditedSeconds = creditedSeconds }
	end
end

-- Types.StateSync payload for GetState responses and StateSync pushes.
-- serverTime is supplied by the caller (server clock only).
function PlayerStates.syncPayload(key: any, serverTime: number): StateSyncPayload?
	local entry = entries[key]
	if entry == nil then
		return nil
	end
	return {
		state = entry.state,
		serverTime = serverTime,
		revision = entry.revision,
		offlineEarnings = entry.offlineEarnings,
	}
end

-- Visit every registered (key, state). Keys are snapshotted first so a
-- callback may register/remove without disturbing the iteration.
function PlayerStates.forEach(callback: (key: any, state: any) -> ())
	local keys = {}
	for key in pairs(entries) do
		table.insert(keys, key)
	end
	for _, key in ipairs(keys) do
		local entry = entries[key]
		if entry ~= nil then
			callback(key, entry.state)
		end
	end
end

return PlayerStates

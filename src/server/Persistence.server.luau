--!strict
-- Persistence entry point (T8, agent-board #438): starts DataService,
-- which loads each player's save under a session lock on join,
-- autosaves, and saves + releases the lock on leave / server close.
-- Kept separate from init.server.luau so the wiring is one line and
-- DataService stays a require-able module for other services
-- (isLoaded / getState / savePlayer).

local DataService = require(script.Parent:WaitForChild("DataService"))

DataService.start()

-- Dedicated entry point. No local pawn, UI, hotkeys, or probe grants.
local config = require("config")
assert(config.dedicated, "SharedXPPoolServer expected its own config.lua")
print(string.format("[SharedXPPoolServer] starting dedicated pool, rate %.2f every %d ms\n",
    config.catch_up_rate, config.poll_interval_ms))
local pool = require("pool")
if not pool.start() then
    print("[SharedXPPoolServer] startup failed. Check UE4SS game-thread support.\n")
end

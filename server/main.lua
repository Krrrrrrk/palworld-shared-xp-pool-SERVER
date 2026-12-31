-- Dedicated entry point. No local pawn, UI, hotkeys, or probe grants.
local config = require("config")
assert(config.dedicated, "SharedXPPoolServer expected its own config.lua")
print("[SharedXPPoolServer] 1.0.2 player class and XP/level checks enabled\n")
local pool = require("pool")
if config.audit_only then
    print("[SharedXPPoolServer] AUDIT ONLY - no XP grants\n")
    config.watch_totals = true
    pool.set_paused(true)
else
    print(string.format("[SharedXPPoolServer] starting dedicated pool, rate %.2f every %d ms\n",
        config.catch_up_rate, config.poll_interval_ms))
end
if not pool.start() then
    print("[SharedXPPoolServer] startup failed. Check UE4SS game-thread support.\n")
end

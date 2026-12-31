-- Dedicated defaults. Changes require a rebuild and a new package version.
return {
    dedicated = true,
    catch_up_rate = 0.25,  -- fraction of the remaining XP gap per check
    poll_interval_ms = 1000,
    verbose = false,
    watch_totals = false,
    audit_only = false,    -- true logs player totals and disables all grants
}

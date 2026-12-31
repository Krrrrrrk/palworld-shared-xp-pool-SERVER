-- Everybody in the world sits at the same XP total.
--
-- Every tick: read everyone, find the highest total, move the rest toward it.
-- Catching up a returning player and sharing during play are the same
-- operation, and a tick where everybody is level does nothing at all.
--
-- Three things the rule depends on, all enforced below:
--
--   * the payout must reach only its recipient, or the top moves every time it
--     is approached and the mod chases it forever
--   * a reading outside what the game can produce is a bad read, not somebody
--     owed the entire pool and not a new top for everybody to chase
--   * a payout has to be seen landing, or the pool pays the same gap forever
--
-- The design this replaced, and why, is in the README.

local config = require("config")
local players = require("players")
local later = require("later")

local pool = {}

-- Beyond 80's default player cap is 953,216,111. This ceiling alone
-- cannot separate Pal and player XP, so validate the actor and level too.
--
-- It is the half the "XP does not go down" rule was missing, and the worse
-- half: a bad reading that is too small costs one player one payout, while a
-- bad reading that is too large is taken as the top, everybody is paid up to
-- it, and by the next tick that invented XP is real and nothing can take it
-- back.
local MAX_CREDIBLE_EXP = 1000000000

-- Ticks of a reading being refused before saying it is not going away, and
-- ticks of paying somebody without their total moving before giving up on
-- them. Both are small; both only need to outlast one bad instant.
local PERSISTENT_REFUSALS, STUCK_AFTER = 5, 3

-- key -> last total accepted. A sanity check, not arithmetic.
local last_seen = {}

-- key -> consecutive readings refused, for saying so once rather than each tick.
local refusals = {}

-- key -> { at = the total they were on when we paid them, misses = ticks since
-- that has not moved }. Cleared the moment it does move.
local landing = {}

-- key -> consecutive ticks their reading has been accepted while connected.
--
-- A player who has just joined can read 0, or some placeholder, until their
-- save finishes loading. Trusted too early, that placeholder is a gap the pool
-- pays into, and when the real total arrives that XP is either overwritten or
-- stacked on top of it. Two readings -- what this used to wait for -- is one
-- second, which a slow join outlasts easily. About ten seconds does not.
local sightings = {}
local JOIN_SETTLE_TICKS = math.max(2,
    math.ceil(10000 / math.max(1, config.poll_interval_ms or 1000)))

local running, paused, refused = false, false, false
local last_unreadable = 0
local last_count = nil
local world = nil

-- Everything above is true of one loaded world and nothing else.
local function forget()
    last_seen, refusals, landing, sightings = {}, {}, {}, {}
    refused, last_unreadable = false, 0
end

-- Whether anything is being remembered about the world that was loaded.
-- Nothing is in the menu or through a load screen, which is exactly when the
-- world object changes most.
local function remembering()
    return next(last_seen) ~= nil
        or next(refusals) ~= nil
        or next(landing) ~= nil
end

-- The Lua state outlives a loaded world: going to the main menu and loading a
-- different save leaves every baseline describing somewhere else, and the same
-- player legitimately back at a lower total. Without this they would be
-- refused for the rest of the session under the rule below.
local function world_changed()
    local id = players.world_id()
    if id == nil or id == world then return false end

    local changed = world ~= nil
    world = id
    return changed
end

-- A refused reading does not become the new baseline, and that is the whole
-- point of keeping one. If a bad reading could lower it, the same bad reading
-- is believed one tick later and the player is paid the entire pool on top of
-- the XP they actually have. Nothing lowers a baseline while a world is
-- loaded: refusing to pay somebody is recoverable, inventing XP in a live
-- world is not.
local function refuse(character, key, why)
    local n = (refusals[key] or 0) + 1
    refusals[key] = n

    if n == 1 then
        print(string.format("[SharedXPPool] %s %s -- ignoring it\n",
            players.name(character), why))
    elseif n == PERSISTENT_REFUSALS then
        print(string.format(
            "[SharedXPPool] %s skipped %d checks in a row. Will retry automatically."
            .. " If this persists, check the first warning and server XP curve.\n",
            players.name(character), n))
    end
end

-- One entry per connected player: { key, character, total, trusted }.
--
-- `total` is nil when they cannot be read. Untrusted entries are recorded and
-- otherwise ignored -- they neither set the top nor receive anything.
local function read(connected)
    local seen, unreadable = {}, 0
    -- During reconnect two pawns can briefly have the same ID. Neither
    -- should set the target, advance the timer twice or receive a double grant.
    local present, keys, counts = {}, {}, {}
    for i, character in ipairs(connected) do
        local key = players.key(character)
        keys[i] = key
        if key then counts[key] = (counts[key] or 0) + 1 end
    end

    for i, character in ipairs(connected) do
        local key = keys[i]
        local total = key and counts[key] == 1 and players.exp(character) or nil
        local trusted = false
        local reason
        if total then
            if total < 0 or total ~= math.floor(total) or total > MAX_CREDIBLE_EXP then
                reason = "out-of-range XP " .. tostring(total)
            elseif last_seen[key] and total < last_seen[key] then
                reason = string.format("read %s xp, below the %s seen before",
                    tostring(total), tostring(last_seen[key]))
            else
                local verified, why = players.level_check(character, total)
                if not verified then reason = why or "unverified player XP" end
            end
        end

        if not total then
            unreadable = unreadable + 1
        elseif reason then
            refuse(character, key, reason)
        else
            present[key] = true
            -- Not until the reading has held for a while: see JOIN_SETTLE_TICKS.
            -- Held means unchanged. A placeholder that is replaced by the real
            -- total starts the wait again rather than being trusted because it
            -- happened to last long enough.
            local previous = sightings[key] or 0
            local n = previous + 1
            if previous <= JOIN_SETTLE_TICKS and last_seen[key] ~= total then n = 1 end
            sightings[key] = n
            if n == 1 and config.verbose then
                print(string.format(
                    "[SharedXPPool] %s is here with %s xp -- sharing with them once"
                    .. " that has held for %d ticks\n",
                    players.name(character), tostring(total), JOIN_SETTLE_TICKS))
            end
            trusted = n > JOIN_SETTLE_TICKS
            last_seen[key] = total
            refusals[key] = nil
        end

        seen[#seen + 1] = {
            key = key, character = character, total = total, trusted = trusted, rejected = reason,
        }
    end

    -- Somebody who left starts over when they come back: rejoining loads
    -- their save again, placeholder and all.
    for key in pairs(sightings) do
        if not present[key] then sightings[key] = nil end
    end

    return seen, unreadable
end

-- Did the last tick's payouts land?
--
-- players.grant checks the first payout of a session and no others, which
-- leaves the rest of it unwatched: a call that stops moving XP -- a recipient
-- the game will not take past CharacterMaxLevel, a patch that turns the
-- function into a no-op that does not raise -- would have the pool paying the
-- same gap every second forever, logging it every time, and changing nothing.
--
-- This costs no extra reads, because the next tick reads everybody anyway.
local function check_landing(seen)
    for _, p in ipairs(seen) do
        local watch = landing[p.key]
        if watch and p.trusted then
            if p.total > watch.at then
                landing[p.key] = nil
            else
                watch.misses = watch.misses + 1
                if watch.misses == STUCK_AFTER then
                    print(string.format(
                        "[SharedXPPool] %s has been paid %d times without their total"
                        .. " moving -- not paying them again until it does\n",
                        players.name(p.character), watch.misses))
                end
            end
        end
    end
end

local function stuck(key)
    local watch = landing[key]
    return watch ~= nil and watch.misses >= STUCK_AFTER
end

-- Keep the total they were on when the first unlanded payout went out, so a
-- run of payouts is judged against where it started rather than each other.
local function watch_landing(p)
    if not landing[p.key] then
        landing[p.key] = { at = p.total, misses = 0 }
    end
end

local function highest(seen)
    local top = nil
    for _, p in ipairs(seen) do
        if p.trusted and (not top or p.total > top) then top = p.total end
    end
    return top
end

-- The smallest payout worth making.
--
-- A minimum has always been here; it was 1, which is the smallest and so the
-- slowest possible. At 0.25 every gap of seven or less rounds down to it, so
-- ten XP of mining reached the other player one point per second for ten
-- seconds -- correct, and unpleasant to watch.
--
-- The fraction is still the mechanism. This only decides how the last stretch
-- lands: a gap smaller than one early-game action closes at once rather than
-- trickling. Twenty-five is about that size -- a kill is 5-12, a capture 39 --
-- and at level 60, where a level costs 670,000, it is far below anything the
-- fraction produces and never comes into play.
local MIN_STEP = 25

-- A fraction of the gap, because a fixed amount that suits level 10 is a
-- rounding error at level 60. Never below MIN_STEP, or the last few points
-- creep; never above the gap, or a rate over 1 overshoots the top -- which is
-- also what keeps the minimum from overshooting.
local function step(gap, rate)
    local owed = math.floor(gap * rate)
    if owed < MIN_STEP then owed = MIN_STEP end
    if owed > gap then owed = gap end
    return owed
end

local last_report
local function report(seen)
    local parts = {}
    for _, p in ipairs(seen) do
        local status = p.trusted and "verified" or "settling"
        if p.rejected or not p.total then status = "rejected" end
        parts[#parts + 1] = players.name(p.character)
            .. " level=" .. tostring(players.level(p.character) or "?")
            .. " xp=" .. tostring(p.total or "?") .. " " .. status
    end
    local line = table.concat(parts, "  ")
    if line ~= last_report then
        print("[SharedXPPool] watch  " .. line .. "\n")
        last_report = line
    end
end

local function tick()
    -- Before the early return below, because a world can be swapped while
    -- nobody is connected -- which is in fact the usual way to do it.
    --
    -- A change on its own means nothing. Measured in game: the world object
    -- changes twice between launching the game and the main menu, and once
    -- more on entering a world, and then stays put for the rest of the
    -- session. Only a change with something to throw away is worth acting on,
    -- and saying "forgetting everything" three times before a single player
    -- has been read is both alarming and untrue.
    if world_changed() and remembering() then
        forget()
        print("[SharedXPPool] a different world is loaded -- forgetting"
            .. " everything read in the last one\n")
    end

    local connected = players.connected()
    if config.dedicated and #connected ~= last_count then
        last_count = #connected
        print(string.format("[SharedXPPoolServer] %d player(s) in play\n", last_count))
    end
    if #connected == 0 then
        last_report = nil
        sightings = {}
        return
    end

    -- Alone, there is nobody to share with, and the most common way to play is
    -- a host on their own. Reading them every second anyway is game-object
    -- access for nothing. Nothing is lost by skipping it: XP only goes up, so
    -- the baseline stays safe, and whoever joins next is watched from scratch,
    -- the host included, so a stale count can never vouch for a rejoin.
    if #connected < 2 and not config.watch_totals then
        sightings = {}
        return
    end

    local seen, unreadable = read(connected)

    -- Somebody unreadable is left alone rather than guessed at. The next tick
    -- that reads them brings them up.
    if unreadable > 0 and unreadable ~= last_unreadable then
        print(string.format(
            "[SharedXPPool] %d player(s) unreadable, skipping them until that changes\n",
            unreadable))
    end
    last_unreadable = unreadable

    if config.watch_totals then report(seen) end
    if paused or config.audit_only then return end

    -- After the pause check: nothing is being paid while paused, so a payout
    -- still waiting to be seen landing should not run out of patience there.
    check_landing(seen)

    local rate = config.catch_up_rate or 0
    if rate <= 0 or #connected < 2 then return end

    local top = highest(seen)
    if not top then return end

    -- Refusing beats looping: without a precise payout there is nothing safe to
    -- do, because a payout that reaches bystanders moves the top.
    if players.precise_payout() == false then
        if not refused then
            refused = true
            print("[SharedXPPool] the precise payout does not work on this build,"
                .. " so nothing will be shared -- see the README\n")
        end
        return
    end

    local paid, given = 0, 0
    for _, p in ipairs(seen) do
        local gap = (p.trusted and not stuck(p.key)) and (top - p.total) or 0
        if gap > 0 then
            local owed = step(gap, rate)
            if players.grant(p.character, owed, p.key) then
                watch_landing(p)
                paid, given = paid + 1, given + owed
                if config.verbose or owed >= 100000 then
                    print(string.format("[SharedXPPool] recipient=%s before=%s target=%s requested=%s\n",
                        players.name(p.character), tostring(p.total), tostring(top), tostring(owed)))
                end
            end
        end
    end

    if paid > 0 and not config.verbose then
        print(string.format("[SharedXPPool] %d player(s), %s total xp requested\n",
            paid, tostring(given)))
    end
end

local schedule

local function run()
    if not running then return end

    -- Never let a bad tick kill the loop; a mod that stops silently is
    -- worse than one that logs and carries on.
    local ok, err = pcall(tick)
    if not ok then
        print("[SharedXPPool] tick failed: " .. tostring(err) .. "\n")
    end

    schedule()
end

-- On the game thread, never ExecuteWithDelay's async one: see later.lua for the
-- crash that cost. Each check schedules the next only once it has finished, so
-- a long load screen delays checks rather than piling them up.
--
-- Outside the tick's pcall, so a failure here would end the loop without a
-- word; it gets its own, and says so if the loop has stopped.
schedule = function()
    local ok, scheduled = pcall(later.after, config.poll_interval_ms, run)
    if ok and scheduled then return true end
    running = false
    print("[SharedXPPool] could not schedule the next check"
        .. (ok and "" or (": " .. tostring(scheduled)))
        .. " -- sharing has stopped\n")
    return false
end

-- Pausing stops payouts, not reading. Nothing accumulates while paused, because
-- nothing is differential.
function pool.set_paused(value)
    paused = value and true or false
    print(paused
        and "[SharedXPPool] sharing PAUSED -- still watching, paying nobody\n"
        or "[SharedXPPool] sharing RESUMED\n")
    return paused
end

function pool.toggle_paused()
    return pool.set_paused(not paused)
end

function pool.is_paused()
    return paused
end

function pool.start()
    -- later says why when it cannot; there is nothing safe to do instead.
    if not later.available() then
        later.on_game_thread(function() end)
        return false
    end
    running = true
    if not schedule() then return false end
    print(string.format("[SharedXPPool] %s, checking every %d ms\n",
        config.audit_only and "audit active" or "sharing active", config.poll_interval_ms))
    return true
end

-- Exposed for the tests, which drive ticks directly instead of waiting.
pool.tick = tick
pool.JOIN_SETTLE_TICKS = JOIN_SETTLE_TICKS

return pool

-- Run against the scripts extracted from the Workshop ZIP by test_server.py.
local scripts = assert(os.getenv("SERVER_SCRIPTS")) .. "/"
local fake = dofile("mod/tests/fake_ue4ss.lua")
local report = print
local passed = 0

local function test(name, body)
    for _, m in ipairs({"pool", "later", "config", "players", "probe", "UEHelpers"}) do
        package.loaded[m] = nil
    end
    package.path = scripts .. "?.lua"
    local state = fake.reset({})
    fake.install()
    fake.without("Key", "RegisterKeyBind")
    package.preload.UEHelpers = nil
    local function tick(n)
        for _ = 1, n do
            assert(fake.run_delayed() == 1, "expected a single scheduled check")
            fake.advance(1)
        end
        assert(not state.off_thread_access, state.off_thread_access)
        assert(not table.concat(state.output):find("tick failed"), table.concat(state.output))
    end
    local function start()
        dofile(scripts .. "main.lua")
        assert(not next(state.keybinds) and not package.loaded.probe)
    end
    body(state, start, tick)
    assert(state.sphere_calls == 0)
    passed = passed + 1
    report("  ok    " .. name)
end

local function world(state)
    state.init_game_state_hook(fake.param({GameState = fake.game_state()}))
end

test("empty startup, no local controller or helper, two remote players", function(s, start, tick)
    start()
    tick(5)
    world(s)
    tick(4)
    local a = fake.add_player("A", 2000)
    tick(30)
    assert(s.exp_reads == 0)
    local b = fake.add_player("B", 1000)
    tick(10)
    assert(#s.grants == 0)
    tick(1)
    assert(b._exp == 1250 and a._exp == 2000)
    tick(30)
    assert(a._exp == 2000 and b._exp == 2000)
    assert(table.concat(s.output):find("paying via AddExpValue_forPlayerParty_Server"))
end)

test("late load via GameInstance, without InitGameState or key input", function(s, start, tick)
    fake.without("RegisterInitGameStatePostHook")
    local find, scans = FindFirstOf, 0
    FindFirstOf = function(class)
        if class ~= "GameInstance" then return find(class) end
        scans = scans + 1
        local function valid() return true end
        return {IsValid = valid, GetWorld = function()
            return {IsValid = valid, GameState = fake.game_state()}
        end}
    end
    fake.add_player("A", 800)
    local b = fake.add_player("B", 790)
    start()
    tick(15)
    assert(b._exp == 800 and scans == 1)
end)

test("empty server clears join trust before simultaneous reconnect", function(s, start, tick)
    start()
    world(s)
    local a, b = fake.add_player("A", 500), fake.add_player("B", 500)
    tick(15)
    s.players = {}
    tick(2)
    s.players = {a, b}
    a._exp = 1000
    tick(10)
    assert(b._exp == 500)
    tick(1)
    assert(b._exp == 625)
end)

test("a placeholder replaced on the first eligible tick restarts the wait", function(s, start, tick)
    start()
    world(s)
    fake.add_player("A", 1000)
    local b = fake.add_player("B", 0)
    tick(10)
    b._exp = 500
    tick(10)
    assert(#s.grants == 0)
    tick(1)
    assert(b._exp == 625)
end)

test("unready or duplicate IDs cannot set the target or receive XP", function(s, start, tick)
    start()
    world(s)
    local a, b = fake.add_player("A", 1000), fake.add_player("B", 500)
    local c = fake.add_player("C", 9000)
    local saved = c.GetPlayerState
    c.GetPlayerState = function() return nil end
    b._index = 0
    tick(15)
    assert(#s.grants == 0)
    c.GetPlayerState = saved
    b._index, c._index = 2, 2
    tick(15)
    assert(#s.grants == 0)
    s.players = {a, b}
    tick(11)
    assert(#s.grants == 1 and b._exp == 625)
end)

test("a mount cannot replace a trusted rider or poison the dismount reading", function(s, start, tick)
    start()
    world(s)
    local rider = fake.add_player("Rider", 56000000)
    local friend = fake.add_player("Friend", 56000000)
    tick(12)
    local reads = s.exp_reads

    -- Same controller and player ID, different pawn. XP can go either way.
    local mount = setmetatable({
        _mount = true, _exp = 153000000,
        GetAddress = function() return 0x5000 end,
    }, { __index = rider })
    rider._pawn = mount
    tick(30)
    mount._exp = 100
    tick(12)
    assert(s.exp_reads == reads and #s.grants == 0)
    assert(table.concat(s.output):find("skipped unverified or non%-player pawn"))

    friend._exp = friend._exp + 400
    rider._pawn = nil
    tick(10)
    assert(#s.grants == 0)
    tick(1)
    assert(#s.grants == 1 and s.grants[1].character == rider and s.grants[1].amount == 100)
    assert(not table.concat(s.output):find("seen before"))
end)

test("a bad XP and level pair cannot set the target, even after joining", function(s, start, tick)
    start()
    world(s)
    s.level_for_xp = function(xp)
        if xp >= 147605313 then return 89 end
        return 81
    end
    local a = fake.add_player("A", 56000000, 81)
    local b = fake.add_player("B", 56000000, 81)
    tick(12)
    b._exp = 153000000
    tick(15)
    assert(#s.grants == 0 and table.concat(s.output):find("player curve level 89"))
    b._exp = 56000400
    tick(11)
    assert(a._exp == 56000100)
end)

test("a missing player class blocks reads and grants until it resolves", function(s, start, tick)
    start()
    world(s)
    local cls = s.player_class
    s.player_class = nil
    fake.add_player("A", 2000)
    local b = fake.add_player("B", 1000)
    tick(12)
    assert(s.exp_reads == 0 and #s.grants == 0)
    s.player_class = cls
    tick(20)
    assert(b._exp > 1000)
end)

test("the selected identity and pawn are checked again before paying", function(s, start, tick)
    start()
    world(s)
    local p = fake.add_player("P", 1000)
    local other = fake.add_player("Other", 1000)
    tick(12)
    local players = require("players")
    local key = assert(players.key(p))
    assert(not players.grant(other, 100, key))
    p._pawn = other
    assert(not players.grant(p, 100, key))
    assert(#s.grants == 0)
end)

test("audit reports verified totals and never pays, even after resume", function(s, start, tick)
    require("config").audit_only = true
    start()
    world(s)
    fake.add_player("A", 2000)
    local b = fake.add_player("B", 1000)
    tick(12)
    require("pool").set_paused(false)
    tick(20)
    assert(table.concat(s.output):find("B level=2 xp=1000 verified"))
    assert(#s.grants == 0 and b._exp == 1000)
end)

test("a failed payout closes the route until a new map initializes", function(s, start, tick)
    start()
    world(s)
    fake.add_player("A", 300)
    local b = fake.add_player("B", 200)
    s.grants_land = false
    tick(20)
    assert(#s.grants == 1 and b._exp == 200)
    s.load_map_hook()
    s.world_id = s.world_id + 1
    s.grants_land = true
    world(s)
    tick(15)
    assert(b._exp == 300)
end)

test("no scheduler means no grants", function(s, start)
    fake.without("ExecuteInGameThread", "ExecuteInGameThreadWithDelay")
    start()
    assert(#s.delayed == 0 and table.concat(s.output):find("startup failed"))
end)

report(passed .. " dedicated tests passed")

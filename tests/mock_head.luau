-- Mocked VISE environment + small game model for scripts/sleep_mod.luau (run with tests/run.sh)
local G, T, handlers, unloaders, listeners, queue, logs, calls
local function reset()
    G = { clock = 1573199176, slept = 1573199176 - 100 * 3600, cached = 0, cash = 1000, hp = 60, maxhp = 200, inveh = true, seat = "ped",
          speed = 0, car = true, wanted = 0, mission = false, faded = false, pos = { 0, 0, 0 }, prompt = nil, press = false, group = nil, pick = 0,
          notices = {}, plugin = true, qerr = nil, serr = nil, sdies = false, blips = {}, nblip = 0, char = 0xD058819F, lag = 1.0, lang = "en", skipAt = nil, skipped = 0, phone = false,
          mate = nil, other = 1573199176 - 60 * 3600, oerr = nil, bond = 40, bondmax = 100, bondlag = 0.3, bonds = 0 }
    G.cached = G.slept
    T, handlers, unloaders, listeners, queue, logs, calls = 0, {}, {}, {}, {}, {}, {}
end
local PED, VEH = string.rep("P", 16), string.rep("V", 16)
local MPED, VEH2, NONE = string.rep("M", 16), string.rep("W", 16), string.rep("\0", 16)
-- G.mate: nil = far away / not loaded, "car" = passenger, "foot" = next to the car, "other" = in another car, "dead" = dead in the car,
-- "left" = got out, the game still names the car, "self" = the game names the player
local simClock
-- real joaat, except for the fade: its id must have the high bit set to cover the sign conversion
local function joaat(s)
    if s == "sleep_mod_fade" then return 0xC0000001 end
    local h = 0
    for i = 1, #s do
        h = (h + string.byte(string.lower(s), i)) % 2^32
        h = (h + bit32.lshift(h, 10)) % 2^32
        h = bit32.bxor(h, bit32.rshift(h, 6))
    end
    h = (h + bit32.lshift(h, 3)) % 2^32
    h = bit32.bxor(h, bit32.rshift(h, 11))
    return (h + bit32.lshift(h, 15)) % 2^32
end
assert(joaat("en") == 0x08659ED8 and joaat("de") == 0x64CB58DA, "joaat")
local N = {
    ["LOCALIZATION::GET_CURRENT_LANGUAGE"] = { "->u32", function() return joaat(assert(G.lang, "native missing")) end },
    ["PLAYER::GET_PLAYER_INDEX"] = { "->i32", function() return 0 end },
    ["PLAYER::_GET_PLAYER_CHARACTER_HASH"] = { "i32->u32", function() return G.char end },
    ["PLAYER::_GET_PARTNER_PED"] = { "->h", function() return G.mate == "self" and PED or G.mate and MPED or NONE end },
    ["PLAYER::_GET_RELATIONSHIP_VALUE"] = { "->f32", function()
        if G.bondAt and T >= G.bondAt then G.bond = math.min(G.bond + 2.5, math.max(G.bond, G.bondmax)) G.bondAt = nil end
        return assert(G.bond, "value missing")
    end },
    ["PLAYER::_ADD_RELATIONSHIP_SCRIPT_EVENT"] = { "u32,u32->", function(kind, event)
        assert(kind == 0x671ED41D and event == 0xCA10042F, "kind, event")
        assert(not G.faded, "relationship boost on a black screen") G.bonds += 1 G.bondAt = T + G.bondlag end },
    ["STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS"] = { "->b", function() return false end },
    ["CAMERA::IS_SCREEN_FADED_IN"] = { "->b", function() return not G.faded end },
    ["CAMERA::IS_SCREEN_FADED_OUT"] = { "->b", function() return G.faded end },
    ["ANIMSCENE::_IS_CUTSCENE_PLAYING"] = { "->b", function() return false end },
    ["ENTITY::GET_ENTITY_MODEL"] = { "h->u64", function() return "0x00000000DEADBEEF" end },
    ["VEHICLE::IS_THIS_MODEL_A_CAR"] = { "u64->b", function(m) assert(m == "0x00000000DEADBEEF") return G.car end },
    ["PLAYER::PLAYER_PED_ID"] = { "->h", function() return PED end },
    ["PED::IS_PED_DEAD_OR_DYING"] = { "h,b->b", function(p) if p == MPED then return G.mate == "dead" end return G.dead == true end },
    ["PED::IS_PED_IN_ANY_VEHICLE"] = { "h,b,b,b->b", function(p) if p == MPED then return G.mate ~= "foot" and G.mate ~= "left" end return G.inveh end },
    ["PED::GET_VEHICLE_PED_IS_USING"] = { "h,b->h", function(p) if p == MPED then return G.mate == "other" and VEH2 or G.mate == "foot" and NONE or VEH end return VEH end },
    ["ENTITY::GET_ENTITY_SPEED"] = { "h->f32", function() return G.speed end },
    ["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = { "h,i32->h", function(_, s) assert(s == -1) return G.seat == "ped" and PED or string.rep("X", 16) end },
    ["ENTITY::IS_ENTITY_IN_WATER"] = { "h->b", function() return false end },
    ["PLAYER::GET_PLAYER_WANTED_LEVEL"] = { "h->i32", function() return G.wanted end },
    ["ENTITY::GET_ENTITY_COORDS"] = { "h,b->v3", function() return G.pos[1], G.pos[2], G.pos[3] end },
    ["CLOCK::GET_CLOCK_HOURS"] = { "->i32", function() return (G.clock // 3600) % 24 end },
    ["CLOCK::GET_CLOCK_MINUTES"] = { "->i32", function() return (G.clock // 60) % 60 end },
    ["CLOCK::ADD_TO_CLOCK_TIME"] = { "i32,i32,i32->", function(h, m, s) assert(G.faded, "time skip without a black screen") G.sim = G.clock G.skipAt = T + G.lag G.skipped += h * 60 + m G.clock += h * 3600 + m * 60 + s end },
    ["CAMERA::_INITIATE_SCREEN_FADE_OUT"] = { "i32,i32,i32,i32,i32,b,i32,i32->", function(id, ms, r, g, b, x, o, z) assert(id >= -2^31 and id < 2^31 and z == 21 and o == 0 and x == false) G.faded, G.fid = true, id % 2^32 end },
    ["CAMERA::_REVOKE_SCREEN_FADE_OUT"] = { "u32,i32,i32->", function(id, ms, z) assert(id == G.fid and z == 21) G.faded = false end },
    ["VISE::_ADD_CASH"] = { "u32,i64->i64", function(b, d) assert(b == 0x545AA73A) G.cash += d return G.cash end },
    ["ENTITY::GET_ENTITY_MAX_HEALTH"] = { "h,b->i32", function() return G.maxhp end },
    ["ENTITY::GET_ENTITY_HEALTH"] = { "h->i32", function() return G.hp end },
    ["ENTITY::SET_ENTITY_HEALTH"] = { "h,i32,h,b,b->", function(_, v, n) assert(#n == 16) G.hp = v end },
    ["PED::_RESTORE_PED_STAMINA"] = { "h,f32->", function() G.stamina = true end },
    ["MAP::BLIP_ADD_FOR_COORDS"] = { "u32,v3->i32", function() G.nblip += 1 G.blips[G.nblip] = true return G.nblip end },
    ["MAP::_BLIP_SET_TEXT_BY_HASH"] = { "i32,u32->", function() end },
    ["MAP::DOES_BLIP_EXIST"] = { "i32->b", function(i) return G.blips[i] == true end },
    ["MAP::REMOVE_BLIP"] = { "buf->", function(b) G.blips[buffer.readi32(b, 0)] = nil end },
}
simClock = function() if G.skipAt and T < G.skipAt then return G.sim end return G.clock end
local function plugin(req)
    local id, op, ch = string.match(req, "^(%d+) ([pqs]) (%d+)$")
    assert(id, "request format: " .. tostring(req))
    id = tonumber(id)
    if not G.plugin then return end
    local res
    if op == "p" then res = { id = id, ok = true, version = "1.2.0" }
    elseif G.qerr or (op == "s" and G.serr and tonumber(ch) == G.char) then res = { id = id, ok = false, err = G.qerr or G.serr }
    elseif tonumber(ch) ~= G.char then
        assert(tonumber(ch) == (G.char == 0xD058819F and 0x072B3FF4 or 0xD058819F) and G.mate, "wrong character")
        if G.oerr == op then res = { id = id, ok = false, err = "recheck" }
        else
            if op == "s" then if G.serr == nil then assert(simClock() - G.slept < 600, "passenger before the driver") end G.other = simClock() end
            res = { id = id, ok = true, clock = simClock(), slept = G.other, cached = G.other, meal = 1 }
        end
    else
        if op == "s" then G.slept = simClock() G.cached = G.slept end
        res = { id = id, ok = true, clock = simClock(), slept = G.slept, cached = G.cached, meal = 1 }
    end
    table.insert(queue, res)
end
vise = {
    joaat = joaat,
    log = function(s) assert(#s <= 256, "log line too long") table.insert(logs, s) end,
    on_tick = function(f) table.insert(handlers, { f = f, at = 0 }) end,
    on_unload = function(f) table.insert(unloaders, f) end,
    wait = function(ms) coroutine.yield(ms) end,
    time = { clock = function() return 5000 + T end },
    native = { available = function() return true end, handle_valid = function(h) return type(h) == "string" and #h == 16 and h ~= NONE end,
        call = function(name, sig, ...) local n = N[name] assert(n, "unknown: " .. name) assert(n[1] == sig, name .. ": " .. sig) calls[name] = (calls[name] or 0) + 1 return n[2](...) end },
    events = { on = function(n, f) assert(n == "sleep_mod:res") table.insert(listeners, f) end,
        emit = function(n, p) assert(n == "sleep_mod:req") if G.sdies and string.find(p, " s ") then error("intentional abort") end plugin(p) end },
    story = { is_mission_active = function() return G.mission end },
    gameui = { phone = { is_open = function() return G.phone end },
        notice = function(k, t, b) assert(k == "toast") table.insert(G.notices, t .. ": " .. b) return 1 end,
        prompt = function(t) assert(G.prompt == nil, "duplicate prompt") G.prompt = t return 7 end,
        prompt_pressed = function() local p = G.press G.press = false return p end,
        prompt_hide = function() G.prompt = nil return true end,
        group = function(h, c) assert(h == nil and #c == 4) assert(G.group == nil, "duplicate menu") G.group = c return 9 end,
        group_poll = function() local p = G.pick G.pick = 0 return p end,
        group_close = function() G.group = nil return true end,
        text_key_release = function() return true end,
        text_key = function(s) G.pin = s return 5 end, map = {
            row_add = function(n, o)
                assert(n == "sleep_mod_motels" and o.label == "Motels")
                if o.image ~= nil then
                    assert(o.image == "sleep_mod/motel.png" and o.glyph == true)
                    if G.noicon then return false, "invalid_arg" end
                end
                G.row = o
                return 3
            end,
            style_add = function(_, o) G.style = o return 4 end } },
}
local function step(sec)
    local stop = T + sec
    while T < stop do
        T += 0.025
        G.clock += 0.025 * 12 -- 5 s per game minute
        G.clock = math.floor(G.clock * 1000 + 0.5) / 1000
        local q = queue queue = {}
        for _, r in ipairs(q) do r.clock = r.clock and math.floor(r.clock) for _, l in ipairs(listeners) do l(r) end end
        for _, h in ipairs(handlers) do
            if not h.dead and T >= h.at then
                if h.co == nil or coroutine.status(h.co) == "dead" then h.co = coroutine.create(h.f) end
                local ok, ms = coroutine.resume(h.co, 0.025)
                if not ok then h.dead = ms elseif coroutine.status(h.co) ~= "dead" then h.at = T + (ms or 0) / 1000 else h.at = 0 end
            end
        end
    end
end
local function mod()

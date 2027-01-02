-- sleep_mod.luau  (Sleep Mod 1.4.0)  --  GTA VI 1.0.2.1 story mode, VISE >= 1.1.0
--
-- Sleep in a parked car or in a motel. Afterwards the "Tired" status is gone.
--   Car:   stop as the driver, wait a moment -> prompt "Sleep in car" (a bit later if you are not tired)
--   Motel: walk up to a motel -> prompt "Sleep in motel", costs MOTEL_PRICE
--   If Jason and Lucia both sit in the car, both are rested and their relationship gets better.
--   Then as with a bed: "Sleep until Morning / Noon / Evening / Night", change the alarm with X / Y
--
-- Needs plugins/sleep_mod.asi (sets the time of the last sleep; Luau can only read memory).
-- Without the plugin the script does nothing.

local CFG = {
    LANG              = "auto", -- "auto" = language of the game, or fixed: "en", "de"
    CAR_STILL_S       = 2.0,   -- how long the car has to stand still before the prompt shows up
    CAR_STILL_RESTED_S = 6.0,  -- the same while awake for less than CAR_RESTED_H, so it stays away at traffic lights
    CAR_RESTED_H      = 16,    -- hours (you get tired at 48 h)
    MOTEL_PRICE       = 120,   -- dollars from the bank account
    MOTEL_RADIUS      = 40.0,  -- metres around the motel position (horizontal)
    MOTEL_HEIGHT      = 20.0,  -- metres of height difference
    MOTEL_PINS        = true,  -- mark motels on the map
    -- wake-up times as with the game's beds: hour, minute (morning, noon, evening, night)
    WAKE              = { { 7, 0 }, { 12, 30 }, { 18, 0 }, { 0, 1 } },
    MENU_TIMEOUT_S    = 20,    -- after the last button press
    BOND_PAUSE_H      = 12,    -- game hours between two relationship boosts (the game does the same), 0 = no pause
}

-- Everything the player sees. To add a language: copy a block, translate it, keep the % placeholders.
-- The key is the two-letter language code. Log lines stay English.
local TEXT = {
    en = {
        wake = { "Morning", "Noon", "Evening", "Night" },
        car_prompt = "Sleep in car",
        car_prompt_both = "Sleep in car together",
        motel_prompt = "Sleep in motel ($%d)",
        sleep_until = "Sleep until %s (%02d:%02d)",
        set_alarm = "Set alarm to %s",
        back = "Back",
        cant_sleep = "Can't sleep",
        err_hold = "The game has paused tiredness right now (e.g. a mission).",
        err_heap = "The game is still loading.",
        err_other = "The sleep record can't be read right now.",
        no_money = "A room costs $%d. You don't have enough in the bank.",
        pay_failed = "The payment did not go through.",
        failed_title = "Slept badly",
        failed = "You are still tired.",
        refunded = "The room was refunded.",
        rested_title = "Well rested",
        rested = "Slept %d h %02d min. You are no longer tired.",
        rested_both = "Slept %d h %02d min. Jason and Lucia are no longer tired.",
        mate_failed = "%s is not rested.",
        bond_up = "Your relationship got better.",
        bond_same = "Your relationship stays the same for now.",
        bond_wait = "Next relationship boost in %d h.",
        pin = "%s: sleep $%d",
    },
    de = {
        wake = { "Morgen", "Mittag", "Abend", "Nacht" },
        car_prompt = "Im Auto schlafen",
        car_prompt_both = "Zusammen im Auto schlafen",
        motel_prompt = "Im Motel schlafen ($%d)",
        sleep_until = "Schlafen bis %s (%02d:%02d)",
        set_alarm = "Wecker auf %s",
        back = "Zurück",
        cant_sleep = "Schlafen nicht möglich",
        err_hold = "Das Spiel hat Müdigkeit gerade angehalten (z. B. Mission).",
        err_heap = "Das Spiel lädt noch.",
        err_other = "Der Schlaf-Datensatz ist gerade nicht lesbar.",
        no_money = "Ein Zimmer kostet $%d. Dein Konto reicht nicht.",
        pay_failed = "Die Zahlung ging nicht durch.",
        failed_title = "Schlecht geschlafen",
        failed = "Die Müdigkeit ist geblieben.",
        refunded = "Das Zimmer wurde erstattet.",
        rested_title = "Ausgeschlafen",
        rested = "%d Std. %02d Min. geschlafen. Müdigkeit ist weg.",
        rested_both = "%d Std. %02d Min. geschlafen. Jason und Lucia sind ausgeruht.",
        mate_failed = "%s ist nicht ausgeruht.",
        bond_up = "Eure Beziehung ist besser geworden.",
        bond_same = "Eure Beziehung bleibt vorerst gleich.",
        bond_wait = "Nächster Beziehungsboost in %d Std.",
        pin = "%s: Schlafen $%d",
    },
}

-- Interior positions from the game data (source: ViceHook interiorlabels.h, MIT).
local MOTELS = {
    { name = "Big Day Motel",      { -2806.3, 4514.1, 24.3 }, { -2787.2, 4520.0, 24.2 }, { -2783.2, 4535.2, 24.3 }, { -2781.2, 4542.9, 24.4 } },
    { name = "Grayson Motel",      { -4238.5, 7337.8, 51.9 } },
    { name = "Manatee Motel",      { -3027.9, -4114.1, 2.9 }, { -3018.1, -4118.7, 2.9 } },
    { name = "Plaza Island Motel", { -5151.7, -3125.2, 3.9 } },
    { name = "Sky Veranda Motel",  { -4951.9, -3525.6, 4.4 } },
    { name = "Starlet Motel",      { -5350.5, 3502.2, 67.0 }, { -5366.1, 3489.6, 67.0 }, { -5357.3, 3473.7, 67.0 }, { -5349.9, 3460.4, 67.0 },
                                   { -5339.3, 3441.4, 67.0 }, { -5338.9, 3504.7, 67.0 }, { -5325.6, 3443.1, 67.0 } },
    { name = "Sunlite Motel",      { 1914.7, 415.5, 7.7 } },
    { name = "Sunrise Motel",      { -947.4, -930.3, 3.2 } },
    { name = "Velvet Palm Motel",  { -1139.6, -971.8, 2.4 } },
}

local BANK = 0x545AA73A             -- account for VISE::_ADD_CASH (delta 0 only reads)
local SAFEHOUSE_STYLE = 0xFA79D23F  -- BLIP_STYLE_SAFEHOUSE
local MOTEL_ICON = "sleep_mod/motel.png" -- inside scripts/; only its shape is used, the game colours it
local FADE_ID, FADE_ARG = vise.joaat("sleep_mod_fade"), 21 -- 21: the value the game scripts always pass
local NO_ENTITY = string.rep("\0", 16)
local LEADS = { [0x072B3FF4] = "Jason", [0xD058819F] = "Lucia" }
local MATE = { [0x072B3FF4] = 0xD058819F, [0xD058819F] = 0x072B3FF4 } -- the other one
-- What the game scripts report when the two get intimate at a safehouse. The game decides how much it
-- counts and keeps the value within the limits of the story.
local BOND_KIND, BOND_EVENT = vise.joaat("smallgain"), vise.joaat("safehouseintimacy")
local TIRED_S = 48 * 3600

local function clock() return vise.time.clock() end -- real seconds, including waits

local plug = { ready = false, nextPing = 0.0, warned = false }
local rest = { char = 0, awake = nil, nextAsk = 0.0, err = nil }
local still = 0.0
local prompt = { id = nil, text = nil }
local groupId = nil
local faded, fadeLimit = false, 0.0
local cooldown = 0.0
local bondAt = nil -- game clock of the last relationship boost
local pins = { ids = {}, texts = {}, style = nil, nextTry = 0.0 }
local logged = {}
local L = TEXT.en -- active language, see updateLang

local function log(text) vise.log("sleep_mod: " .. text) end
local function once(key, text)
    if not logged[key] then logged[key] = true; log(text) end
end

---------------------------------------------------------------- Calls

local function call(name, sig, ...)
    local r = table.pack(pcall(vise.native.call, name, sig, ...))
    if not r[1] then
        once("native " .. name, name .. " failed: " .. tostring(r[2]))
        return nil, tostring(r[2])
    end
    return table.unpack(r, 2, r.n)
end

-- The game reports its language as the joaat hash of the language code. Unknown ones get English.
local function updateLang()
    if CFG.LANG ~= "auto" then
        if TEXT[CFG.LANG] then
            L = TEXT[CFG.LANG]
            return
        end
        once("lang", "CFG.LANG " .. tostring(CFG.LANG) .. " is unknown, using the language of the game")
    end
    local game, code = call("LOCALIZATION::GET_CURRENT_LANGUAGE", "->u32"), "en"
    for c in pairs(TEXT) do
        if game == vise.joaat(c) then code = c end
    end
    L = TEXT[code]
    once("game language " .. tostring(game), string.format("game language %s -> %s", type(game) == "number" and string.format("0x%08X", game) or "unknown", code))
end

-- vise.gameui.*: value, or nil and the reason
local function ui(name, ...)
    local g = vise.gameui
    local f = type(g) == "table" and g[name] or nil
    if type(f) ~= "function" then return nil, "not available" end
    local ok, v, err = pcall(f, ...)
    if not ok then return nil, tostring(v) end
    if v == nil or v == false then return nil, err and tostring(err) or nil end
    return v
end

local function notice(title, body, seconds)
    local id, err = ui("notice", "toast", title, body, nil, seconds or 6)
    if not id then log("notice not shown (" .. tostring(err) .. "): " .. title .. " - " .. body) end
end

---------------------------------------------------------------- Plugin

local reqId, answers = 0, {}
vise.events.on("sleep_mod:res", function(res)
    if type(res) == "table" and type(res.id) == "number" then answers[res.id] = res end
end)

-- Call only from a tick; waits for the answer.
local function ask(op, char, timeout)
    reqId += 1
    local id, limit = reqId, clock() + timeout
    answers = {}
    vise.events.emit("sleep_mod:req", string.format("%d %s %d", id, op, char or 0))
    while answers[id] == nil and clock() < limit do vise.wait(50) end
    local res = answers[id]
    answers = {}
    if res == nil then return nil, "no answer" end
    if res.ok ~= true then return nil, tostring(res.err) end
    return res
end

---------------------------------------------------------------- Situation

local function character()
    local index = call("PLAYER::GET_PLAYER_INDEX", "->i32")
    if type(index) ~= "number" then return nil end
    local hash = call("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", index)
    return LEADS[hash] and hash or nil
end

local function blocked()
    if call("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS", "->b") ~= false then return true end
    if call("CAMERA::IS_SCREEN_FADED_IN", "->b") ~= true then return true end
    if call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") ~= false then return true end
    local ok, mission, why = pcall(vise.story.is_mission_active)
    if not ok or mission == nil then
        once("mission", "mission state not readable, sleeping stays off: " .. tostring(ok and why or mission))
        return true
    end
    if mission then return true end
    local phone = vise.gameui and vise.gameui.phone
    if type(phone) == "table" and type(phone.is_open) == "function" then
        local okP, open = pcall(phone.is_open)
        if okP and open == true then return true end
    end
    return false
end

local function nearMotel(x, y, z)
    local best, bestD = nil, CFG.MOTEL_RADIUS * CFG.MOTEL_RADIUS
    for _, m in ipairs(MOTELS) do
        for _, p in ipairs(m) do
            local dx, dy = x - p[1], y - p[2]
            local d = dx * dx + dy * dy
            if d <= bestD and math.abs(z - p[3]) <= CFG.MOTEL_HEIGHT then best, bestD = m, d end
        end
    end
    return best
end

local function isCar(veh)
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    if model == nil then return false end
    local car = call("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", model)
    if car ~= true then once("model " .. tostring(model), "vehicle " .. tostring(model) .. " is not a car: not offered") end
    return car == true
end

-- Does the other main character sit in this vehicle?
local function mateIn(veh, ped)
    local mate = call("PLAYER::_GET_PARTNER_PED", "->h")
    return vise.native.handle_valid(mate) and mate ~= ped
        and call("PED::IS_PED_DEAD_OR_DYING", "h,b->b", mate, true) == false
        and call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", mate, false, false, false) == true
        and call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", mate, false) == veh
end

-- { kind = "car"|"motel", ped, veh?, mate?, motel? } or nil; dt is only used for the standing time
local function situation(dt)
    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if not vise.native.handle_valid(ped) or call("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true) ~= false then
        still = 0.0
        return nil
    end
    local inVeh = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    if inVeh == true then
        local veh = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
        local speed = vise.native.handle_valid(veh) and call("ENTITY::GET_ENTITY_SPEED", "h->f32", veh) or nil
        if type(speed) ~= "number" or speed > 0.3 then
            still = 0.0
            return nil
        end
        still += dt
        if still < CFG.CAR_STILL_S or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, -1) ~= ped
            or call("ENTITY::IS_ENTITY_IN_WATER", "h->b", veh) ~= false
            or call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped) ~= 0
            or not isCar(veh) or blocked() then
            return nil
        end
        return { kind = "car", ped = ped, veh = veh, mate = mateIn(veh, ped) }
    end
    still = 0.0
    if inVeh ~= false then return nil end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil end
    local motel = nearMotel(x, y, z)
    if motel == nil or call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped) ~= 0 or blocked() then return nil end
    return { kind = "motel", ped = ped, motel = motel }
end

---------------------------------------------------------------- Prompt and menu

local function promptHide()
    if prompt.id ~= nil then ui("prompt_hide", prompt.id) end
    prompt.id, prompt.text = nil, nil
end

local function promptShow(text)
    if prompt.id ~= nil and prompt.text == text then return end
    promptHide()
    local id, err = ui("prompt", text)
    if type(id) == "number" then
        prompt.id, prompt.text = id, text
    else
        once("prompt", "prompt not possible: " .. tostring(err))
    end
end

local function groupClose()
    if groupId ~= nil then ui("group_close", groupId) end
    groupId = nil
end

local function gameTime()
    local h = call("CLOCK::GET_CLOCK_HOURS", "->i32")
    local m = call("CLOCK::GET_CLOCK_MINUTES", "->i32")
    if type(h) ~= "number" or type(m) ~= "number" then return nil end
    return h, m
end

-- Minutes until the alarm and its time of day. Same rule as the game (shared f_4F59DA): if the
-- alarm falls into the current hour, you sleep until the next full hour.
local function wakeFor(index, h, m)
    local wh, wm = CFG.WAKE[index][1], CFG.WAKE[index][2]
    if wh == h then wh, wm = (h + 1) % 24, 0 end
    return (wh * 60 + wm - (h * 60 + m)) % 1440, wh, wm
end

-- Preselection by time of day as with a bed (shared, state "Alarm")
local function defaultWake(h)
    if h >= 15 and h < 18 then return 4 end
    if h >= 9 and h < 15 then return 3 end
    if h >= 3 and h < 9 then return 2 end
    return 1
end

-- 1..4, or nil on timeout, driving off or an error
local function pollRows(where, rows)
    local id, err = ui("group", nil, rows)
    if type(id) ~= "number" then
        log("menu not possible: " .. tostring(err))
        return nil
    end
    groupId = id
    local limit, result = clock() + CFG.MENU_TIMEOUT_S, nil
    while clock() < limit do
        vise.wait(0)
        local pick, perr = ui("group_poll", id)
        if type(pick) ~= "number" then
            if perr then log("menu closed: " .. perr) end
            break
        end
        if pick > 0 then
            result = pick
            break
        end
        if where.kind == "car" then
            local speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", where.veh)
            if type(speed) ~= "number" or speed > 1.0 then break end
        end
    end
    groupClose()
    return result
end

-- Sleep duration in minutes or nil. VISE binds the rows to A, X, Y, B; this keeps "Back" on B.
local function choose(where)
    local h, m = gameTime()
    if h == nil then return nil end
    local index, count = defaultWake(h), #CFG.WAKE
    vise.wait(300) -- the press on the prompt must not select the first row right away
    while true do
        h, m = gameTime()
        if h == nil then return nil end
        local _, wh, wm = wakeFor(index, h, m)
        local later, earlier = index % count + 1, (index - 2) % count + 1
        local pick = pollRows(where, {
            string.format(L.sleep_until, L.wake[index], wh, wm),
            string.format(L.set_alarm, L.wake[later]),
            string.format(L.set_alarm, L.wake[earlier]),
            L.back,
        })
        if pick == 1 then
            h, m = gameTime() -- the clock kept running while the menu was open
            if h == nil then return nil end
            return (wakeFor(index, h, m))
        elseif pick == 2 then
            index = later
        elseif pick == 3 then
            index = earlier
        else
            return nil
        end
        vise.wait(250) -- let the button be released before the same row shows up again
    end
end

---------------------------------------------------------------- Sleeping

local function fadeOut()
    faded, fadeLimit = true, clock() + 40
    call("CAMERA::_INITIATE_SCREEN_FADE_OUT", "i32,i32,i32,i32,i32,b,i32,i32->",
        FADE_ID >= 0x80000000 and FADE_ID - 0x100000000 or FADE_ID, 1000, 0, 0, 0, false, 0, FADE_ARG)
end
local function fadeIn(ms)
    if not faded then return end
    faded = false
    call("CAMERA::_REVOKE_SCREEN_FADE_OUT", "u32,i32,i32->", FADE_ID, ms, FADE_ARG)
end

local function bank(delta)
    local balance = call("VISE::_ADD_CASH", "u32,i64->i64", BANK, delta)
    return type(balance) == "number" and balance >= 0 and balance or nil
end

-- Relationship boost after sleeping next to each other; returns the sentence for the notice
local function bond(now)
    local since = bondAt and now - bondAt or nil -- negative after loading an older save
    if since and since >= 0 and since < CFG.BOND_PAUSE_H * 3600 then
        log(string.format("relationship: last boost %.1f h ago, pause is %d h", since / 3600, CFG.BOND_PAUSE_H))
        return string.format(L.bond_wait, math.ceil(CFG.BOND_PAUSE_H - since / 3600))
    end
    local before, err = call("PLAYER::_GET_RELATIONSHIP_VALUE", "->f32")
    if type(before) == "number" then
        local _
        _, err = call("PLAYER::_ADD_RELATIONSHIP_SCRIPT_EVENT", "u32,u32->", BOND_KIND, BOND_EVENT)
    end
    if type(before) ~= "number" or err then
        log("relationship: no boost (" .. tostring(err or "value not readable") .. ")")
        return nil
    end
    local value, limit = before, clock() + 2
    while value <= before and clock() < limit do
        vise.wait(100)
        value = call("PLAYER::_GET_RELATIONSHIP_VALUE", "->f32") or before
    end
    log(string.format("relationship: %.2f -> %.2f", before, value))
    if value <= before then return L.bond_same end -- at the maximum, or the story allows no more right now
    bondAt = now
    return L.bond_up
end

local function report(char, place, before, check)
    log(string.format("%s, %s: awake %.1f h before, now %.1f h (list) / %.1f h (game), clock +%.1f h -> %s",
        LEADS[char], place,
        (before.clock - before.slept) / 3600, (check.clock - check.slept) / 3600, (check.clock - check.cached) / 3600,
        (check.clock - before.clock) / 3600,
        check.clock - check.cached < TIRED_S and "no longer tired" or "STILL TIRED"))
end

local function sleep(where, minutes)
    local char = character()
    if char == nil then return end
    local mate = where.mate and MATE[char] or nil
    local mateBefore = mate and ask("q", mate, 10) or nil
    -- the record must be reachable before paying and skipping time
    local before, err = ask("q", char, 10)
    if before == nil then
        log("did not sleep, plugin reports: " .. tostring(err))
        notice(L.cant_sleep, err == "hold" and L.err_hold or err == "heap" and L.err_heap or L.err_other)
        return
    end
    local paid = false
    if where.kind == "motel" then
        local balance = bank(0)
        if balance == nil or balance < CFG.MOTEL_PRICE then
            notice(where.motel.name, string.format(L.no_money, CFG.MOTEL_PRICE))
            return
        end
        if bank(-CFG.MOTEL_PRICE) == nil then
            notice(where.motel.name, L.pay_failed)
            return
        end
        paid = true
    end

    fadeOut()
    local limit = clock() + 3
    while clock() < limit and call("CAMERA::IS_SCREEN_FADED_OUT", "->b") ~= true do vise.wait(100) end

    local _, skipErr = call("CLOCK::ADD_TO_CLOCK_TIME", "i32,i32,i32->", minutes // 60, minutes % 60, 0)
    local after, sleepErr = nil, skipErr
    if skipErr == nil then
        -- Let the time skip reach the simulation first, then set the time of the last sleep.
        local target = before.clock + minutes * 60 - 300
        limit = clock() + 8
        vise.wait(1500)
        while clock() < limit do
            local q = ask("q", char, 9)
            if q ~= nil and q.clock >= target then break end
            vise.wait(500)
        end
        after, sleepErr = ask("s", char, 9)
        if after == nil then
            -- in case the game pauses the simulation on a black screen: fade in and try again
            fadeIn(1500)
            vise.wait(2000)
            after, sleepErr = ask("s", char, 9)
        end
    end

    if after ~= nil and where.kind == "motel" then
        local ped = call("PLAYER::PLAYER_PED_ID", "->h")
        if vise.native.handle_valid(ped) then
            local max = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h,b->i32", ped, false)
            local hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
            if type(max) == "number" and type(hp) == "number" and hp > 0 and max > hp then
                call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", ped, max, NO_ENTITY, false, false)
            end
            call("PED::_RESTORE_PED_STAMINA", "h,f32->", ped, 100.0)
        end
    end
    if after == nil and paid then bank(CFG.MOTEL_PRICE) end

    local mateAfter, mateErr = nil, nil
    if after ~= nil and mate then
        mateAfter, mateErr = ask("s", mate, 9)
        if mateAfter == nil then log(LEADS[mate] .. ": time of the last sleep not set: " .. tostring(mateErr)) end
    end

    fadeIn(1500)
    if after == nil then
        log("time of the last sleep not set: " .. tostring(sleepErr))
        notice(L.failed_title, L.failed .. (paid and " " .. L.refunded or ""))
        return
    end
    local body = string.format(mateAfter and L.rested_both or L.rested, minutes // 60, minutes % 60)
    if mate then
        if mateAfter == nil then body ..= " " .. string.format(L.mate_failed, LEADS[mate]) end
        local text = bond(after.clock)
        if text then body ..= " " .. text end
    end
    notice(L.rested_title, body, mate and 9 or 6)

    -- Cross-check: did the game take over the value?
    vise.wait(4000)
    local check, checkErr = ask("q", char, 10)
    if check == nil then
        log("cross-check not possible: " .. tostring(checkErr))
    else
        report(char, where.kind == "car" and "car" or where.motel.name, before, check)
    end
    if mateAfter ~= nil then
        check, checkErr = ask("q", mate, 10)
        if check == nil then
            log("cross-check not possible for " .. LEADS[mate] .. ": " .. tostring(checkErr))
        else
            report(mate, "car", mateBefore or mateAfter, check)
        end
    end
end

---------------------------------------------------------------- Map

local function pinsClear()
    for _, id in ipairs(pins.ids) do
        if call("MAP::DOES_BLIP_EXIST", "i32->b", id) == true then
            local b = buffer.create(4)
            buffer.writei32(b, 0, id)
            call("MAP::REMOVE_BLIP", "buf->", b)
        end
    end
    for _, h in ipairs(pins.texts) do ui("text_key_release", h) end
    pins.ids, pins.texts = {}, {}
end

local function pinsBuild()
    pinsClear()
    updateLang()
    if pins.style == nil then
        local map = vise.gameui and vise.gameui.map
        local ok, style = pcall(function()
            -- entry in the map's list; without the picture the game shows it with an empty icon
            local row, err = map.row_add("sleep_mod_motels", { label = "Motels", image = MOTEL_ICON, glyph = true })
            if not row then
                once("icon", "motel icon not usable (" .. tostring(err) .. "): scripts/" .. MOTEL_ICON .. " missing?")
                row = map.row_add("sleep_mod_motels", { label = "Motels" })
            end
            return map.style_add("sleep_mod_motel", { parent = SAFEHOUSE_STYLE, category = row or nil, sprite_color = 0x7FB2FF })
        end)
        pins.style = ok and type(style) == "number" and style or SAFEHOUSE_STYLE
    end
    for _, m in ipairs(MOTELS) do
        local id = call("MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", pins.style, m[1][1], m[1][2], m[1][3])
        if type(id) == "number" and id ~= 0 then
            table.insert(pins.ids, id)
            local h = ui("text_key", string.format(L.pin, m.name, CFG.MOTEL_PRICE))
            if type(h) == "number" then
                table.insert(pins.texts, h)
                call("MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", id, h)
            end
        end
    end
    log(string.format("%d of %d motels on the map", #pins.ids, #MOTELS))
end

---------------------------------------------------------------- Main loop

local nextLook, lastLook, where = 0.0, clock(), nil

vise.on_tick(function()
    local now = clock()
    if not vise.native.available() then return end

    if not plug.ready then
        if now < plug.nextPing then return end
        local res, err = ask("p", 0, 3)
        plug.ready = res ~= nil
        plug.nextPing = clock() + 30
        if res ~= nil then
            log("plugin " .. tostring(res.version) .. " found")
        elseif not plug.warned then
            plug.warned = true
            log("plugin does not answer (" .. tostring(err) .. "): plugins/sleep_mod.asi missing, wrong game build, or game not restarted since installing")
        end
        return
    end

    if where ~= nil and prompt.id ~= nil then
        local pressed, err = ui("prompt_pressed", prompt.id)
        if pressed == true then
            local here = where
            promptHide()
            local minutes = choose(here)
            local again = minutes ~= nil and situation(0) or nil -- check the situation again right before sleeping
            if minutes ~= nil and again ~= nil and again.kind == here.kind and again.motel == here.motel then
                sleep(again, minutes)
                rest.awake = nil
            end
            where, cooldown, rest.nextAsk = nil, clock() + 5, 0.0
            return
        elseif err then
            prompt.id, prompt.text = nil, nil -- dropped by the game (e.g. loading): create it again
        end
    end

    if now < nextLook then return end
    local step = math.min(now - lastLook, 1.0)
    lastLook, nextLook = now, now + 0.25

    if CFG.MOTEL_PINS and now >= pins.nextTry and call("CAMERA::IS_SCREEN_FADED_IN", "->b") == true then
        pins.nextTry = now + 5
        -- the pins are gone after loading a save
        if pins.ids[1] == nil or call("MAP::DOES_BLIP_EXIST", "i32->b", pins.ids[1]) == false then
            pins.nextTry = now + 15
            pinsBuild()
        end
    end

    where = now >= cooldown and situation(step) or nil
    if where == nil then
        promptHide()
        return
    end

    -- How long awake? Only ask if there is a place to sleep at all.
    local char = character()
    if char == nil then
        where = nil
        promptHide()
        return
    end
    if rest.char ~= char or now >= rest.nextAsk then
        updateLang()
        local res, err = ask("q", char, 10)
        rest.char, rest.nextAsk = char, clock() + 15
        rest.awake = res and (res.clock - res.slept) or nil
        if err and err ~= rest.err then log("sleep data not readable: " .. err) end
        rest.err = err
        where = situation(0) -- the situation may have changed while waiting
    end
    if where == nil or rest.awake == nil or (where.kind == "car" and still < CFG.CAR_STILL_RESTED_S and rest.awake < CFG.CAR_RESTED_H * 3600) then
        where = nil
        promptHide()
        return
    end
    promptShow(where.kind == "car" and (where.mate and L.car_prompt_both or L.car_prompt) or string.format(L.motel_prompt, CFG.MOTEL_PRICE))
end)

-- Safety net in its own tick: if the loop above hangs, the screen still fades back in
vise.on_tick(function()
    if faded and clock() > fadeLimit then
        log("screen fade cleared by timeout")
        fadeIn(500)
    end
end)

vise.on_unload(function(reason)
    if reason == "shutdown" then return end
    fadeIn(500)
    groupClose()
    promptHide()
    pinsClear()
end)

end
local failed, count = 0, 0
local function test(name, setup, body)
    reset()
    setup()
    count += 1
    local ok, err = pcall(function() mod() step(1) body() for i, h in ipairs(handlers) do if h.dead and not G.sdies then error("Handler " .. i .. ": " .. h.dead) end end end)
    print((ok and "ok      " or "FAILED  ") .. name .. (ok and "" or "\n        " .. tostring(err) .. "\n        " .. table.concat(logs, "\n        ")))
    if not ok then failed += 1 end
end
local function eq(a, b, w) if a ~= b then error((w or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function awakeH() return (G.clock - G.slept) / 3600 end
local function open() G.press = true step(0.8) return assert(G.group, "no menu") end
local function key(pick) G.pick = pick step(0.1) end
local function press(pick) local g = open() key(pick) return g end
local function at(h, m) G.clock = 1573171200 + h * 3600 + m * 60 G.slept = G.clock - 60 * 3600 G.cached = G.slept end -- 1573171200: 00:00
local WAKE = { Morning = 7 * 60, Noon = 12 * 60 + 30, Evening = 18 * 60, Night = 1 }
-- sets the alarm to the given name with X; returns the displayed time in minutes
local function alarm(name)
    for _ = 1, 4 do
        local n, wh, wm = string.match(G.group[1], "^Sleep until (%a+) %((%d%d):(%d%d)%)$")
        assert(n, G.group[1]) eq(G.group[4], "Back")
        if n == name then return tonumber(wh) * 60 + tonumber(wm) end
        local nextName = string.match(G.group[2], "^Set alarm to (%a+)$")
        key(2) step(0.4) assert(G.group, "menu gone after changing the alarm") assert(string.find(G.group[1], "until " .. nextName .. " ", 1, true), "X does not switch to " .. nextName)
    end
    error(name .. " not reachable")
end
local MOTEL = { -5300.0, 3450.0, 66.0 } -- next to the Starlet Motel
local function none() end
local function motel() G.inveh = false G.pos = MOTEL end

-- one night in the car and one failed night in the motel, all texts in the given language
local function speaks(lang)
    local de = lang == "de"
    at(22, 0) step(4) eq(G.prompt, de and "Im Auto schlafen" or "Sleep in car")
    local g = open() eq(g[1], de and "Schlafen bis Morgen (07:00)" or "Sleep until Morning (07:00)") eq(g[2], de and "Wecker auf Mittag" or "Set alarm to Noon")
    eq(g[3], de and "Wecker auf Nacht" or "Set alarm to Night") eq(g[4], de and "Zurück" or "Back")
    key(1) step(20) assert(string.find(G.notices[1], de and "^Ausgeschlafen: [89] Std%. %d%d Min%. geschlafen%. Müdigkeit ist weg%.$" or "^Well rested: Slept [89] h %d%d min%. You are no longer tired%.$"), G.notices[1])
    eq(G.pin, de and "Velvet Palm Motel: Schlafen $120" or "Velvet Palm Motel: sleep $120")
    motel() G.cash = 10 at(20, 0) step(6) eq(G.prompt, de and "Im Motel schlafen ($120)" or "Sleep in motel ($120)")
    press(1) step(3) assert(string.find(G.notices[2], de and "Dein Konto reicht nicht" or "enough in the bank"), G.notices[2])
    G.cash, G.serr = 1000, "write" step(6) press(1) step(20) eq(G.cash, 1000)
    eq(G.notices[3], de and "Schlecht geschlafen: Die Müdigkeit ist geblieben. Das Zimmer wurde erstattet." or "Slept badly: You are still tired. The room was refunded.")
    for i, r in ipairs({ "hold", "heap", "notfound" }) do
        G.qerr = nil step(20) open() G.qerr = r key(1) step(3)
        eq(G.notices[3 + i], de and "Schlafen nicht möglich: " .. ({ "Das Spiel hat Müdigkeit gerade angehalten (z. B. Mission).", "Das Spiel lädt noch.", "Der Schlaf-Datensatz ist gerade nicht lesbar." })[i]
            or "Can't sleep: " .. ({ "The game has paused tiredness right now (e.g. a mission).", "The game is still loading.", "The sleep record can't be read right now." })[i])
    end
end
-- two nights together in the car, then one where the passenger's record can't be written
local function speaksBoth(lang)
    local de = lang == "de"
    local both = de and "^Ausgeschlafen: %d+ Std%. %d%d Min%. geschlafen%. Jason und Lucia sind ausgeruht%. " or "^Well rested: Slept %d+ h %d%d min%. Jason and Lucia are no longer tired%. "
    G.mate = "car" at(22, 0) step(4) eq(G.prompt, de and "Zusammen im Auto schlafen" or "Sleep in car together")
    press(1) step(20) assert(string.find(G.notices[1], both .. (de and "Eure Beziehung ist besser geworden%.$" or "Your relationship got better%.$")), G.notices[1])
    step(10) press(1) step(20) assert(string.find(G.notices[2], both .. (de and "Nächster Beziehungsboost in %d+ Std%.$" or "Next relationship boost in %d+ h%.$")), G.notices[2])
    G.bondmax, G.oerr = 0, "s" at(22, 0) G.clock += 48 * 3600 G.slept += 48 * 3600 G.cached = G.slept step(20) press(1) step(20)
    assert(string.find(G.notices[3], de and "Müdigkeit ist weg%. Jason ist nicht ausgeruht%. Eure Beziehung bleibt vorerst gleich%.$" or "You are no longer tired%. Jason is not rested%. Your relationship stays the same for now%.$"), G.notices[3])
end
if FORCED == "auto" then
    for _, c in ipairs({ { "en", "en" }, { "de", "de" }, { "ru", "en" } }) do
        test("Language: game " .. c[1] .. " -> " .. c[2], function() G.lang = c[1] end, function() speaks(c[2]) assert(string.find(table.concat(logs, "|"), "game language 0x%x+ %-> " .. c[2])) end)
    end
    test("Language, both in the car: en", none, function() speaksBoth("en") end)
    test("Language, both in the car: de", function() G.lang = "de" end, function() speaksBoth("de") end)
    test("Language: game does not tell -> en", function() G.lang = nil end, function() speaks("en") end)
else
    local want = FORCED == "fr" and "de" or FORCED -- fr is not in the table: falls back to the game language
    test("Language: CFG.LANG " .. FORCED .. " -> " .. want, function() G.lang = FORCED == "de" and "en" or "de" end, function() speaks(want) end)
    print(string.format("%d tests, %d failures", count, failed))
    if failed > 0 then error("tests failed") end
    return
end

test("Car: prompt, sleep until morning, tiredness gone", function() at(22, 0) end, function()
    step(1) eq(G.prompt, nil, "too early:") step(3) eq(G.prompt, "Sleep in car")
    local g = press(1) eq(g[1], "Sleep until Morning (07:00)") eq(g[2], "Set alarm to Noon") eq(g[3], "Set alarm to Night") eq(g[4], "Back")
    step(20) assert(G.skipped >= 535 and G.skipped <= 540, G.skipped) eq(G.faded, false) assert(awakeH() < 1) eq(G.cash, 1000) eq(G.hp, 60)
    eq(#G.notices, 1) assert(string.find(G.notices[1], "Well rested: Slept 8 h %d%d min.")) assert(string.find(table.concat(logs, "|"), "no longer tired"))
    step(10) eq(G.prompt, "Sleep in car", "parked, can sleep again:")
end)
test("Car: rested character gets the prompt too, but not at a traffic light", function() G.slept = G.clock - 13 * 3600 end, function()
    step(3.5) eq(G.prompt, nil, "short stop:") G.speed = 8 step(1) G.speed = 0 step(4.5) eq(G.prompt, nil, "next short stop:")
    step(3) eq(G.prompt, "Sleep in car") press(1) step(20) assert(G.skipped > 0) assert(awakeH() < 1)
end)
test("Car: driving, passenger, not a car, wanted, mission, phone, dead", none, function()
    for _, c in ipairs({ { "speed", 5, 0 }, { "seat", "x", "ped" }, { "car", false, true }, { "wanted", 2, 0 }, { "mission", true, false }, { "phone", true, false }, { "dead", true, false } }) do
        G[c[1]] = c[2] step(5) eq(G.prompt, nil, c[1] .. ":") G[c[1]] = c[3] step(5) eq(G.prompt, "Sleep in car", c[1] .. " afterwards:")
    end
end)
test("Car: driving off closes the menu", none, function() step(4) G.press = true step(0.8) assert(G.group) G.speed = 8 step(0.5) eq(G.group, nil) step(3) eq(G.skipped, 0) eq(G.prompt, nil) end)
test("Back (B) and timeout", none, function() step(4) press(4) step(8) eq(G.skipped, 0) eq(G.faded, false) eq(G.prompt, "Sleep in car") G.press = true step(22) eq(G.group, nil) eq(G.skipped, 0) end)
test("Motel: until evening, payment, health", function() motel() at(20, 0) end, function()
    step(1) eq(G.prompt, "Sleep in motel ($120)") open() eq(alarm("Evening"), 18 * 60) key(1)
    step(20) local h = (G.clock / 3600) % 24 assert(h >= 18 and h < 18.2, h)
    eq(G.cash, 880) eq(G.hp, 200) eq(G.stamina, true) assert(awakeH() < 1) eq(G.faded, false)
end)
test("Preselection by time of day as with a bed", motel, function()
    step(1) for h = 0, 23 do at(h, 5) step(6) open()
        eq(string.match(G.group[1], "until (%a+)"), (h >= 15 and h < 18) and "Night" or (h >= 9 and h < 15) and "Evening" or (h >= 3 and h < 9) and "Noon" or "Morning", h .. " h:")
        key(4) step(6) end
end)
test("All four alarms at every hour: displayed time and wake-up time are right", function() motel() G.cash = 1e6 end, function()
    step(1) for h = 0, 23 do for name, want in WAKE do
        at(h, 10) step(6) open() local shown = alarm(name)
        eq(shown, if want // 60 == h then ((h + 1) % 24) * 60 else want, h .. " h " .. name .. ":")
        local day = G.skipped key(1) step(12)
        local skipped = G.skipped - day assert(skipped > 0 and skipped < 1440, skipped)
        local now = (G.clock // 60) % 1440 assert((now - shown) % 1440 <= 4, string.format("%d h %s: woke up at %d instead of %d", h, name, now, shown))
        assert(awakeH() < 1) eq(G.faded, false) step(6)
    end end
end)
test("Alarm backwards (Y), timeout counts from the last button press", function() at(22, 0) end, function()
    step(4) open() key(3) step(0.4) eq(string.match(G.group[1], "until (%a+)"), "Night") step(15) key(3) step(0.4) eq(string.match(G.group[1], "until (%a+)"), "Evening")
    step(15) assert(G.group) step(6) eq(G.group, nil) eq(G.skipped, 0)
end)
test("Driving off after changing the alarm: no sleep", none, function() step(4) open() key(2) G.speed = 8 step(1) eq(G.group, nil) step(2) eq(G.skipped, 0) end)
test("Motel: no money", function() motel() G.cash = 119 end, function() step(1) press(1) step(5) eq(G.cash, 119) eq(G.skipped, 0) eq(G.faded, false) assert(string.find(G.notices[1], "don't have enough")) end)
test("Motel: too far away / different height", function() motel() G.pos = { -5300, 3300, 66 } end, function() step(3) eq(G.prompt, nil) G.pos = { -5300, 3450, 20 } step(3) eq(G.prompt, nil) end)
test("Plugin reports hold before sleeping: nothing paid, no time skip", motel, function() step(1) G.press = true step(0.8) G.qerr = "hold" G.pick = 1 step(3) eq(G.cash, 1000) eq(G.skipped, 0) eq(G.faded, false) assert(string.find(G.notices[1], "paused")) end)
test("Write fails: money back, screen visible, honest notice", function() motel() G.serr = "write" end, function() step(1) press(1) step(20) eq(G.cash, 1000) eq(G.faded, false) assert(string.find(G.notices[1], "still tired.*refunded")) end)
test("Simulation never takes over the time skip: still not tired", function() G.lag = 1e9 end, function() step(4) press(1) step(30) eq(G.faded, false) assert(awakeH() < 48) end)
test("Plugin missing: idle", function() G.plugin = false end, function() step(40) eq(G.prompt, nil) eq(calls["PLAYER::PLAYER_PED_ID"], nil) assert(#logs == 1 and string.find(logs[1], "does not answer")) end)
test("Script aborts on a black screen: safety net fades in", function() G.sdies = true end, function() step(4) press(1) step(10) eq(G.faded, true) step(40) eq(G.faded, false) end)
test("Unload on a black screen", none, function() step(4) press(1) step(0.5) eq(G.faded, true) for _, f in ipairs(unloaders) do f("reload") end eq(G.faded, false) eq(G.prompt, nil) eq(next(G.blips), nil) end)
local function otherH() return (G.clock - G.other) / 3600 end
local function logHas(t) return string.find(table.concat(logs, "|"), t, 1, true) ~= nil end
for _, c in ipairs({ { 0xD058819F, "Lucia", "Jason" }, { 0x072B3FF4, "Jason", "Lucia" } }) do
    test("Both in the car, " .. c[2] .. " drives: both rested, one relationship boost", function() G.char = c[1] G.mate = "car" at(22, 0) end, function()
        step(4) eq(G.prompt, "Sleep in car together") press(1) step(25)
        assert(awakeH() < 1) assert(otherH() < 1, otherH()) eq(G.bonds, 1) eq(G.bond, 42.5) eq(#G.notices, 1) eq(G.faded, false)
        assert(logHas(c[2] .. ", car: awake 60.") and logHas(c[3] .. ", car: awake ") and logHas("relationship: 40.00 -> 42.50"))
        assert(not logHas("STILL TIRED"))
    end)
end
test("Partner not in this car (away, on foot, other car, dead, just left, player): only the driver sleeps", none, function()
    for _, m in ipairs({ false, "foot", "other", "dead", "left", "self" }) do
        G.mate = m or nil at(22, 0) local was = G.other step(20) eq(G.prompt, "Sleep in car", tostring(m) .. ":") press(1) step(25)
        assert(awakeH() < 1) eq(G.other, was, tostring(m) .. ":") eq(G.bonds, 0) assert(string.find(G.notices[#G.notices], "You are no longer tired.$"))
    end
end)
test("Partner gets in and out: prompt follows", none, function()
    step(4) eq(G.prompt, "Sleep in car") G.mate = "car" step(1) eq(G.prompt, "Sleep in car together") G.mate = "foot" step(1) eq(G.prompt, "Sleep in car")
end)
test("Motel with the partner around: as before, no boost", function() motel() G.mate = "foot" at(20, 0) end, function()
    local was = G.other step(1) eq(G.prompt, "Sleep in motel ($120)") press(1) step(25) assert(awakeH() < 1) eq(G.other, was) eq(G.bonds, 0) end)
test("Relationship boost: 12 game hours pause, again after that, older save", function() G.mate = "car" at(22, 0) end, function()
    step(4) press(1) step(20) eq(G.bonds, 1)
    local first = G.clock step(10) press(1) step(25) local gap = (G.clock - first) / 3600 assert(gap < 12, gap) eq(G.bonds, 1) assert(otherH() < 1) eq(tonumber(string.match(G.notices[2], "Next relationship boost in (%d+) h%.$")), math.ceil(12 - tonumber(string.match(table.concat(logs, "|"), "last boost ([%d.]+) h ago"))))
    step(10) press(1) step(25) eq(G.bonds, 1, "11 h later:") step(10) press(1) step(25) eq(G.bonds, 2, "16 h later:")
    G.clock -= 100 * 3600 G.slept = G.clock - 60 * 3600 G.cached = G.slept G.other = G.slept step(20) press(1) step(25) eq(G.bonds, 3)
end)
test("Relationship at the maximum: honest notice, no pause", function() G.mate = "car" G.bond = 100 end, function()
    step(4) press(1) step(20) eq(G.bond, 100) assert(string.find(G.notices[1], "stays the same for now.$")) step(10) press(1) step(25) eq(G.bonds, 2)
end)
test("Relationship value not readable: both rested, no event", function() G.mate = "car" G.bond = nil end, function()
    step(4) press(1) step(25) eq(G.bonds, 0) assert(awakeH() < 1 and otherH() < 1) assert(string.find(G.notices[1], "no longer tired.$")) assert(logHas("no boost"))
end)
test("Partner's record: reading or writing fails, the driver is rested anyway", function() G.mate = "car" G.oerr = "s" end, function()
    local was = G.other step(4) press(1) step(25) assert(awakeH() < 1) eq(G.other, was) eq(G.bonds, 1) assert(string.find(G.notices[1], "You are no longer tired. Jason is not rested. Your", 1, true), G.notices[1])
    G.oerr = "q" step(10) press(1) step(25) assert(otherH() < 1) assert(logHas("cross-check not possible for Jason"))
end)
test("Driver's record can't be written: nobody rested, no boost", function() G.mate = "car" G.serr = "write" end, function()
    local was = G.other step(4) press(1) step(25) eq(G.other, was) eq(G.bonds, 0) eq(G.faded, false) eq(G.notices[1], "Slept badly: You are still tired.")
end)
test("Map list: row with icon", none, function() step(2) eq(G.row.image, "sleep_mod/motel.png") eq(G.style.category, 3) for _, l in ipairs(logs) do assert(not string.find(l, "icon")) end end)
test("Map list: icon file missing, row stays", function() G.noicon = true end, function()
    step(2) assert(G.row, "no row") eq(G.row.image, nil) eq(G.row.glyph, nil) eq(G.style.category, 3) eq(G.nblip, 9)
    local n = 0 for _, l in ipairs(logs) do if string.find(l, "icon not usable", 1, true) then n += 1 end end eq(n, 1)
end)
test("Pins: 9 motels, recreated after loading", none, function() step(2) eq(G.nblip, 9) G.blips = {} step(20) eq(G.nblip, 18) step(60) eq(G.nblip, 18) end)
print(string.format("%d tests, %d failures", count, failed))
if failed > 0 then error("tests failed") end

MikSBT = { Components = {},
    Compatibility = { Client = { isForever = true } } }
dofile("API/RestrictedValue.lua")
for _, file in ipairs({ "Context", "Helpers", "SpellCatalog", "Mine",
    "Spells", "Classes/Paladin", "HealSpells", "Healing", "PaladinHealing", "Reader" }) do
    dofile("Combat/" .. file .. ".lua")
end
local Log = dofile("Components/CombatLogFilter.lua")
local Engine = dofile("Components/CombatEngine.lua")
local ns = MikSBT.CombatEngine
local now, timers, records, alerts, incoming = 0, {}, {}, {}, {}
local target, focus, mouseover, names, visible, pet = nil, nil, nil, {}, {}, false
local opaque = setmetatable({}, { __mode = "k" })
local function Amount()
    local value = setmetatable({}, {
        __add = function() error("added an opaque amount") end,
        __lt = function() error("ordered an opaque amount") end,
        __le = function() error("compared an opaque amount") end,
        __tostring = function() error("read an opaque amount") end,
    })
    opaque[value] = true
    return value
end
issecretvalue = function(value) return opaque[value] == true end
GetTime = function() return now end
GetLocale = function() return "ruRU" end
local function Unit(unit)
    if unit == "target" then return target end
    if unit == "focus" then return focus end
    if unit == "mouseover" then return mouseover end
    if unit == "pettarget" then return pet and target or nil end
    return unit
end
UnitExists = function(unit)
    unit = Unit(unit)
    return unit == "player" or (unit == "pet" and pet)
        or (unit ~= nil and visible[unit] == true)
end
UnitIsUnit = function(a, b)
    a, b = Unit(a), Unit(b)
    return a ~= nil and b ~= nil and a == b
end
-- A unit's name is a text, or a table of the two names the client gives for it.
UnitName = function(unit)
    local name = names[Unit(unit)]
    if type(name) == "table" then return name[1], name[2] end
    return name
end
UnitGUID = function(unit)
    if UnitExists(unit) then return "Player-" .. Unit(unit) end
end
UnitCanAssist = function(_, unit) return UnitExists(unit) and Unit(unit) ~= "enemy" end
Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
UnitIsPlayer = function(unit) return unit == "player" end
UnitIsDead = function() return false end
UnitClass = function() return "Paladin", "PALADIN" end
UnitHealthMax = function() return 1000 end
GetWeaponEnchantInfo = function() return true, 10000, 0, 283 end
Enum = { CombatLogMessageOrder = { Newest = 0, Oldest = 1 },
    PlayerSwingType = { MainHand = 0, OffHand = 1, Ranged = 2 } }
C_EventUtils = { IsEventValid = function() return true end }
C_Timer = {
    After = function(delay, callback)
        timers[#timers + 1] = { at = now + delay, callback = callback }
    end,
    NewTicker = function() return { Cancel = function() end } end,
}
CreateFrame = function() return {
    RegisterEvent = function() end, RegisterUnitEvent = function() end,
    UnregisterAllEvents = function() end, SetScript = function() end,
} end
C_Spell = {
    GetSpellDescription = function() return nil end,
    IsSpellHelpful = function(id) return id == 19750 end,
    GetSpellTexture = function(id) return id end,
    GetSpellName = function(id) return "Spell " .. id end,
}
COMBATLOG_FILTER_MINE, COMBATLOG_FILTER_MY_PET = 1, 2
Blizzard_CombatLog_Filters = { filters = {} }
local log = Log:New({ getSaved = function() return Blizzard_CombatLog_Filters end,
    mineFlag = 1, petFlag = 2 })
assert(log:WriteSettings())
local engine = Engine:New({ log = log,
    getSaved = function() return nil end, setSaved = function() end,
    notify = function() end, presentation = {
        Out = function(_, record)
            if record.result and (record.result.who == "you" or record.result.who == "pet") then
                records[#records + 1] = record
            end
        end,
        In = function(_, record) incoming[#incoming + 1] = record end, Alert = function(_, record) alerts[#alerts + 1] = record end,
        Aura = function() end,
        Healer = function() end, Resource = function() end,
        ComboPoints = function() end,
    } })
local function Event(event, ...) engine:HandleEvent(event, ...) end
local function At(time)
    while true do
        local first
        for index, timer in ipairs(timers) do
            if timer.at <= time and
                (not first or timer.at < timers[first].at) then first = index end
        end
        if not first then break end
        local timer = table.remove(timers, first)
        now = timer.at
        timer.callback()
    end
    now = time
end
local function Line(kind)
    local event = ({ swing = "SWING_DAMAGE", spell = "SPELL_DAMAGE",
        tick = "SPELL_PERIODIC_DAMAGE", interrupt = "SPELL_INTERRUPT" })[kind]
    local rgb = Blizzard_CombatLog_Filters.filters[1].colors.eventColoring[event]
    Event("COMBAT_LOG_MESSAGE", "opaque native text", rgb.r, rgb.g, rgb.b,
        Enum.CombatLogMessageOrder.Newest)
end


local function Setup(pick, hover)
    if engine.active then engine:Stop() end
    now, timers, records, alerts = now + 10, {}, {}, {}
    incoming = {}
    target, focus, mouseover, pet = pick, nil, hover, false
    visible = { party1 = true, party2 = true, outsider = true, enemy = true }
    names = { player = "Паладин", party1 = { "Алиса", "Вольная" },
        party2 = "Борис", outsider = "Гость", enemy = "Враг" }
    engine:Start()
    Event("PLAYER_ENTERING_WORLD")
    return now
end
local function LineHeal(kind)
    local id = kind or "SPELL_HEAL"
    local rgb = Blizzard_CombatLog_Filters.filters[1].colors.eventColoring[id]
    Event("COMBAT_LOG_MESSAGE", "|Kбез чтения текста|k", rgb.r, rgb.g, rgb.b, 0)
end
local function Sent(text, guid, spell) Event("UNIT_SPELLCAST_SENT", "player", text, guid, spell) end
local function Cast(guid, spell) Event("UNIT_SPELLCAST_SUCCEEDED", "player", guid, spell) end
local function Heal(unit, amount, flag, school)
    Event("UNIT_COMBAT", unit, "HEAL", flag or "", amount, school or 2)
end
local function Expect(index, spell, amount, crit)
    local r = assert(records[index], ("missing outgoing heal #%d (have %d)"):format(index, #records))
    assert(r.result.spell == spell, ("wrong spell: %s, wanted %s"):format(tostring(r.result.spell), spell))
    assert(rawequal(r.amount, amount) and r.crit == (crit == true), "amount or critical flag changed")
    assert(r.event == "heal" and r.result.who == "you" and not r.tick, "wrong event")
end
local count = 0
local function Test(name, body)
    body()
    count = count + 1
    print("PASS " .. name)
end

Test("all Shock ranks, zero overheal, event before success and duplicate aliases", function()
    for _, ids in ipairs({{1311606, 1311605}, {20473, 25914}, {20929, 25913}, {20930, 25903}}) do
        local t = Setup("party1")
        Sent("Алиса Вольная", "shock", ids[1])
        Heal("party1", 0, "CRITICAL")
        Heal("target", 0, "CRITICAL")
        Cast("shock", ids[1]); Cast("effect", ids[2])
        LineHeal()
        At(t + 1)
        Expect(1, ids[1], 0, true)
        assert(#records == 1 and #incoming == 0, "duplicate or extra incoming")
    end
end)
Test("ElvUI mouseover party member, different friendly target, target snapshot and delayed heal", function()
    local t = Setup("party2", "party1")
    Sent("Алиса-Вольная", "shock", 20930)
    mouseover = "party2"
    Cast("effect", 25903); Cast("shock", 20930)
    At(t + 0.25)
    Heal("party1", 211)
    LineHeal()
    At(t + 1)
    Expect(1, 20930, 211)
    assert(#records == 1)
end)
Test("mouseover with hidden name and GUID, stable unit token", function()
    local t = Setup("enemy", "party1")
    local guid, name = UnitGUID, UnitName
    UnitName = function() return Amount() end
    UnitGUID = function(unit) return unit == "mouseover" and Amount() or guid(unit) end
    Sent(Amount(), "shock", 20930)
    Cast("shock", 20930)
    Heal("party1", Amount(), "CRITICAL")
    local opaqueAmount = ns.reader.paladinHeals.reports[1].record.amount
    LineHeal()
    At(t + 1)
    UnitName, UnitGUID = name, guid
    Expect(1, 20930, opaqueAmount, true)
    assert(#records == 1)
end)
Test("native focus recipient when GUID is sent and hover is on another unit", function()
    local t = Setup("enemy", "party2")
    focus = "outsider"
    Sent("Player-outsider", "shock", 20930)
    Cast("shock", 20930)
    Heal("focus", 412)
    LineHeal()
    At(t + 1)
    Expect(1, 20930, 412)
    assert(#records == 1)
end)
Test("no SENT, self heal before cast, incoming and outgoing once each", function()
    local t = Setup(nil)
    Heal("player", 157)
    Cast("shock", 1311606); Cast("effect", 1311605)
    LineHeal()
    At(t + 1)
    Expect(1, 1311606, 157)
    assert(#records == 1 and #incoming == 1 and incoming[1].selfHeal)
end)
Test("hostile Holy Shock still deals damage and never claims a party heal", function()
    local t = Setup("enemy", "party1")
    Sent("Враг", "shock", 20930)
    Cast("shock", 20930)
    Heal("party1", 70); LineHeal()
    Event("UNIT_COMBAT", "target", "WOUND", "", 500, 2)
    LineHeal("SPELL_DAMAGE")
    At(t + 1)
    assert(#records == 1 and records[1].event == "damage" and records[1].amount == 500)
end)
Test("correlation requires own direct heal line, ignores periodic and missing lines", function()
    local t = Setup("party1")
    Sent("Алиса", "shock", 20930); Cast("shock", 20930)
    Heal("target", 351)
    LineHeal("SPELL_PERIODIC_HEAL")
    At(t + 0.3)
    Heal("party1", 211)
    At(t + 1)
    assert(#records == 0)
end)
Test("Vigil uses its mark, preserves two identical hits on target and excludes outsiders", function()
    local t = Setup("enemy", "party1")
    focus = "outsider"
    Sent("Алиса", "mark", 1311595)
    At(t + 1.5); Cast("mark", 1311595)
    assert(#records == 0)
    At(t + 2)
    target = "party1"; Event("PLAYER_TARGET_CHANGED")
    Sent("Алиса", "shock", 20930); Cast("shock", 20930)
    Cast("proc", 1311596); Cast("effect", 25903)
    Heal("party1", 350, "CRITICAL"); Heal("target", 350, "CRITICAL"); LineHeal()
    Heal("target", 350, "CRITICAL"); Heal("party1", 350, "CRITICAL"); LineHeal()
    Heal("party2", 430); LineHeal()
    Heal("player", 410); LineHeal()
    Heal("focus", 555); LineHeal()
    At(t + 3)
    Expect(1, 20930, 350, true)
    Expect(2, 1311595, 350, true)
    Expect(3, 1311595, 430)
    Expect(4, 1311595, 410)
    assert(#records == 4 and #incoming == 1 and incoming[1].spell == 1311595)
    At(t + 4)
    Sent("Алиса", "shock2", 20930); Cast("shock2", 20930)
    Heal("party1", 90); LineHeal()
    Heal("party2", 133); LineHeal()
    At(t + 5)
    Expect(5, 20930, 90)
    assert(#records == 5, "Vigil was reused")
end)
Test("expired Vigil and unchanged Flash of Light at full overheal", function()
    local t = Setup("party1")
    Sent("Алиса", "mark", 1310911); Cast("mark", 1310911)
    At(t + 31)
    Sent("Алиса", "shock", 20473); Cast("shock", 20473)
    Heal("party1", 200); LineHeal()
    Heal("party2", 123); LineHeal()
    At(t + 32)
    Expect(1, 20473, 200)
    assert(#records == 1)
    Sent("Алиса", "flash", 19750); Cast("flash", 19750)
    Heal("target", 0); LineHeal()
    At(t + 34)
    Expect(2, 19750, 0)
    assert(#records == 2)
end)
Test("raid aliases and subgroup limit", function()
    local t = Setup("enemy", "raid2")
    local saved = { UnitInRaid, IsInRaid, GetNumGroupMembers, GetRaidRosterInfo }
    IsInRaid = function() return true end
    GetNumGroupMembers = function() return 4 end
    visible.raid1, visible.raid2, visible.raid3, visible.raid4 = true, true, true, true
    names.raid2 = "Алиса"
    UnitInRaid = function(unit)
        return unit == "player" and 1 or tonumber((Unit(unit) or ""):match("^raid(%d+)$"))
    end
    GetRaidRosterInfo = function(index) return "member", 0, index < 3 and 1 or 2 end
    Sent("Алиса", "mark", 1310911); Cast("mark", 1310911)
    At(t + 2)
    Sent("Алиса", "shock", 20930); Cast("shock", 20930)
    Heal("raid2", 200); Heal("mouseover", 200); LineHeal()
    Heal("raid3", 87); LineHeal()
    Heal("player", 160); LineHeal()
    At(t + 3)
    Expect(1, 20930, 200)
    Expect(2, 1310911, 160)
    assert(#records == 2)
    UnitInRaid, IsInRaid, GetNumGroupMembers, GetRaidRosterInfo = unpack(saved, 1, 4)
end)


Test("same-target Shock before success without a typed log line, with alias and full overheal", function()
    local t = Setup("party1")
    Sent("Алиса", "shock", 1311606)
    Heal("party1", 0, "CRITICAL"); Heal("target", 0, "CRITICAL")
    Cast("shock", 1311606)
    At(t + 0.6)
    Expect(1, 1311606, 0, true)
    assert(#records == 1 and records[1].paladinHealFallback)
end)
Test("an invalid combat-log filter does not silence exact target Shock or enable damage", function()
    local t = Setup("party1")
    Blizzard_CombatLog_Filters.currentFilter = 2
    Sent("Алиса", "shock", 1311606); Cast("shock", 1311606)
    Heal("target", 115)
    Event("UNIT_COMBAT", "target", "WOUND", "", 440, 2)
    At(t + 0.6)
    Blizzard_CombatLog_Filters.currentFilter = 1
    Expect(1, 1311606, 115)
    assert(#records == 1 and records[1].paladinHealFallback)
end)
Test("non-recipient or late heals without a matching line remain unclaimed", function()
    local t = Setup("party1")
    Sent("Алиса", "shock", 1311606); Cast("shock", 1311606)
    Heal("party2", 140)
    At(t + 0.25)
    Heal("target", 150)
    At(t + 1)
    assert(#records == 0)
end)


Test("rank-one target heal with opaque amount and a non-Holy school report", function()
    local t = Setup("party1")
    local amount = Amount()
    Sent("Алиса", "shock", 1311606); Cast("shock", 1311606)
    Heal("target", amount, "", 1)
    At(t + 0.6)
    Expect(1, 1311606, amount)
    assert(#records == 1 and records[1].paladinHealFallback)
end)


Test("mouse over party frame, direct healing in the cast frame and the next frame", function()
    for _, ids in ipairs({
        {19750, 19939, 19940, 19941, 19942, 19943, 1313342, 1313343, 1313344, 1313345, 1313346},
        {635, 639, 647, 1026, 1042, 3472, 10328, 10329, 25292, 1313348, 1313349, 1313350, 1313351, 1313352},
        {633, 2800, 10310},
    }) do
        for index, spell in ipairs(ids) do
            local t = Setup("enemy", "party1")
            local amount = index == 1 and 0 or Amount()
            Sent("Алиса Вольная", "direct-heal", spell)
            At(t + 2.5)
            mouseover = "party2"
            Cast("direct-heal", spell)
            if index % 2 == 0 then At(t + 2.601) end
            Heal("party1", amount, "CRITICAL", 1)
            LineHeal()
            At(t + 3.2)
            Expect(1, spell, amount, true)
            assert(#records == 1 and #incoming == 0)
        end
    end
end)
Test("unreadable sent recipient with a friendly unit under the mouse, no selected ally", function()
    local t = Setup("enemy", "party1")
    Sent(Amount(), "flash", 19940)
    At(t + 1.5)
    Cast("flash", 19940)
    Heal("party1", 250, "", 1); Heal("mouseover", 250, "", 1); LineHeal()
    At(t + 2)
    Expect(1, 19940, 250)
    assert(#records == 1)
end)
Test("Vigil accepts school-1 reports and waits for Shock after another heal", function()
    local t = Setup("enemy", "party1")
    Sent("Алиса", "mark", 1311595); Cast("mark", 1311595)
    At(t + 3)
    Sent("Алиса", "flash", 19940)
    At(t + 4.5)
    Cast("flash", 19940)
    Heal("party1", 160, "", 1); LineHeal()
    Heal("party2", 99, "", 1)
    At(t + 5.2)
    Expect(1, 19940, 160)
    assert(#records == 1)
    Sent("Алиса", "shock", 1311606); Cast("shock", 1311606)
    Heal("party1", 165, "", 1); LineHeal()
    Heal("party2", 170, "CRITICAL", 1); LineHeal()
    Heal("party1", 180, "CRITICAL", 1); LineHeal()
    At(t + 6)
    Expect(2, 1311606, 165)
    Expect(3, 1311595, 170, true)
    Expect(4, 1311595, 180, true)
    assert(#records == 4)
end)

Test("a wrapped log alone never displays the full line", function()
    local t = Setup("enemy", "party1")
    Sent("Friendly player", "flash", 19940)
    At(t + 1.5)
    Cast("flash", 19940)
    LineHeal()
    At(t + 3)
    assert(#records == 0 and #incoming == 0)
end)

Test("queued heals cannot survive a reader restart", function()
    local t = Setup("party1")
    Sent("Алиса", "shock", 1311606); Cast("shock", 1311606)
    Heal("target", 150); LineHeal()
    engine:Stop()
    engine:Start()
    Event("PLAYER_ENTERING_WORLD")
    At(t + 1)
    assert(#records == 0 and #incoming == 0)
end)

print(("%d Paladin replay tests passed"):format(count))

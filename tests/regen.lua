--------------------------------------------------------------------------------
-- The MP/s and HP/s bars of src/Stats.lua, driven against stand-in globals.
--
--   Run: lua tests/regen.lua        (from the addon root)
--
-- Checks that MP/s shows the rate that is running (retail: the combat rate in
-- combat; Forever: the casting rate for five seconds after a spell that costs
-- mana), reads mana rather than energy in cat form, that the measured HP/s
-- counts gains only and ages them out, that a secret value is never compared
-- or added, and that a client with a Spirit regen figure uses it.
--
-- Not addon code, and not packaged. It overwrites globals on purpose to drive
-- the file under test.
--------------------------------------------------------------------------------

-- The game's Lua is 5.1, where unpack is a global; the file under test uses it
---@diagnostic disable-next-line: deprecated
_G.unpack = _G.unpack or table.unpack -- luacheck: ignore 122 143
local unpack = _G.unpack
local failures = 0

local function check(label, got, want)
    if got ~= want then
        failures = failures + 1
        print(("  FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    end
end

local function near(label, got, want)
    if type(got) ~= "number" or math.abs(got - want) > 1e-6 then
        failures = failures + 1
        print(("  FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    end
end

-- A secret value: displayable, but any comparison or arithmetic is an error.
local SECRET = {}
local function refuse() error("arithmetic or comparison on a secret value", 2) end
SECRET.__add, SECRET.__sub, SECRET.__mul, SECRET.__div = refuse, refuse, refuse, refuse
SECRET.__lt, SECRET.__le, SECRET.__eq, SECRET.__unm = refuse, refuse, refuse, refuse
local function secret(source) return setmetatable({ source = source }, SECRET) end
local function isSecret(v) return getmetatable(v) == SECRET end

local plainFormat = string.format
---@diagnostic disable-next-line: duplicate-set-field
string.format = function(fmt, ...) -- luacheck: ignore 122
    local args = { ... }
    for i = 1, select("#", ...) do
        if isSecret(args[i]) then args[i] = 0 end
    end
    return plainFormat(fmt, unpack(args, 1, select("#", ...)))
end

-- The world: `secretStats` turns the regen and health reads secret, as
-- restricted combat does.
local now, inCombat, secretStats, powerType
local regen, health, maxHealth, spellCosts, spiritRegen

local function maybeSecret(name, ...)
    if secretStats then return secret(name), secret(name) end
    return ...
end

local function install(forever, withSpirit)
    now, inCombat, secretStats, powerType = 100, false, false, 0
    regen = { [0] = { 10, 4 }, [3] = { 12, 12 } } -- [powerType] = { resting, casting }
    health, maxHealth = 500, 1000
    spellCosts = { [1] = { { type = 0, cost = 50 } }, [2] = { { type = 3, cost = 40 } } }
    spiritRegen = 3.5

    _G.issecretvalue = isSecret
    ---@diagnostic disable-next-line: missing-fields
    _G.PeaversCommons = { Require = function() return true end, Client = { isForever = forever } }
    _G.Enum = { PowerType = { Mana = 0 } }
    ---@diagnostic disable-next-line: duplicate-set-field
    _G.UnitClass = function() return "DRUID", "DRUID" end
    _G.GetTime = function() return now end
    _G.InCombatLockdown = function() return inCombat end
    _G.UnitAffectingCombat = function() return inCombat end
    _G.UnitPowerType = function() return powerType end
    _G.GetPowerRegen = function() return maybeSecret("GetPowerRegen", unpack(regen[powerType])) end
    _G.GetPowerRegenForPowerType = function(t) return maybeSecret("GetPowerRegenForPowerType", unpack(regen[t])) end
    _G.C_Spell = { GetSpellPowerCost = function(id) return spellCosts[id] end }
    _G.UnitHealth = function() if secretStats then return secret("UnitHealth") end return health end
    _G.UnitHealthMax = function() if secretStats then return secret("UnitHealthMax") end return maxHealth end
    _G.GetUnitHealthRegenRateFromSpirit = withSpirit and function() return spiritRegen end or nil
    _G.C_Attributes, _G.C_Stats = nil, nil

    local PDS = { L = setmetatable({}, { __index = function(_, k) return k end }),
                  Config = {}, Utils = { FormatPercent = function(v) return ("%.2f%%"):format(v) end } }
    assert(loadfile("src/Stats.lua"))("PeaversDynamicStats", PDS)
    PDS.Stats:InitializeStatNames()
    return PDS.Stats
end

local function read(Stats, statType)
    local ok, value = pcall(Stats.GetValue, Stats, statType)
    if not ok then return "error: " .. tostring(value) end
    local okT, text = pcall(Stats.GetDisplayValue, Stats, statType, value, true)
    if not okT then return "error: " .. tostring(text) end
    return value, text
end

-- 1. Offered on both clients, as flat per-second rates -------------------------

for _, forever in ipairs({ true, false }) do
    local Stats = install(forever)
    local set = {}
    for _, s in ipairs(Stats.STAT_ORDER) do set[s] = true end
    local client = forever and "forever" or "retail"
    check(client .. " offers HEALTH_REGEN", set.HEALTH_REGEN, true)
    check(client .. " offers MANA_REGEN", set.MANA_REGEN, true)
end
local Stats = install(false)
check("MP/s is a rate", Stats:IsRateStat("MANA_REGEN"), true)
check("MP/s is a flat number", Stats:IsPrimaryStat("MANA_REGEN"), true)
check("Crit is not a rate", Stats:IsRateStat("CRIT"), false)
check("MP/s has a name", Stats:GetName("MANA_REGEN"), "STAT_MANA_REGEN")

-- 2. Retail MP/s: the combat rate in combat -----------------------------------

Stats = install(false)
local value, text = read(Stats, "MANA_REGEN")
check("retail resting MP/s", value, 10)
check("retail MP/s text", text, "10.0")
inCombat = true
check("retail combat MP/s", (read(Stats, "MANA_REGEN")), 4)
secretStats = true
value, text = read(Stats, "MANA_REGEN")
check("secret MP/s passes through", isSecret(value), true)
check("secret MP/s formats", text, "0.0")
regen[0] = { 4321.6, 4321.6 }
secretStats = false
check("large MP/s drops the decimal", select(2, read(Stats, "MANA_REGEN")), "4322")

-- Cat form: the current power is energy, the bar still shows mana
Stats = install(false)
powerType = 3
check("cat form MP/s is mana", (read(Stats, "MANA_REGEN")), 10)

-- 3. Forever MP/s: the five-second rule ----------------------------------------

Stats = install(true)
inCombat = true -- combat alone does not drop regen on Forever
check("forever MP/s in combat, no cast", (read(Stats, "MANA_REGEN")), 10)
check("a spell without mana cost starts no rule", Stats:OnPlayerSpellCast(2), false)
check("a mana spell starts the rule", Stats:OnPlayerSpellCast(1), true)
check("forever MP/s during the rule", (read(Stats, "MANA_REGEN")), 4)
now = now + 4.9
check("still in the rule at 4.9s", (read(Stats, "MANA_REGEN")), 4)
now = now + 0.2
check("rule over after 5s", (read(Stats, "MANA_REGEN")), 10)
check("a secret spell ID is ignored", Stats:OnPlayerSpellCast(secret("spellID")), false)
check("an unknown spell is ignored", Stats:OnPlayerSpellCast(999), false)
Stats = install(false)
check("retail has no five-second rule", Stats:OnPlayerSpellCast(1), false)

-- 4. Measured HP/s --------------------------------------------------------------

Stats = install(false)
check("retail measures HP/s", Stats.healthRegenMeasured, true)
Stats:SampleHealth()                -- baseline 500
check("no rate before any gain", (read(Stats, "HEALTH_REGEN")), 0)
now, health = now + 1, 520
check("a gain counts", Stats:SampleHealth(), true)
now, health = now + 1, 540
Stats:SampleHealth()
near("two 20 HP gains over 5s", (read(Stats, "HEALTH_REGEN")), 8)
now, health = now + 0.5, 400
check("damage is not a gain", Stats:SampleHealth(), false)
near("damage leaves the rate alone", (read(Stats, "HEALTH_REGEN")), 8)
now, health, maxHealth = now + 0.5, 480, 1200
check("a max health change is not a gain", Stats:SampleHealth(), false)
check("rate still decaying", Stats:HealthRateDecaying(), true)
now = now + 3.5                     -- 106.5: the gain at 101 is out, the one at 102 in
near("old gains age out", (read(Stats, "HEALTH_REGEN")), 4)
now = now + 1
near("all gains aged out", (read(Stats, "HEALTH_REGEN")), 0)
check("nothing left to decay", Stats:HealthRateDecaying(), false)

-- Back from the dead is a resurrection, not regen
health = 0
Stats:SampleHealth()
now, health = now + 1, 600
check("resurrection is not a gain", Stats:SampleHealth(), false)

-- Secret health: the bar holds the rate it had
Stats = install(false)
Stats:SampleHealth()
now, health = now + 1, 550
Stats:SampleHealth()
secretStats = true
local okS, gained = pcall(Stats.SampleHealth, Stats)
check("secret health does not error", okS, true)
check("secret health is no gain", gained, false)
now = now + 10
near("held rate while secret", (read(Stats, "HEALTH_REGEN")), 10)
check("a held rate does not tick", Stats:HealthRateDecaying(), false)
secretStats = false
health = 560
Stats:SampleHealth()                -- readable again: a fresh baseline, old gains aged out
near("measuring again after combat", (read(Stats, "HEALTH_REGEN")), 0)
now, health = now + 1, 585
Stats:SampleHealth()
near("first gain after combat counts", (read(Stats, "HEALTH_REGEN")), 5)

-- 5. A client with a Spirit regen figure uses it --------------------------------

Stats = install(true, true)
check("spirit figure: not measured", Stats.healthRegenMeasured, false)
value, text = read(Stats, "HEALTH_REGEN")
check("spirit HP/s", value, 3.5)
check("spirit HP/s text", text, "3.5")

if failures > 0 then
    print(("%d regen check(s) failed"):format(failures))
    os.exit(1)
end
print("all regen checks passed")

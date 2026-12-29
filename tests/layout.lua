---@diagnostic disable: duplicate-set-field, missing-fields
--------------------------------------------------------------------------------
-- Which bars show, and in what order, when stats cannot be read. Driven against
-- stand-in globals.
--
--   Run: lua tests/layout.lua        (from the addon root)
--
-- Checks that a battleground, where stats are secret throughout, keeps the bars
-- and order from outside it, whether or not the UI reloads on the way in; that a
-- loading screen, where stats read 0, changes nothing; and that real changes
-- still get through once stats can be trusted.
--
-- Not addon code, and not packaged. It overwrites globals on purpose to drive
-- the file under test.
--------------------------------------------------------------------------------

local failures = 0

local function check(label, got, want)
    if got ~= want then
        failures = failures + 1
        print(("  FAIL %s:\n    got  %s\n    want %s"):format(label, tostring(got), tostring(want)))
    end
end

-- A secret value: comparing or adding one is an error, as in the client
local secret = setmetatable({}, {
    __lt = function() error("compared a secret") end,
    __le = function() error("compared a secret") end,
    __add = function() error("added a secret") end,
    __sub = function() error("subtracted a secret") end,
})

local STAT_ORDER = { "SPIRIT", "HEALING", "HIT", "CRIT", "SPELL_CRIT", "HASTE", "EXPERTISE", "PARRY", "BLOCK" }
local FLAT = { SPIRIT = true, HEALING = true }

local function real()
    return {
        value = { SPIRIT = 332, HEALING = 600, HIT = 0, CRIT = 17, SPELL_CRIT = 17, HASTE = 15, EXPERTISE = 0, PARRY = 0, BLOCK = 0 },
        rating = { SPIRIT = 332, HEALING = 600, HIT = 0, CRIT = 7, SPELL_CRIT = 7, HASTE = 0, EXPERTISE = 0, PARRY = 0, BLOCK = 0 },
    }
end

local function all(v)
    local t = { value = {}, rating = {} }
    for _, s in ipairs(STAT_ORDER) do t.value[s], t.rating[s] = v, v end
    return t
end

local stats
local spec

-- One UI session. `char` is what the last one saved.
local function newSession(char)
    local base = { Clear = function(self) self.bars, self.previousValues = {}, {} end }
    _G.PeaversCommons = { BarManager = base }

    local showStats = {}
    for _, s in ipairs(STAT_ORDER) do showStats[s] = true end

    local nop = function() end
    local PDS = {
        Config = {
            autoHideZeroStats = true, sortBarsByRating = true, barHeight = 20, barSpacing = 0,
            showStats = showStats, db = { char = char },
            GetGrowthDirection = function() return 1, 1, "BOTTOMLEFT" end,
            GetSpecialization = function() return spec end,
        },
        Core = { AdjustFrameHeight = nop },
        Stats = {
            STAT_ORDER = STAT_ORDER,
            STAT_TYPES = { CRIT = "CRIT", HASTE = "HASTE", MASTERY = "MASTERY", VERSATILITY = "VERSATILITY" },
            IsSecretValue = function(v) return v == secret end,
            IsRateStat = function(_, s) return s == "REGEN" end,
            IsPrimaryStat = function(_, s) return FLAT[s] == true end,
            GetName = function(_, s) return s end,
            GetValue = function(_, s) return stats.value[s] end,
            GetRating = function(_, s) return stats.rating[s] end,
        },
    }
    PDS.StatBar = { New = function(_, _, _, statType)
        return { statType = statType, frame = { Show = nop, Hide = nop },
                 Update = nop, UpdateColor = nop, SetPosition = nop }
    end }
    assert(loadfile("src/UI/BarManager.lua"))("PeaversDynamicStats", PDS)
    return PDS.BarManager, PDS
end

local function layout(manager)
    local shown = {}
    for _, bar in ipairs(manager.bars) do
        if not bar.hiddenByZero then shown[#shown + 1] = bar.statType end
    end
    return table.concat(shown, " ")
end

local USUAL = "CRIT SPELL_CRIT HASTE SPIRIT HEALING"
local char = {}

-- Login: stats read 0, then arrive
stats = all(0)
local manager = newSession(char)
manager:CreateBars({})
stats = real()
manager.valuesSettled = true
manager:UpdateAllBars()
check("in the world", layout(manager), USUAL)

-- Into a battleground without a UI reload
manager.valuesSettled = false
stats = all(0)
manager:UpdateAllBars()
check("loading screen", layout(manager), USUAL)
stats = all(secret)
manager:UpdateAllBars()
manager.valuesSettled = true
manager:UpdateAllBars()
check("battleground", layout(manager), USUAL)
check("secrets seen", manager:HasSecretValues(), true)
manager:CreateBars({})
check("bars rebuilt in the battleground", layout(manager), USUAL)

-- The UI reloads in the battleground
for _, first in ipairs({ all(secret), all(0) }) do
    stats = first
    manager = newSession(char)
    manager:CreateBars({})
    check("reload in the battleground, first bars", layout(manager), USUAL)
    stats = all(secret)
    manager:UpdateAllBars()
    manager.valuesSettled = true
    manager:UpdateAllBars()
    check("reload in the battleground", layout(manager), USUAL)
end

-- Only some values secret: the order still holds
stats = real()
stats.rating.CRIT = secret
manager:UpdateAllBars()
check("some secret", layout(manager), USUAL)

-- And out again, with a shield equipped since
stats = real()
stats.value.BLOCK, stats.rating.BLOCK = 5, 9
manager:UpdateAllBars()
check("a real change", layout(manager), "BLOCK CRIT SPELL_CRIT HASTE SPIRIT HEALING")

-- A stat turned off, and one turned on, while values are secret
do
    stats = real()
    local m, PDS = newSession({})
    PDS.Config.showStats.HASTE = false
    m.valuesSettled = true
    m:CreateBars({})
    stats = all(secret)
    PDS.Config.showStats.HASTE, PDS.Config.showStats.CRIT = true, false
    m:CreateBars({})
    check("stats toggled while secret", layout(m), "SPELL_CRIT SPIRIT HEALING HASTE")
end

-- First ever login is in a battleground, with stats reading 0 before secret
do
    stats = all(0)
    local m = newSession({})
    m:CreateBars({})
    check("nothing remembered, stats at 0", layout(m), "")
    stats = all(secret)
    m:UpdateAllBars()
    local shown = {}
    for _, bar in ipairs(m.bars) do shown[#shown + 1] = bar.statType end
    check("nothing remembered, stats secret", layout(m), table.concat(shown, " "))
    check("every bar is there", #shown, #STAT_ORDER)
end

-- Each spec has its own layout; one that cannot be read yet is the last one
do
    local saved = {}
    spec = 71
    stats = real()
    local m = newSession(saved)
    m.valuesSettled = true
    m:CreateBars({})
    spec = 73
    stats.value.BLOCK, stats.rating.BLOCK = 5, 9
    m:CreateBars({})
    local tank = "BLOCK CRIT SPELL_CRIT HASTE SPIRIT HEALING"
    check("second spec", layout(m), tank)
    stats = all(secret)
    spec = 71
    m:CreateBars({})
    check("first spec while secret", layout(m), USUAL)
    spec = 73
    m:CreateBars({})
    check("second spec while secret", layout(m), tank)
    spec = nil
    m = newSession(saved)
    m:CreateBars({})
    check("spec not readable yet", layout(m), tank)
end

-- A secret regen rate says nothing about the height
do
    stats = real()
    stats.value.REGEN = secret
    local m = newSession({})
    m.bars = { { statType = "CRIT" }, { statType = "REGEN" } }
    check("only a rate secret", m:HasSecretValues(), false)
end

if failures > 0 then
    print(failures .. " layout check(s) failed")
    os.exit(1)
end
print("all layout checks passed")

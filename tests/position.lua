---@diagnostic disable: duplicate-set-field, missing-fields
--------------------------------------------------------------------------------
-- Where the frame sits when its height changes, driven against stand-in globals.
--
--   Run: lua tests/position.lua        (from the addon root)
--
-- Checks that a bar appearing or disappearing at zero never moves the edge the
-- bars grow from, whichever point the position was saved with, and that taking
-- over an old saved position does not itself move the frame.
--
-- Not addon code, and not packaged. It overwrites globals on purpose to drive
-- the files under test.
--------------------------------------------------------------------------------

local SCREEN_W, SCREEN_H = 1600, 900
local failures = 0

local function near(label, got, want)
    if type(got) ~= "number" or math.abs(got - want) > 1e-6 then
        failures = failures + 1
        print(("  FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    end
end

local function yFraction(point)
    return point:find("^TOP") and 1 or point:find("^BOTTOM") and 0 or 0.5
end

-- A frame anchored to the same point of the screen, as the addon anchors its own
local function newFrame()
    local f = { height = 300 }
    function f:ClearAllPoints() self.point = nil end
    function f:SetPoint(point, x, y) self.point, self.x, self.y = point, x, y end
    function f:SetHeight(h) self.height = h end
    function f:GetHeight() return self.height end
    function f:Bottom()
        local at = yFraction(self.point)
        return SCREEN_H * at + self.y - self.height * at
    end
    function f:Top() return self:Bottom() + self.height end
    return f
end

local inCombat = false
_G.InCombatLockdown = function() return inCombat end
local timers = {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function runTimers()
    local due = timers
    timers = {}
    for _, fn in ipairs(due) do fn() end
end
_G.UIParent = { GetHeight = function() return SCREEN_H end, GetWidth = function() return SCREEN_W end }

local STATS = { "CRIT", "HASTE", "LEECH", "SPEED" }

local function load(config)
    config.barHeight, config.barSpacing = 20, 0
    config.autoHideZeroStats, config.showTitleBar = true, false
    config.showStats = { CRIT = true, HASTE = true, LEECH = true, SPEED = true }
    config.Save = function() end
    config.GetGrowthDirection = function(self)
        if self.growthAnchor == "BOTTOMLEFT" then return 1, 1, "BOTTOMLEFT" end
        return -1, 1, "TOPLEFT"
    end

    local values = { CRIT = 10, HASTE = 10, LEECH = 0, SPEED = 0 }
    local base = { Clear = function(self) self.bars, self.previousValues = {}, {} end }
    function base.AdjustFrameHeight(self, frame, _, _, cfg)
        frame:SetHeight(math.max(self:CalculateTotalHeight(cfg), 10))
    end
    _G.PeaversCommons = { BarManager = base }

    local PDS = { Config = config }
    PDS.Stats = {
        STAT_ORDER = STATS, STAT_TYPES = { CRIT = "CRIT", HASTE = "HASTE", MASTERY = "MASTERY", VERSATILITY = "VERSATILITY" },
        IsSecretValue = function() return false end,
        IsRateStat = function() return false end,
        GetName = function(_, s) return s end,
        GetValue = function(_, s) return values[s] end,
    }
    PDS.StatBar = { New = function(_, _, _, statType)
        local nop = function() end
        return { statType = statType, frame = { Show = nop, Hide = nop },
                 Update = nop, UpdateColor = nop, SetPosition = nop }
    end }

    assert(loadfile("src/Core/Core.lua"))("PeaversDynamicStats", PDS)
    assert(loadfile("src/UI/BarManager.lua"))("PeaversDynamicStats", PDS)
    PDS.Core.frame = newFrame()

    -- Login: stats still read zero when the bars are first built
    local real = values
    values = { CRIT = 0, HASTE = 0, LEECH = 0, SPEED = 0 }
    PDS.BarManager:CreateBars({})
    PDS.Core:AdjustFrameHeight()
    PDS.Core:ApplyFramePosition()
    values = real
    PDS.BarManager.valuesSettled = true
    PDS.BarManager:UpdateAllBars()

    return PDS, values
end

local POINTS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }

for _, growth in ipairs({ "TOPLEFT", "BOTTOMLEFT" }) do
    local edge = growth == "TOPLEFT" and "Top" or "Bottom"
    for _, point in ipairs(POINTS) do
        local label = ("grow %s, saved %s: "):format(growth, point)
        local PDS, values = load({ growthAnchor = growth, framePoint = point, frameX = -20, frameY = 35 })
        local Core, frame = PDS.Core, PDS.Core.frame

        local before = frame[edge](frame)
        Core:SettleFramePosition()
        near(label .. "settling keeps the place", frame[edge](frame), before)
        near(label .. "settling keeps the side", frame.x, -20)

        values.LEECH, values.SPEED = 5, 5
        PDS.BarManager:UpdateAllBars()
        near(label .. "height with two more bars", frame:GetHeight(), 80)
        near(label .. "bars appear", frame[edge](frame), before)

        values.LEECH, values.SPEED = 0, 0
        PDS.BarManager:UpdateAllBars()
        near(label .. "bars disappear", frame[edge](frame), before)

        -- The same saved position in the next session, zero stats and all
        local cfg = PDS.Config
        local nextPDS = load({ growthAnchor = growth, framePoint = cfg.framePoint, frameX = cfg.frameX, frameY = cfg.frameY })
        near(label .. "next login", nextPDS.Core.frame[edge](nextPDS.Core.frame), before)

        -- Dropped somewhere new, anchored by the middle
        cfg.framePoint, cfg.frameX, cfg.frameY = "LEFT", 10, 50
        frame:ClearAllPoints()
        frame:SetPoint("LEFT", 10, 50)
        local dropped = frame[edge](frame)
        Core:OnFrameMoved()
        values.LEECH = 5
        PDS.BarManager:UpdateAllBars()
        near(label .. "after a drag", frame[edge](frame), dropped)
    end
end

-- In combat, zero bars can be on show, so the old position is left for later
do
    local PDS = load({ growthAnchor = "TOPLEFT", framePoint = "RIGHT", frameX = -20, frameY = 0 })
    inCombat = true
    PDS.Core:SettleFramePosition()
    if PDS.Config.framePoint ~= "RIGHT" then
        failures = failures + 1
        print("  FAIL position converted in combat")
    end
    inCombat = false
end

-- Dropped before the position has settled, in a login during combat: still held
do
    local PDS, values = load({ growthAnchor = "TOPLEFT", framePoint = "RIGHT", frameX = -20, frameY = 0 })
    local frame = PDS.Core.frame
    inCombat = true
    values.LEECH, values.SPEED = 5, 5
    PDS.BarManager:UpdateAllBars()
    PDS.Config.framePoint, PDS.Config.frameX, PDS.Config.frameY = "LEFT", 10, 50
    frame:ClearAllPoints()
    frame:SetPoint("LEFT", 10, 50)
    local dropped = frame:Top()
    PDS.Core:OnFrameMoved()
    inCombat = false
    values.LEECH, values.SPEED = 0, 0
    PDS.Core:SettleFramePosition()
    near("drag before settling", frame:Top(), dropped)
end

-- An old position loaded in combat, by a template say, waits for the real height
do
    local PDS, values = load({ growthAnchor = "TOPLEFT", framePoint = "RIGHT", frameX = -20, frameY = 0 })
    local Core, frame = PDS.Core, PDS.Core.frame
    local want = frame:Top()
    Core:SettleFramePosition()
    inCombat = true
    values.LEECH, values.SPEED = 5, 5
    PDS.BarManager:UpdateAllBars()
    PDS.Config.framePoint, PDS.Config.frameX, PDS.Config.frameY = "RIGHT", -20, 0
    Core:ApplyFramePosition()
    runTimers()
    if PDS.Config.framePoint ~= "RIGHT" then
        failures = failures + 1
        print("  FAIL loaded position converted in combat")
    end
    inCombat = false
    values.LEECH, values.SPEED = 0, 0
    Core:SettleFramePosition()
    near("loaded in combat", frame:Top(), want)
    if PDS.Config.framePoint ~= "TOPRIGHT" then
        failures = failures + 1
        print("  FAIL loaded position not pinned after combat")
    end
end

-- Loaded out of combat, with the new spec's stats arriving a moment later
do
    local PDS, values = load({ growthAnchor = "TOPLEFT", framePoint = "RIGHT", frameX = -20, frameY = 0 })
    local Core, frame = PDS.Core, PDS.Core.frame
    local want = frame:Top()
    Core:SettleFramePosition()
    values.LEECH, values.SPEED = 5, 5
    PDS.BarManager:UpdateAllBars()
    PDS.Config.framePoint, PDS.Config.frameX, PDS.Config.frameY = "RIGHT", -20, 0
    Core:ApplyFramePosition()
    values.LEECH, values.SPEED = 0, 0
    PDS.BarManager:UpdateAllBars()
    runTimers()
    near("loaded with stats still changing", frame:Top(), want)
    if PDS.Config.framePoint ~= "TOPRIGHT" then
        failures = failures + 1
        print("  FAIL loaded position never pinned")
    end
end

-- A frame anchored to another one keeps that anchor
do
    _G.TestAnchor = { IsShown = function() return true end }
    local PDS = load({ framePoint = "RIGHT", frameX = -20, frameY = 0, anchorFrame = "TestAnchor" })
    PDS.Core:SettleFramePosition()
    if PDS.Config.framePoint ~= "RIGHT" or PDS.Core.frame.point ~= "TOPLEFT" then
        failures = failures + 1
        print("  FAIL anchored frame was re-anchored")
    end
    _G.TestAnchor = nil
end

if failures > 0 then
    print(failures .. " position check(s) failed")
    os.exit(1)
end
print("all position checks passed")

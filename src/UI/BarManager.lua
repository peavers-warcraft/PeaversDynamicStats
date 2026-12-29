local addonName, PDS = ...

--------------------------------------------------------------------------------
-- PDS BarManager - Manages stat bars for dynamic stats display
--------------------------------------------------------------------------------

local PeaversCommons = _G.PeaversCommons
local BaseBarManager = PeaversCommons.BarManager

-- Initialize BarManager namespace
PDS.BarManager = {}
local BarManager = PDS.BarManager

-- Inherit from base BarManager
setmetatable(BarManager, { __index = BaseBarManager })

-- Collection to store all created bars
BarManager.bars = {}
BarManager.previousValues = {}

--------------------------------------------------------------------------------
-- Bar Creation (PDS-specific)
--------------------------------------------------------------------------------

-- Which bars show, and in what order, is decided from values the client will not
-- always give: they read 0 while a loading screen is up, and are secret in
-- combat and for the whole of a battleground, reload included. Deciding then
-- brings every zero bar back and drops the sort order. So the last layout made
-- from real values is kept, saved per character and spec, and used until the
-- values can be trusted again. Main.lua says when that is.
BarManager.valuesSettled = false

local function RememberedLayout()
    local db = PDS.Config.db
    if not db or not db.char then
        BarManager.sessionLayout = BarManager.sessionLayout or { hidden = {} }
        return BarManager.sessionLayout
    end
    db.char.barLayouts = db.char.barLayouts or {}
    local layouts = db.char.barLayouts
    -- The spec cannot be read early in a login; it is most likely the last one
    local specID = PDS.Config.GetSpecialization and PDS.Config:GetSpecialization()
        or layouts.lastSpec or 0
    layouts.lastSpec = specID
    layouts[specID] = layouts[specID] or { hidden = {} }
    return layouts[specID]
end

-- Should this bar be hidden because its value is 0 and auto-hide is enabled?
-- Falls back to the last real answer when the value cannot be trusted; a stat
-- that never had one is shown if its value is secret.
local function ShouldHideForZero(value, statType)
    if not PDS.Config.autoHideZeroStats then return false end
    if PDS.Stats:IsRateStat(statType) then return false end

    local hidden = RememberedLayout().hidden
    local secret = PDS.Stats.IsSecretValue(value)
    if BarManager.valuesSettled and not secret then
        hidden[statType] = value == 0
        return hidden[statType]
    end
    if hidden[statType] ~= nil then return hidden[statType] end
    return not secret and value == 0
end

-- Creates or recreates all stat bars based on current configuration
function BarManager:CreateBars(parent)
    -- Clear existing bars using base method
    self:Clear()
    self.lastAppliedSortOrder = nil

    -- Get growth direction from config
    local yMult, _, anchorPoint = PDS.Config:GetGrowthDirection()
    local barStep = PDS.Config.barHeight + PDS.Config.barSpacing

    -- Pre-compute maxRating before creating bars so raw-mode scaling is correct on first draw
    if PDS.Config.showRawValues then
        local fixedMax = PDS.Config.rawValueMax
        if fixedMax and fixedMax > 0 then
            self.maxRating = fixedMax
            self.cachedMaxRating = fixedMax
        else
            local IsSecretValue = PDS.Stats.IsSecretValue
            local maxRating = 0
            for _, st in ipairs(PDS.Stats.STAT_ORDER) do
                if PDS.Config.showStats[st] and not PDS.Stats:IsPrimaryStat(st) then
                    local rating = PDS.Stats:GetRating(st)
                    if rating and not IsSecretValue(rating) and rating > maxRating then
                        maxRating = rating
                    end
                end
            end
            self.maxRating = math.max(maxRating, 100)
            if self.maxRating > 100 then
                self.cachedMaxRating = self.maxRating
            end
        end
    else
        self.maxRating = 0
    end

    local barOrder = PDS.Stats.STAT_ORDER
    if PDS.Config.sortBarsByRating then
        barOrder = self:ComputeSortOrder()
        self.lastAppliedSortOrder = barOrder
    end

    local yOffset = 0
    for _, statType in ipairs(barOrder) do
        if PDS.Config.showStats[statType] then
            local statName = PDS.Stats:GetName(statType)
            local bar = PDS.StatBar:New(parent, statName, statType)

            local value = PDS.Stats:GetValue(statType)
            bar:Update(value)
            bar:UpdateColor()

            bar.hiddenByZero = ShouldHideForZero(value, statType)
            if bar.hiddenByZero then
                bar.frame:Hide()
            else
                bar:SetPosition(0, yOffset, anchorPoint)
                yOffset = yOffset + (barStep * yMult)
            end

            table.insert(self.bars, bar)
        end
    end

    self:UpdateHighestRatingHighlight()

    -- The regen bars need events of their own only while they are shown
    if PDS.UpdateRegenEvents then
        PDS.UpdateRegenEvents()
    end

    return math.abs(yOffset)
end

-- Refreshes one bar outside a full update (the regen bars, between stat events)
function BarManager:UpdateBar(statType)
    local bar = self:GetBar(statType)
    if not bar then return end
    local value = PDS.Stats:GetValue(statType)
    bar:Update(value)
    if not PDS.Stats.IsSecretValue(value) then
        self.previousValues[statType] = value
    end
end

-- Re-positions visible bars to remove gaps left by hidden ones.
-- Call after toggling bar.hiddenByZero on any bar.
function BarManager:RelayoutVisibleBars()
    local yMult, _, anchorPoint = PDS.Config:GetGrowthDirection()
    local barStep = PDS.Config.barHeight + PDS.Config.barSpacing

    local yOffset = 0
    for _, bar in ipairs(self.bars) do
        if bar.hiddenByZero then
            bar.frame:Hide()
        else
            bar.frame:Show()
            bar:SetPosition(0, yOffset, anchorPoint)
            yOffset = yOffset + (barStep * yMult)
        end
    end
end

-- Override total-height calculation so hidden bars don't reserve space
function BarManager:CalculateTotalHeight(config)
    config = config or PDS.Config
    local barCount = 0
    for _, bar in ipairs(self.bars) do
        if not bar.hiddenByZero then
            barCount = barCount + 1
        end
    end
    if barCount == 0 then return 0 end

    local barHeight = config.barHeight or 20
    local barSpacing = config.barSpacing or 0
    return barCount * barHeight + (barCount - 1) * barSpacing
end

--------------------------------------------------------------------------------
-- Bar Updates (PDS-specific with change tracking)
--------------------------------------------------------------------------------

function BarManager:ComputeMaxRating()
    local fixedMax = PDS.Config.rawValueMax
    if fixedMax and fixedMax > 0 then
        self.maxRating = fixedMax
        self.cachedMaxRating = fixedMax
        return
    end

    local IsSecretValue = PDS.Stats.IsSecretValue
    local maxRating = 0
    for _, bar in ipairs(self.bars) do
        if not PDS.Stats:IsPrimaryStat(bar.statType) and not bar.hiddenByZero then
            local rating = PDS.Stats:GetRating(bar.statType)
            if rating and not IsSecretValue(rating) and rating > maxRating then
                maxRating = rating
            end
        end
    end
    self.maxRating = math.max(maxRating, 100)
    if self.maxRating > 100 then
        self.cachedMaxRating = self.maxRating
    end
end

-- Returns the list of stat types ordered by current rating (highest first),
-- with primary/non-rated stats appended at the end in their STAT_ORDER positions.
-- Equal ratings keep their STAT_ORDER positions. While ratings are secret or not
-- settled, the last real order is used instead.
function BarManager:ComputeSortOrder()
    local IsSecretValue = PDS.Stats.IsSecretValue
    local rated = {}
    local nonRated = {}
    local anySecret = false

    for index, statType in ipairs(PDS.Stats.STAT_ORDER) do
        if PDS.Config.showStats[statType] then
            if PDS.Stats:IsPrimaryStat(statType) then
                table.insert(nonRated, statType)
            else
                local rating = PDS.Stats:GetRating(statType)
                if IsSecretValue(rating) then
                    anySecret = true
                else
                    table.insert(rated, { statType = statType, rating = rating or 0, index = index })
                end
            end
        end
    end

    local trusted = self.valuesSettled and not anySecret
    local remembered = RememberedLayout()
    if not trusted and remembered.order then
        return self:ShownInOrder(remembered.order)
    end

    table.sort(rated, function(a, b)
        if a.rating ~= b.rating then return a.rating > b.rating end
        return a.index < b.index
    end)

    local order = {}
    for _, entry in ipairs(rated) do
        table.insert(order, entry.statType)
    end
    for _, statType in ipairs(nonRated) do
        table.insert(order, statType)
    end

    -- Append any stat types that were secret so they keep a stable slot at the end
    if anySecret then
        for _, statType in ipairs(PDS.Stats.STAT_ORDER) do
            if PDS.Config.showStats[statType] and not PDS.Stats:IsPrimaryStat(statType) then
                local rating = PDS.Stats:GetRating(statType)
                if IsSecretValue(rating) then
                    table.insert(order, statType)
                end
            end
        end
    end

    if trusted then
        remembered.order = order
    end
    return order
end

-- A remembered order, brought up to date with the stats shown now: any turned
-- off since are dropped, and any turned on go at the end.
function BarManager:ShownInOrder(remembered)
    local order, placed = {}, {}
    local function Place(list)
        for _, statType in ipairs(list) do
            if PDS.Config.showStats[statType] and not placed[statType] then
                placed[statType] = true
                table.insert(order, statType)
            end
        end
    end
    Place(remembered)
    Place(PDS.Stats.STAT_ORDER)
    return order
end

-- Whether any stat that can be hidden for reading 0 is unreadable right now.
-- Rate stats never are, so they have no say in the frame's height.
function BarManager:HasSecretValues()
    for _, bar in ipairs(self.bars) do
        if not PDS.Stats:IsRateStat(bar.statType)
            and PDS.Stats.IsSecretValue(PDS.Stats:GetValue(bar.statType)) then
            return true
        end
    end
    return false
end

-- Returns true if the two lists describe the same order
local function SortOrderEquals(a, b)
    if not a or not b then return false end
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

-- Reorders self.bars to match the given stat-type sequence. Bars not in the
-- sequence (e.g., stats that just got toggled off) keep their relative trailing order.
function BarManager:ApplySortOrder(order)
    local byStat = {}
    for _, bar in ipairs(self.bars) do
        byStat[bar.statType] = bar
    end

    local newBars = {}
    local placed = {}
    for _, statType in ipairs(order) do
        local bar = byStat[statType]
        if bar and not placed[statType] then
            table.insert(newBars, bar)
            placed[statType] = true
        end
    end
    for _, bar in ipairs(self.bars) do
        if not placed[bar.statType] then
            table.insert(newBars, bar)
        end
    end
    self.bars = newBars
end

-- Updates all stat bars with latest values, only if they've changed.
-- StatBar reads self.maxRating directly for raw-mode bar fill scaling.
function BarManager:UpdateAllBars()
    local IsSecretValue = PDS.Stats.IsSecretValue
    local layoutDirty = false
    local rawMode = PDS.Config.showRawValues

    if rawMode then
        self:ComputeMaxRating()
    else
        self.maxRating = 0
    end

    if PDS.Config.sortBarsByRating then
        local previousOrder = self.lastAppliedSortOrder
        local newOrder = self:ComputeSortOrder()
        if not SortOrderEquals(previousOrder, newOrder) then
            self:ApplySortOrder(newOrder)
            self.lastAppliedSortOrder = newOrder
            layoutDirty = true
        end
    end

    for _, bar in ipairs(self.bars) do
        local value = PDS.Stats:GetValue(bar.statType)
        local statKey = bar.statType

        if IsSecretValue(value) then
            bar:Update(value)
            bar:UpdateColor()
        else
            if not self.previousValues[statKey] then
                self.previousValues[statKey] = 0
            end

            if value ~= self.previousValues[statKey] then
                local change = value - self.previousValues[statKey]
                -- A rate moves every second; a "+0.4" after each would be noise
                if PDS.Stats:IsRateStat(statKey) then change = nil end
                bar:Update(value, nil, change)
                bar:UpdateColor()
                self.previousValues[statKey] = value
            elseif rawMode then
                bar:Update(value)
                bar:UpdateColor()
            end

        end

        -- Secret values too: a bar hidden for a loading screen's 0, with no
        -- remembered answer, has to come back
        local shouldHide = ShouldHideForZero(value, statKey)
        if shouldHide ~= (bar.hiddenByZero == true) then
            bar.hiddenByZero = shouldHide
            layoutDirty = true
        end
    end

    if layoutDirty then
        self:RelayoutVisibleBars()
        if PDS.Core and PDS.Core.AdjustFrameHeight then
            PDS.Core:AdjustFrameHeight()
        end
    end

    self:UpdateHighestRatingHighlight()
end

-- Clears all hiddenByZero flags and relays out (called when user disables autoHideZeroStats)
function BarManager:ShowAllZeroHiddenBars()
    for _, bar in ipairs(self.bars) do
        bar.hiddenByZero = false
    end
    self:RelayoutVisibleBars()
    if PDS.Core and PDS.Core.AdjustFrameHeight then
        PDS.Core:AdjustFrameHeight()
    end
end

--------------------------------------------------------------------------------
-- Highest Rating Highlight
--------------------------------------------------------------------------------

local HIGHLIGHT_STATS = {
    [PDS.Stats.STAT_TYPES.CRIT] = true,
    [PDS.Stats.STAT_TYPES.HASTE] = true,
    [PDS.Stats.STAT_TYPES.MASTERY] = true,
    [PDS.Stats.STAT_TYPES.VERSATILITY] = true,
}

function BarManager:UpdateHighestRatingHighlight()
    if not PDS.Config.highlightHighestRating then
        for _, bar in ipairs(self.bars) do
            if bar.SetHighestRating then
                bar:SetHighestRating(false)
            end
        end
        self.cachedHighestStatType = nil
        return
    end

    local IsSecretValue = PDS.Stats.IsSecretValue
    local highestRating = 0
    local highestStatType = nil
    local anySecret = false

    for _, bar in ipairs(self.bars) do
        if HIGHLIGHT_STATS[bar.statType] and not bar.hiddenByZero then
            local rating = PDS.Stats:GetRating(bar.statType)
            if IsSecretValue(rating) then
                anySecret = true
            elseif rating > highestRating then
                highestRating = rating
                highestStatType = bar.statType
            end
        end
    end

    -- 12.0.5+: in combat all ratings are secret and can't be compared, so the
    -- loop above produces no winner. Reuse the last known winner so the
    -- highlight (the whole point of this feature) persists through combat.
    if anySecret and highestStatType == nil then
        highestStatType = self.cachedHighestStatType
    else
        self.cachedHighestStatType = highestStatType
    end

    for _, bar in ipairs(self.bars) do
        if bar.SetHighestRating then
            bar:SetHighestRating(bar.statType == highestStatType)
        end
    end
end

--------------------------------------------------------------------------------
-- Bar Resizing
--------------------------------------------------------------------------------

-- Resizes all bars based on current configuration
function BarManager:ResizeBars()
    for _, bar in ipairs(self.bars) do
        bar:UpdateHeight()
        bar:UpdateWidth()
        bar:UpdateTexture()
        bar:UpdateFont()
        bar:UpdateBackgroundOpacity()
    end

    -- Return the total height of all bars for frame adjustment
    return self:CalculateTotalHeight(PDS.Config)
end

--------------------------------------------------------------------------------
-- Frame Height Adjustment
--------------------------------------------------------------------------------

-- Adjusts the frame height based on number of bars and title bar visibility
function BarManager:AdjustFrameHeight(frame, contentFrame, titleBarVisible)
    BaseBarManager.AdjustFrameHeight(self, frame, contentFrame, titleBarVisible, PDS.Config, 0)
end

--------------------------------------------------------------------------------
-- Bar Lookups
--------------------------------------------------------------------------------

-- Gets a bar by its stat type
function BarManager:GetBar(statType)
    for _, bar in ipairs(self.bars) do
        if bar.statType == statType then
            return bar
        end
    end
    return nil
end

return BarManager

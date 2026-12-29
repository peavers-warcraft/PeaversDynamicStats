local addonName, PDS = ...

-- Check for PeaversCommons
local PeaversCommons = _G.PeaversCommons
if not PeaversCommons then
    print("|cffff0000Error:|r " .. addonName .. " requires PeaversCommons to work properly.")
    return
end

-- Check for required PeaversCommons modules
local requiredModules = {"Events", "SlashCommands", "Utils"}
for _, module in ipairs(requiredModules) do
    if not PeaversCommons[module] then
        print("|cffff0000Error:|r " .. addonName .. " requires PeaversCommons." .. module .. " which is missing.")
        return
    end
end

-- Initialize addon namespace and modules
PDS = PDS or {}

-- Module namespaces (initialize them if they don't exist)
PDS.Core = PDS.Core or {}
PDS.UI = PDS.UI or {}
PDS.Utils = PDS.Utils or {}
PDS.Config = PDS.Config or {}
PDS.Stats = PDS.Stats or {}

-- Version information
local function getAddOnMetadata(name, key)
    return C_AddOns.GetAddOnMetadata(name, key)
end

PDS.version = getAddOnMetadata(addonName, "Version") or "1.0.5"
PDS.addonName = addonName
PDS.name = addonName

--------------------------------------------------------------------------------
-- WoW 12.0 API Diagnostics
-- Logs API availability at startup for debugging compatibility issues
--------------------------------------------------------------------------------

local function LogAPIAvailability()
    if not PDS.Config.DEBUG_ENABLED then return end

    local apis = {
        -- Core stat APIs
        { name = "GetHaste", func = GetHaste },
        { name = "GetCritChance", func = GetCritChance },
        { name = "GetSpellCritChance", func = GetSpellCritChance },
        { name = "GetMasteryEffect", func = GetMasteryEffect },
        { name = "GetMastery", func = GetMastery },
        { name = "GetCombatRating", func = GetCombatRating },
        { name = "GetCombatRatingBonus", func = GetCombatRatingBonus },
        { name = "GetSpeed", func = GetSpeed },
        { name = "GetLifesteal", func = GetLifesteal },
        { name = "GetAvoidance", func = GetAvoidance },
        { name = "GetDodgeChance", func = GetDodgeChance },
        { name = "GetParryChance", func = GetParryChance },
        { name = "GetBlockChance", func = GetBlockChance },
        { name = "UnitStat", func = UnitStat },
        -- 12.0 Secret Value API
        { name = "issecretvalue", func = issecretvalue },
        -- Aura APIs (may be restricted in 12.0 combat)
        { name = "C_UnitAuras", func = C_UnitAuras },
        { name = "C_UnitAuras.GetAuraDataByIndex", func = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex },
        -- New stat APIs (may be added in future)
        { name = "C_Attributes", func = C_Attributes },
        { name = "C_Stats", func = C_Stats },
    }

    PDS.Utils.Debug("=== WoW 12.0 API Availability Check ===")
    for _, api in ipairs(apis) do
        local available = api.func ~= nil
        local status = available and "|cff00ff00available|r" or "|cffff0000MISSING|r"
        PDS.Utils.Debug(api.name .. ": " .. status)
    end
    PDS.Utils.Debug("=== End API Check ===")
end

-- Expose for manual testing via /pds debug
PDS.LogAPIAvailability = LogAPIAvailability

-- Function to toggle the stats display
local function ToggleStatsDisplay()
    if PDS.Core.frame:IsShown() then
        PDS.Core.frame:Hide()
    else
        PDS.Core.frame:Show()
    end
end

-- Reachable as PeaversDynamicStats.ToggleDisplay() (see the namespace export below).
-- Deliberately NOT a bare _G.ToggleStatsDisplay: that name is generic enough to collide
-- with any other stats addon, and /pds is the supported way to toggle.
PDS.ToggleDisplay = ToggleStatsDisplay

-- Expose addon namespace globally for PeaversUISetup integration
_G.PeaversDynamicStats = PDS

-- Register slash commands
PeaversCommons.SlashCommands:Register(addonName, "pds", {
    default = function()
        ToggleStatsDisplay()
    end,
    config = function()
        -- Use the addon's own OpenOptions function
        if PDS.ConfigUI and PDS.ConfigUI.OpenOptions then
            PDS.ConfigUI:OpenOptions()
        elseif PDS.Config and PDS.Config.OpenOptionsCommand then
            PDS.Config.OpenOptionsCommand()
        end
    end,
    debug = function()
        -- Toggle debug mode
        PDS.Config.DEBUG_ENABLED = not PDS.Config.DEBUG_ENABLED
        if PDS.Utils and PDS.Utils.Print then
            if PDS.Config.DEBUG_ENABLED then
                PDS.Utils.Print("Debug mode ENABLED - Check for detailed messages")
            else
                PDS.Utils.Print("Debug mode DISABLED")
            end
        end
        PDS.Config:Save()
    end,
    -- Special command for rogue versatility problems
    fixrogue = function()
        -- Toggle talent adjustments
        PDS.Config.enableTalentAdjustments = not PDS.Config.enableTalentAdjustments
        if PDS.Utils and PDS.Utils.Print then
            if PDS.Config.enableTalentAdjustments then
                PDS.Utils.Print("Talent adjustments (Thief's Versatility fix) ENABLED")
            else
                PDS.Utils.Print("Talent adjustments (Thief's Versatility fix) DISABLED")
            end
        end
        -- Update bars
        if PDS.BarManager then
            PDS.BarManager:UpdateAllBars()
        end
        PDS.Config:Save()
    end
})

-- Initialize addon using the PeaversCommons Events module
PeaversCommons.Events:Init(addonName, function()
    -- Initialize localization (stat names)
    if PDS.Stats and PDS.Stats.InitializeStatNames then
        PDS.Stats:InitializeStatNames()
    end
    
    -- Make sure Stats is initialized if possible
    if PDS.Stats.Initialize then
        PDS.Stats:Initialize()
    end
    
    -- Make sure Config is properly loaded and initialized
    if not PDS.Config or not PDS.Config.Save then
        -- Create a minimal Config if something went wrong
        -- Use PDS.Utils.Print if initialized
        if PDS.Utils and PDS.Utils.Print then
            PDS.Utils.Print("Config module not properly loaded, using defaults")
        -- Or use PeaversCommons.Utils.Print if available
        elseif PeaversCommons and PeaversCommons.Utils and PeaversCommons.Utils.Print then
            PeaversCommons.Utils.Print("DynamicStats: Config module not properly loaded, using defaults")
        -- Fallback to direct printing if nothing else works
        else
            print("|cff3abdf7Peavers|rDynamicStats: Config module not properly loaded, using defaults")
        end
        
        PDS.Config = {
            enabled = true,
            showTitleBar = true,
            bgAlpha = 0.8,
            showOverflowBars = true,
            showStatChanges = true,
            showRatings = true,
            Save = function() end -- No-op function
        }
    else
        -- Config exists, make sure it's properly initialized
        if PDS.Config.Initialize then
            PDS.Config:Initialize()
        end
    end

    -- Register with GlobalAppearance if using global appearance
    if PDS.Config.useGlobalAppearance and PeaversCommons.GlobalAppearance then
        PeaversCommons.GlobalAppearance:RegisterAddon("PeaversDynamicStats", PDS.Config, function(key, value)
            -- Refresh UI when global appearance changes
            if PDS.BarManager and PDS.Core and PDS.Core.contentFrame then
                PDS.BarManager:CreateBars(PDS.Core.contentFrame)
                PDS.Core:AdjustFrameHeight()
            end
            -- Update frame background
            if PDS.Core and PDS.Core.frame then
                PDS.Core.frame:SetBackdropColor(
                    PDS.Config.bgColor.r,
                    PDS.Config.bgColor.g,
                    PDS.Config.bgColor.b,
                    PDS.Config.bgAlpha
                )
            end
        end)
    end

    -- Initialize template management
    if PDS.TemplateUI and PDS.TemplateUI.Initialize then
        PDS.TemplateUI:Initialize()
    end

    -- Initialize configuration UI
    if PDS.ConfigUI and PDS.ConfigUI.Initialize then
        PDS.ConfigUI:Initialize()
    end
    
    -- Initialize patrons support
    if PDS.Patrons and PDS.Patrons.Initialize then
        PDS.Patrons:Initialize()
    end
    
    -- Initialize core components
    PDS.Core:Initialize()

    -- After Core, because it registers the frame Core builds.
    if PDS.EditMode then
        PDS.EditMode:Register()
    end

    -- Log API availability for 12.0 compatibility debugging
    LogAPIAvailability()

    -- Register event handlers. The unit events fire for everyone in the group,
    -- so they are filtered to the player by the client: in combat the UNIT_AURA
    -- payload can be secret, and comparing its unit token in Lua would error.
    local function RefreshBars()
        if PDS.BarManager and PDS.BarManager.UpdateAllBars then
            PDS.BarManager:UpdateAllBars()
        end
    end

    local playerEvents = CreateFrame("Frame")
    playerEvents:RegisterUnitEvent("UNIT_STATS", "player")
    playerEvents:RegisterUnitEvent("UNIT_AURA", "player")
    playerEvents:RegisterUnitEvent("UNIT_SPELL_HASTE", "player")
    -- WoW Forever's attack and spell power bars. Retail offers neither, so it
    -- skips the extra refreshes.
    if PDS.Stats and PDS.Stats.isForever then
        playerEvents:RegisterUnitEvent("UNIT_ATTACK_POWER", "player")
        playerEvents:RegisterUnitEvent("UNIT_RANGED_ATTACK_POWER", "player")
        playerEvents:RegisterEvent("SPELL_POWER_CHANGED")
    end
    playerEvents:SetScript("OnEvent", RefreshBars)

    -- MP/s and HP/s (see Stats.lua). Their events are registered only while
    -- their bars are shown; CreateBars re-evaluates that on every rebuild.
    local Stats = PDS.Stats
    local HEALTH_REGEN, MANA_REGEN = Stats.STAT_TYPES.HEALTH_REGEN, Stats.STAT_TYPES.MANA_REGEN
    local regenEvents = CreateFrame("Frame")
    local healthTicker, ruleTimer

    local function UpdateRegenBar(statType)
        if PDS.BarManager and PDS.BarManager.UpdateBar then
            PDS.BarManager:UpdateBar(statType)
        end
    end

    local function StopHealthTicker()
        if healthTicker then
            healthTicker:Cancel()
            healthTicker = nil
        end
    end

    -- The measured rate ages out on its own, so it is redrawn once a second
    -- while it still has gains in its window, and not at all otherwise.
    local function StartHealthTicker()
        if healthTicker then return end
        healthTicker = C_Timer.NewTicker(1, function()
            UpdateRegenBar(HEALTH_REGEN)
            if not Stats:HealthRateDecaying() then
                StopHealthTicker()
            end
        end)
    end

    regenEvents:SetScript("OnEvent", function(_, event, _, _, spellID)
        if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
            if Stats:SampleHealth() then
                UpdateRegenBar(HEALTH_REGEN)
                StartHealthTicker()
            end
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            -- Forever: the five-second rule starts now, and the bar goes back
            -- to the resting rate when it ends
            if Stats:OnPlayerSpellCast(spellID) then
                UpdateRegenBar(MANA_REGEN)
                if ruleTimer then ruleTimer:Cancel() end
                ruleTimer = C_Timer.NewTimer(Stats.FIVE_SECOND_RULE + 0.05, function()
                    ruleTimer = nil
                    UpdateRegenBar(MANA_REGEN)
                end)
            end
        else
            -- A form change, or (retail) entering or leaving combat
            UpdateRegenBar(MANA_REGEN)
        end
    end)

    function PDS.UpdateRegenEvents()
        local show = PDS.Config.showStats or {}
        regenEvents:UnregisterAllEvents()
        StopHealthTicker()
        if show[MANA_REGEN] then
            regenEvents:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
            if Stats.isForever then
                regenEvents:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
            else
                regenEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
                regenEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
            end
        end
        if show[HEALTH_REGEN] and Stats.healthRegenMeasured then
            regenEvents:RegisterUnitEvent("UNIT_HEALTH", "player")
            regenEvents:RegisterUnitEvent("UNIT_MAXHEALTH", "player")
            Stats:SampleHealth()
            if Stats:HealthRateDecaying() then
                StartHealthTicker()
            end
        end
    end
    PDS.UpdateRegenEvents()

    -- Rating changes that arrive without an aura on the player
    PeaversCommons.Events:RegisterEvent("COMBAT_RATING_UPDATE", RefreshBars)
    PeaversCommons.Events:RegisterEvent("MASTERY_UPDATE", RefreshBars)

    -- Stats are still readable while a restriction is activating; once it is
    -- active they turn secret. Taking one last reading here means the sort
    -- order, highest-stat highlight and change baseline that hold through
    -- combat match the pull, not whenever a stat last happened to change.
    PeaversCommons.Events:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", function(_, _, state)
        if state == Enum.AddOnRestrictionState.Activating then
            RefreshBars()
        elseif state == Enum.AddOnRestrictionState.Inactive then
            -- Stats are readable again, but not until this event is over
            C_Timer.After(1, function()
                RefreshBars()
                PDS.Core:SettleFramePosition()
            end)
        end
    end)

    PeaversCommons.Events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function()
        if PDS.BarManager and PDS.BarManager.UpdateAllBars then
            PDS.BarManager:UpdateAllBars()
        end
    end)

    -- PLAYER_SPECIALIZATION_CHANGED also fires on every level-up and for other
    -- units, without the player's spec actually changing. Track the last seen
    -- specID so the profile reload below only runs on a real spec change,
    -- otherwise leveling up resets bars/position to the stored profile state (#44).
    local lastSpecID
    PeaversCommons.Events:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", function(_, unit)
        if unit and unit ~= "player" then return end

        local specID = PDS.Config:GetSpecialization()
        if not specID then return end

        -- The first time the spec can be read at all is not a change, so record
        -- it and do nothing. This is what #45 was: the login baseline below can
        -- fail to seed - GetSpecialization is nil before level 10, and
        -- GetSpecializationInfo can still be nil 100ms into login, which is all
        -- the time it is given - and it only gets one attempt per session. With
        -- lastSpecID left nil, the session's first PLAYER_SPECIALIZATION_CHANGED
        -- passed the guard and reloaded the profile, putting bars and position
        -- back to their stored state on the next level-up. Treating the first
        -- reading as a baseline makes a missed seed harmless rather than
        -- load-bearing.
        if lastSpecID == nil then
            lastSpecID = specID
            return
        end

        if specID == lastSpecID then return end
        lastSpecID = specID

        -- Save current settings for the previous spec
        PDS.Config:Save()

        -- Update identifiers for new spec (fixes stale currentSpec)
        if PDS.Config.UpdateCurrentIdentifiers then
            PDS.Config:UpdateCurrentIdentifiers()
        end

        -- Load the new spec's settings
        if PDS.Config.Load then
            PDS.Config:Load()
        end

        -- Check if there's a template assigned to this spec for auto-apply
        local templateName = PDS.Config:GetSpecTemplate()
        if templateName and PDS.TemplateUI then
            -- Verify template still exists
            local templates = PeaversDynamicStatsDB and PeaversDynamicStatsDB.templates or {}
            if templates[templateName] then
                PDS.TemplateUI:ApplyTemplate(templateName)
                if PDS.Utils then
                    PDS.Utils.Print(string.format("Auto-applied template '%s' for this spec", templateName))
                end
            else
                -- Template was deleted, clear the mapping
                PDS.Config:SetSpecTemplate(nil)
            end
        end

        -- Update layout for growth anchor (title bar and content frame positioning)
        if PDS.Core and PDS.Core.UpdateLayoutForGrowthAnchor then
            PDS.Core:UpdateLayoutForGrowthAnchor()
        end

        -- Recreate bars with new profile's settings (including growth anchor)
        if PDS.BarManager and PDS.Core and PDS.Core.contentFrame then
            PDS.BarManager:CreateBars(PDS.Core.contentFrame)
            PDS.Core:AdjustFrameHeight()
        end

        -- Reapply frame position from loaded profile, now the height is final
        if PDS.Core and PDS.Core.ApplyFramePosition then
            PDS.Core:ApplyFramePosition()
        end

        -- Refresh Config UI to reflect new profile values
        if PDS.ConfigUI and PDS.ConfigUI.RefreshUI then
            PDS.ConfigUI:RefreshUI()
        end
    end)

    PeaversCommons.Events:RegisterEvent("PLAYER_REGEN_DISABLED", function()
        PDS.Core.inCombat = true
        -- Update visibility based on display mode and combat status
        if PDS.Core.UpdateFrameVisibility then
            PDS.Core:UpdateFrameVisibility()
        end
    end)

    PeaversCommons.Events:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        PDS.Core.inCombat = false
        -- Update visibility based on display mode and combat status
        if PDS.Core.UpdateFrameVisibility then
            PDS.Core:UpdateFrameVisibility()
        end
        -- Save settings when combat ends
        PDS.Config:Save()
        -- Only does anything when login itself was in combat
        if not PDS.Core.positionSettled then
            C_Timer.After(1, function() PDS.Core:SettleFramePosition() end)
        end

        -- WoW 12.0: Refresh talent cache after combat ends (aura APIs now accessible)
        if PDS.Stats and PDS.Stats.combatCache then
            PDS.Stats.combatCache.talentAdjustments = {}
            PDS.Stats.combatCache.lastUpdateTime = 0
            if PDS.Config.DEBUG_ENABLED then
                PDS.Utils.Debug("Combat ended - cleared talent adjustment cache for refresh")
            end
        end
    end)

    PeaversCommons.Events:RegisterEvent("PLAYER_LOGOUT", function()
        PDS.Config:Save()
    end)

    -- Update visibility when group composition changes (for PARTY_ONLY / RAID_ONLY modes)
    PeaversCommons.Events:RegisterEvent("GROUP_ROSTER_UPDATE", function()
        if PDS.Core and PDS.Core.UpdateFrameVisibility then
            PDS.Core:UpdateFrameVisibility()
        end
    end)

    -- Bars are created during ADDON_LOADED, before the spec API is ready.
    -- Recreate them once we've entered the world so PRIMARY_STAT (which
    -- depends on the active spec) resolves to the correct color/value.
    local primaryStatRefreshed = false
    -- Counts loading screens, so a timer started before one does nothing after it
    local worldVisit = 0
    PeaversCommons.Events:RegisterEvent("PLAYER_LEAVING_WORLD", function()
        worldVisit = worldVisit + 1
        PDS.BarManager.valuesSettled = false
    end)
    PeaversCommons.Events:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        -- Late enough for stats, spec profile and UI scale to have arrived
        local visit = worldVisit
        C_Timer.After(3, function()
            if visit ~= worldVisit then return end
            PDS.BarManager.valuesSettled = true
            RefreshBars()
            PDS.Core:SettleFramePosition()
        end)

        if primaryStatRefreshed then return end
        primaryStatRefreshed = true
        C_Timer.After(0.1, function()
            -- Baseline the current spec so the PLAYER_SPECIALIZATION_CHANGED
            -- handler above can tell real spec changes from level-up noise
            lastSpecID = PDS.Config:GetSpecialization() or lastSpecID
            if PDS.Config and PDS.Config.UpdateCurrentIdentifiers then
                PDS.Config:UpdateCurrentIdentifiers()
            end
            if PDS.BarManager and PDS.Core and PDS.Core.contentFrame then
                PDS.BarManager:CreateBars(PDS.Core.contentFrame)
                PDS.Core:AdjustFrameHeight()
            end
        end)
    end)

    C_Timer.After(0.5, function()
        PeaversCommons.SettingsUI:CreateRedirectPage(PDS, "PeaversDynamicStats", "Peavers Dynamic Stats")
    end)
    -- Register with PeaversConfig registry
    if PeaversCommons.ConfigRegistry then
        PeaversCommons.ConfigRegistry:Register({
            name = "PeaversDynamicStats",
            displayName = "Dynamic Stats",
            description = "Real-time character stat tracking and display",
            addonRef = PDS,
            config = PDS.Config,
            pages = PDS.ConfigUI:GetPages(),
            order = 2,
        })
    end
end, {
	suppressAnnouncement = true
})

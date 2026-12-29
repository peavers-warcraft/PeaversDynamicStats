local addonName, PDS = ...
local Core = {}
PDS.Core = Core

Core.inCombat = false

function Core:Initialize()
	PDS.Stats:InitializeBaseValues()
	
	if PDS.Config and PDS.Config.InitializeStatSettings then
		PDS.Config:InitializeStatSettings()
	end
	
	if PDS.StatHistory then
		PDS.StatHistory:Initialize()
	end
	
	-- Set up auto-save hook for whenever settings are modified
	local autoSaveTimer = nil
	local function QueueSettingsSave()
		-- Cancel any pending timer to avoid multiple rapid saves
		if autoSaveTimer then 
			autoSaveTimer:Cancel()
		end
		
		-- Set a new timer to save settings after a short delay
		autoSaveTimer = C_Timer.NewTimer(2, function()
			if PDS.Config then
				PDS.Config:Save()
				autoSaveTimer = nil
			end
		end)
	end
	
	-- Register an event to catch settings changes
	local settingsFrame = CreateFrame("Frame")
	settingsFrame:RegisterEvent("VARIABLES_LOADED")
	settingsFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
	settingsFrame:RegisterEvent("ADDON_LOADED")
	settingsFrame:SetScript("OnEvent", function(_, event, ...)
		if event == "ADDON_LOADED" and ... == addonName then
			QueueSettingsSave()
		elseif event == "VARIABLES_LOADED" or event == "PLAYER_ENTERING_WORLD" then
			QueueSettingsSave()
		end
	end)
	
	self.frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	self.frame:SetSize(PDS.Config.frameWidth, PDS.Config.frameHeight)
	self.frame:SetBackdrop({
		bgFile = "Interface\\BUTTONS\\WHITE8X8",
		edgeFile = "Interface\\BUTTONS\\WHITE8X8",
		tile = true, tileSize = 16, edgeSize = 1,
	})
	self.frame:SetBackdropColor(PDS.Config.bgColor.r, PDS.Config.bgColor.g, PDS.Config.bgColor.b, PDS.Config.bgAlpha)
	self.frame:SetBackdropBorderColor(0, 0, 0, PDS.Config.bgAlpha)

	local titleBar = PDS.TitleBar:Create(self.frame)
	self.titleBar = titleBar

	self.contentFrame = CreateFrame("Frame", nil, self.frame)
	-- Initial anchors will be set by UpdateLayoutForGrowthAnchor
	self.contentFrame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -20)
	self.contentFrame:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", 0, 0)

	-- Update layout based on growth anchor setting (repositions title bar and content)
	self:UpdateLayoutForGrowthAnchor()
	self:UpdateTitleBarVisibility()

	PDS.BarManager:CreateBars(self.contentFrame)
	self:AdjustFrameHeight()
	self:ApplyFramePosition()
	self:UpdateFrameLock()

	self.inCombat = InCombatLockdown()
	self:UpdateFrameVisibility()
end

function Core:AdjustFrameHeight()
	PDS.BarManager:AdjustFrameHeight(self.frame, self.contentFrame, PDS.Config.showTitleBar)
end

function Core:UpdateFrameLock()
	local PeaversCommons = _G.PeaversCommons
	PeaversCommons.FrameLock:ApplyFromConfig(
		self.frame,
		self.contentFrame,
		PDS.Config,
		function() self:OnFrameMoved() end
	)
end

function Core:UpdateTitleBarVisibility()
	if self.titleBar then
		if PDS.Config.showTitleBar then
			self.titleBar:Show()
		else
			self.titleBar:Hide()
		end

		-- Update layout based on growth anchor
		self:UpdateLayoutForGrowthAnchor()
		self:AdjustFrameHeight()
		self:UpdateFrameLock()
	end
end

-- Whether bars stack upward from the bottom edge rather than down from the top
local function GrowsFromBottom()
	local growthAnchor = PDS.Config.growthAnchor or "TOPLEFT"
	return growthAnchor:find("^BOTTOM") ~= nil
end

-- Updates the layout of title bar and content frame based on growth anchor
-- For bottom anchors, title bar goes at bottom and content grows upward
function Core:UpdateLayoutForGrowthAnchor()
	local isBottomAnchor = GrowsFromBottom()
	local titleBarHeight = PDS.Config.showTitleBar and 20 or 0

	-- Clear existing anchor points
	self.contentFrame:ClearAllPoints()
	if self.titleBar then
		self.titleBar:ClearAllPoints()
	end

	if isBottomAnchor then
		-- Title bar at bottom, content above it
		if self.titleBar and PDS.Config.showTitleBar then
			self.titleBar:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 0, 0)
			self.titleBar:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", 0, 0)
		end
		self.contentFrame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, 0)
		self.contentFrame:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", 0, titleBarHeight)
	else
		-- Title bar at top (default), content below it
		if self.titleBar and PDS.Config.showTitleBar then
			self.titleBar:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, 0)
			self.titleBar:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", 0, 0)
		end
		self.contentFrame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -titleBarHeight)
		self.contentFrame:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", 0, 0)
	end
end

-- The saved anchor point, moved to the edge the bars grow from
local function PinnedPoint()
	local point = PDS.Config.framePoint or "CENTER"
	local side = point:match("LEFT$") or point:match("RIGHT$") or ""
	return (GrowsFromBottom() and "BOTTOM" or "TOP") .. side
end

-- Applies frame position from current Config values
-- Call this after loading a profile to update the physical frame position
-- Supports both absolute positioning (UIParent) and relative anchoring (to another frame)
function Core:ApplyFramePosition()
	if not self.frame or not PDS.Config then return end

	self.frame:ClearAllPoints()
	self.anchoredToFrame = false

	-- Check if we should anchor to another frame
	local anchorFrameName = PDS.Config.anchorFrame
	if anchorFrameName and anchorFrameName ~= "" then
		local anchorFrame = _G[anchorFrameName]
		if anchorFrame and anchorFrame.IsShown and anchorFrame:IsShown() then
			-- Use relative anchoring to the specified frame
			self.frame:SetPoint(
				PDS.Config.anchorPoint or "TOPLEFT",
				anchorFrame,
				PDS.Config.anchorRelPoint or "BOTTOMLEFT",
				PDS.Config.anchorOffsetX or 0,
				PDS.Config.anchorOffsetY or -5
			)
			self.anchoredToFrame = true
			return
		end
		-- Anchor frame not found or not visible, fall through to absolute positioning
	end

	-- Fallback to absolute positioning relative to UIParent
	self.frame:SetPoint(
		PDS.Config.framePoint or "CENTER",
		PDS.Config.frameX or 0,
		PDS.Config.frameY or 0
	)

	-- A profile or template can bring in a position that is not pinned yet. Its
	-- stats may still be changing with the spec, and in combat zero bars are on
	-- show, so wait for a height that can be trusted. If combat is still going
	-- by then, PLAYER_REGEN_ENABLED tries again.
	if self.positionSettled and PinnedPoint() ~= (PDS.Config.framePoint or "CENTER") then
		self.positionSettled = false
		C_Timer.After(1, function() self:SettleFramePosition() end)
	end
end

-- Where an anchor point sits between the bottom (0) and the top (1) of a frame
local function VerticalFraction(point)
	if point:find("^TOP") then return 1 end
	if point:find("^BOTTOM") then return 0 end
	return 0.5
end

-- Re-anchors the frame, without moving it, by the edge its bars grow from.
--
-- The frame changes height whenever a stat reaches or leaves zero, and it
-- resizes around its anchor point. A drag leaves whichever point is nearest on
-- screen, and the default is RIGHT, so the edge the bars start from used to
-- shift by half or all of each change. Held by that edge, only the far end moves.
--
-- The conversion depends on the current height, so a position loaded from disk
-- waits for SettleFramePosition. One the user has just dropped is right at the
-- height on screen, and passes `dropped` to be pinned straight away.
function Core:PinFramePosition(dropped)
	if not (self.positionSettled or dropped) or not self.frame or self.anchoredToFrame then return end

	local point = PDS.Config.framePoint or "CENTER"
	local pinned = PinnedPoint()
	if pinned == point then return end

	local x = PDS.Config.frameX or 0
	local y = (PDS.Config.frameY or 0)
		+ (VerticalFraction(pinned) - VerticalFraction(point)) * (self.frame:GetHeight() - UIParent:GetHeight())

	PDS.Config.framePoint = pinned
	PDS.Config.frameX = x
	PDS.Config.frameY = y

	self.frame:ClearAllPoints()
	self.frame:SetPoint(pinned, x, y)
end

-- Call after a drag has written the frame's new position to Config
function Core:OnFrameMoved()
	-- A drag detaches the frame from the one it was anchored to
	self.anchoredToFrame = false
	self:PinFramePosition(true)
	PDS.Config:Save()
end

-- Allows pinning loaded positions from here on. During login, stats read as zero
-- and the UI scale may not be applied yet; in combat and battlegrounds, stats
-- are secret and zero bars can be visible. Converting a saved position at either height would save the
-- wrong place.
function Core:SettleFramePosition()
	if self.positionSettled or InCombatLockdown() then return end
	if not PDS.BarManager.valuesSettled or PDS.BarManager:HasSecretValues() then return end
	PDS.BarManager:UpdateAllBars()
	self.positionSettled = true
	self:PinFramePosition()
end

-- Updates frame visibility based on display mode setting
-- Display modes: ALWAYS, PARTY_ONLY, RAID_ONLY, PARTY_AND_RAID
function Core:UpdateFrameVisibility()
	local PeaversCommons = _G.PeaversCommons
	PeaversCommons.VisibilityManager:UpdateVisibility(self.frame, PDS.Config, self.inCombat)
end

return Core

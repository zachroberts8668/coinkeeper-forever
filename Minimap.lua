-- Coinkeeper: minimap button, plus a LibDataBroker feed for Titan Panel,
-- ElvUI, Bazooka and similar bars (only if one of them loaded the library).
local ADDON, ns = ...

local button, ldb

local function OnClick(_, mouseButton)
  if mouseButton == "RightButton" then ns.OpenOptions() else ns.ToggleChart() end
end

local function UpdatePosition()
  local angle = math.rad(ns.db.minimap.angle or 200)
  local radius = (Minimap:GetWidth() / 2) + 5
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function CreateButton()
  local b = CreateFrame("Button", "CoinkeeperMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(20, 20)
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetPoint("TOPLEFT", 7, -5)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(17, 17)
  icon:SetTexture(ns.ICON)
  icon:SetPoint("TOPLEFT", 7, -6)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetPoint("TOPLEFT")

  b:SetScript("OnClick", OnClick)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      ns.db.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
      UpdatePosition()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    ns.FillTooltip(GameTooltip)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  button = b
end

function ns.UpdateMinimapVisibility()
  if button then button:SetShown(not ns.db.minimap.hide) end
end

ns.OnReady(function()
  CreateButton()
  UpdatePosition()
  ns.UpdateMinimapVisibility()

  local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
  if LDB then
    ldb = LDB:NewDataObject("Coinkeeper Forever", {
      type = "data source",
      text = "",
      icon = ns.ICON,
      OnClick = OnClick,
      OnTooltipShow = function(tt) ns.FillTooltip(tt) end,
    })
  end
end)

ns.OnChange(function()
  if ldb and ns.session then
    ldb.text = ns.Coins(ns.session.lastMoney - ns.session.startMoney, true)
  end
end)

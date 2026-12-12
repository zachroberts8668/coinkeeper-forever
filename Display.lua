-- Coinkeeper: the small on-screen session box, plus the shared tooltip.
local ADDON, ns = ...

local abs, format = math.abs, string.format
local display

-- Shared by the display box, minimap button and data broker.
function ns.FillTooltip(tt)
  local s = ns.session
  if not s then return end
  local net = s.lastMoney - s.startMoney
  local dur = time() - s.start
  tt:AddLine("|cffffd700Coinkeeper|r Forever")
  tt:AddDoubleLine("Session length", ns.Duration(dur), 1, 1, 1, 1, 1, 1)
  tt:AddDoubleLine("Earned", ns.Coins(s.earned), 1, 1, 1)
  tt:AddDoubleLine("Spent", ns.Coins(s.spent), 1, 1, 1)
  tt:AddDoubleLine("Net", ns.Coins(net, true), 1, 1, 1)
  local ph = ns.PerHour(net, dur)
  if ph then tt:AddDoubleLine("Per hour", ns.Coins(ph, true), 1, 1, 1) end
  if (s.lootValue or 0) > 0 then
    tt:AddDoubleLine("Looted items (est.)", ns.Coins(s.lootValue), 1, 1, 1)
  end

  local income = ns.SortedCategories(s.income)
  if #income > 0 then
    tt:AddLine(" ")
    tt:AddLine("Top income")
    for i = 1, math.min(3, #income) do
      local c = income[i]
      tt:AddDoubleLine("  " .. c.label, ns.Coins(c.amount), c.color[1], c.color[2], c.color[3])
    end
  end

  local g = ns.db.goal
  if g then
    tt:AddLine(" ")
    local have = ns.GoalProgress()
    tt:AddDoubleLine("Goal: " .. (g.label or "savings"), format("%d%%", math.min(100, have / g.target * 100)), 1, 0.82, 0, 1, 1, 1)
    if have < g.target then
      local rate = ns.RecentRate()
      if rate and rate > 0 then
        tt:AddDoubleLine("  Time to goal", "~" .. ns.Duration((g.target - have) / rate * 3600) .. " played", 0.7, 0.7, 0.7, 1, 1, 1)
      end
    end
  end

  tt:AddLine(" ")
  tt:AddLine("Click: charts   Right-click: options", 0.6, 0.6, 0.6)
end

local function Layout()
  local f = display
  local h = 54
  local s = ns.session
  local showLoot = ns.db.showLootValue and (s.lootValue or 0) > 0
  f.loot:SetShown(showLoot)
  if showLoot then h = h + 14 end
  local g = ns.db.goal
  f.goal:SetShown(g ~= nil)
  f.goal:ClearAllPoints()
  f.goal:SetPoint("TOPLEFT", showLoot and f.loot or f.sub, "BOTTOMLEFT", 0, -5)
  if g then h = h + 18 end
  f:SetHeight(h)
end

local function Update()
  if not display or not ns.session then return end
  local s = ns.session
  local net = s.lastMoney - s.startMoney
  local dur = time() - s.start
  display.value:SetText(ns.Coins(net, true))
  local ph = ns.PerHour(net, dur)
  display.sub:SetText(format("%s  |cff888888·|r  %s/hr", ns.Duration(dur), ph and ns.ShortCoins(ph) or "--"))
  display.loot:SetText("Loot value: " .. ns.Coins(s.lootValue or 0))

  local g = ns.db.goal
  if g then
    local have = ns.GoalProgress()
    local pct = math.min(1, have / g.target)
    display.goal:SetValue(pct)
    display.goal.text:SetText(format("%s  %d%%", g.label or ns.ShortCoins(g.target), pct * 100))
  end
  Layout()
end

local function Create()
  local f = CreateFrame("Frame", "CoinkeeperDisplay", UIParent, ns.BACKDROP_TEMPLATE)
  f:SetSize(210, 54)
  ns.Backdrop(f)
  f:SetBackdropColor(0, 0, 0, 0.75)
  f:SetBackdropBorderColor(0.85, 0.68, 0.2, 1)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")

  local pos = ns.db.pos
  if pos then
    f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 250)
  end

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", 10, -8)
  title:SetText("This session")

  f.value = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.value:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)

  f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.sub:SetPoint("TOPLEFT", f.value, "BOTTOMLEFT", 0, -3)

  f.loot = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.loot:SetPoint("TOPLEFT", f.sub, "BOTTOMLEFT", 0, -3)

  local goal = CreateFrame("StatusBar", nil, f)
  goal:SetSize(190, 12)
  goal:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  goal:SetStatusBarColor(0.85, 0.68, 0.2)
  goal:SetMinMaxValues(0, 1)
  local bg = goal:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.15, 0.15, 0.15, 0.9)
  goal.text = goal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  goal.text:SetPoint("CENTER")
  f.goal = goal

  f:SetScript("OnDragStart", function(self)
    if not ns.db.locked then self:StartMoving() end
  end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    ns.db.pos = { p, rp, x, y }
  end)
  -- A mouse-up near the mouse-down point is a click; anything else was a drag.
  f:SetScript("OnMouseDown", function(self) self.downX, self.downY = GetCursorPosition() end)
  f:SetScript("OnMouseUp", function(self, button)
    local x, y = GetCursorPosition()
    if not self.downX or abs(x - self.downX) > 4 or abs(y - self.downY) > 4 then return end
    if button == "LeftButton" then ns.ToggleChart()
    elseif button == "RightButton" then ns.OpenOptions() end
  end)
  f:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    ns.FillTooltip(GameTooltip)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)

  display = f
end

function ns.UpdateDisplayVisibility()
  if display then display:SetShown(ns.db.showDisplay) end
end

ns.OnReady(function()
  Create()
  ns.UpdateDisplayVisibility()
  Update()
end)
ns.OnChange(Update)

-- Coinkeeper: settings panel and slash commands.
local ADDON, ns = ...

local format = string.format

StaticPopupDialogs["COINKEEPER_RESET"] = {
  text = "Delete all Coinkeeper Forever history for %s?",
  button1 = YES, button2 = NO,
  OnAccept = function()
    ns.ResetCharacter()
    ns.Print("history reset.")
  end,
  timeout = 0, whileDead = true, hideOnEscape = true,
}

---------------------------------------------------------------------------
-- Settings panel
---------------------------------------------------------------------------
local panel = CreateFrame("Frame")
panel.name = "Coinkeeper Forever"
local refreshers = {}
local y = -56

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("|cffffd700Coinkeeper|r Forever")
local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
subtitle:SetText("Gold tracking per login session. Type /ck help for commands.")

local function Header(text)
  y = y - 8
  local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  fs:SetPoint("TOPLEFT", 16, y)
  fs:SetText(text)
  y = y - 22
end

local function Check(label, get, set)
  local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  cb:SetPoint("TOPLEFT", 20, y)
  local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  fs:SetText(label)
  cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
  refreshers[#refreshers + 1] = function() cb:SetChecked(get()) end
  y = y - 28
end

local function Input(label, width, get, set)
  local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  fs:SetPoint("TOPLEFT", 24, y - 4)
  fs:SetText(label)
  local eb = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
  eb:SetSize(width, 20)
  eb:SetPoint("LEFT", fs, "RIGHT", 12, 0)
  eb:SetAutoFocus(false)
  local function commit(self)
    set(self:GetText())
    self:SetText(get())
    self:ClearFocus()
  end
  eb:SetScript("OnEnterPressed", commit)
  eb:SetScript("OnEditFocusLost", function(self) set(self:GetText()); self:SetText(get()) end)
  eb:SetScript("OnEscapePressed", function(self) self:SetText(get()); self:ClearFocus() end)
  refreshers[#refreshers + 1] = function() eb:SetText(get()) end
  y = y - 30
end

local function GoldText(copper)
  if not copper or copper <= 0 then return "0" end
  return tostring(math.floor(copper / 10000))
end

Header("Display")
Check("Show the session box", function() return ns.db.showDisplay end,
  function(v) ns.db.showDisplay = v; ns.UpdateDisplayVisibility() end)
Check("Lock the session box in place", function() return ns.db.locked end,
  function(v) ns.db.locked = v end)
Check("Show looted item value in the session box", function() return ns.db.showLootValue end,
  function(v) ns.db.showLootValue = v; ns.Fire("data") end)
Check("Show minimap button", function() return not ns.db.minimap.hide end,
  function(v) ns.db.minimap.hide = not v; ns.UpdateMinimapVisibility() end)

Header("Tracking")
Check("Price looted items with TSM / Auctionator when installed (otherwise vendor price)",
  function() return ns.db.useMarketPrices end, function(v) ns.db.useMarketPrices = v end)
Input("Milestone alert every (gold, 0 = off):", 80, function() return GoldText(ns.db.alertStep) end,
  function(text) ns.db.alertStep = ns.ParseMoney(text) or 0 end)
Input("Trend line averages over (sessions/days/weeks, 0 = off):", 50,
  function() return tostring(ns.db.maWindow or 0) end,
  function(text) ns.db.maWindow = math.max(0, math.floor(tonumber(text) or 0)); ns.Fire("data") end)

Header("Savings goal")
Input("Target (gold, 0 = no goal):", 100, function() return ns.db.goal and GoldText(ns.db.goal.target) or "0" end,
  function(text)
    local target = ns.ParseMoney(text)
    local g = ns.db.goal
    ns.SetGoal(target, g and g.label, g and g.scope)
  end)
Input("Goal name:", 180, function() return ns.db.goal and ns.db.goal.label or "" end,
  function(text)
    if ns.db.goal then
      text = strtrim(text or "")
      ns.db.goal.label = text ~= "" and text or nil
      ns.Fire("data")
    end
  end)
Check("Count gold on all my characters toward the goal", function() return ns.db.goal and ns.db.goal.scope == "account" end,
  function(v)
    if ns.db.goal then
      ns.db.goal.scope = v and "account" or "char"
      ns.db.goal.reached = ns.GoalProgress() >= ns.db.goal.target
      ns.Fire("data")
    end
  end)

y = y - 10
local newBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
newBtn:SetSize(160, 24)
newBtn:SetPoint("TOPLEFT", 20, y)
newBtn:SetText("Start new session")
newBtn:SetScript("OnClick", function() ns.StartNewSession(); ns.Print("started a new session.") end)
local resetBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
resetBtn:SetSize(200, 24)
resetBtn:SetPoint("LEFT", newBtn, "RIGHT", 10, 0)
resetBtn:SetText("Reset this character's history")
resetBtn:SetScript("OnClick", function() StaticPopup_Show("COINKEEPER_RESET", ns.charKey) end)

panel:SetScript("OnShow", function()
  if not ns.db then return end
  for _, fn in ipairs(refreshers) do fn() end
end)

local category
if Settings and Settings.RegisterCanvasLayoutCategory then
  category = Settings.RegisterCanvasLayoutCategory(panel, "Coinkeeper Forever")
  Settings.RegisterAddOnCategory(category)
elseif InterfaceOptions_AddCategory then
  InterfaceOptions_AddCategory(panel)
end

function ns.OpenOptions()
  if category and Settings and Settings.OpenToCategory then
    Settings.OpenToCategory(category:GetID())
  elseif InterfaceOptionsFrame_OpenToCategory then
    InterfaceOptionsFrame_OpenToCategory(panel)
    InterfaceOptionsFrame_OpenToCategory(panel) -- called twice: old Blizzard bug workaround
  end
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local VIEW_ALIASES = { sessions = true, days = true, weeks = true, sources = true, zones = true, wealth = true }

SLASH_COINKEEPER1 = "/ck"
SLASH_COINKEEPER2 = "/coinkeeper"
SlashCmdList.COINKEEPER = function(input)
  if not ns.db then return end
  local cmd, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
  cmd = strlower(cmd or "")

  if cmd == "" then
    ns.ToggleChart()
  elseif VIEW_ALIASES[cmd] then
    ns.ToggleChart(cmd)
  elseif cmd == "show" or cmd == "hide" then
    ns.db.showDisplay = (cmd == "show")
    ns.UpdateDisplayVisibility()
  elseif cmd == "lock" then
    ns.db.locked = not ns.db.locked
    ns.Print(ns.db.locked and "session box locked." or "session box unlocked.")
  elseif cmd == "minimap" then
    ns.db.minimap.hide = not ns.db.minimap.hide
    ns.UpdateMinimapVisibility()
  elseif cmd == "new" then
    ns.StartNewSession()
    ns.Print("started a new session.")
  elseif cmd == "reset" then
    StaticPopup_Show("COINKEEPER_RESET", ns.charKey)
  elseif cmd == "options" or cmd == "config" then
    ns.OpenOptions()
  elseif cmd == "status" then
    local s = ns.session
    ns.Print(format("this session %s over %s.", ns.Coins(s.lastMoney - s.startMoney, true), ns.Duration(time() - s.start)))
  elseif cmd == "goal" then
    -- /ck goal 5000 Swift Mount   |   /ck goal 5000g account Mount   |   /ck goal clear
    if rest == "" or strlower(rest) == "clear" then
      ns.SetGoal(nil)
      ns.Print("goal cleared.")
      return
    end
    local amount, label = rest:match("^(%S+)%s*(.*)$")
    local scope = "char"
    local first, remaining = label:match("^(%S+)%s*(.*)$")
    if first and strlower(first) == "account" then scope, label = "account", remaining end
    if label == "" then label = nil end
    local target = ns.ParseMoney(amount)
    if not target or target <= 0 then
      ns.Print("usage: /ck goal <gold> [account] [name], e.g. /ck goal 5000 Swift Gryphon")
      return
    end
    ns.SetGoal(target, label, scope)
    ns.Print(format("goal set: %s%s.", ns.Coins(target), label and (" for " .. label) or ""))
  else
    ns.Print("commands:")
    print("  /ck — open charts (also: /ck sessions | days | weeks | sources | zones | wealth)")
    print("  /ck goal <gold> [account] [name] — set a savings goal; /ck goal clear")
    print("  /ck show | hide — session box     /ck lock — lock its position")
    print("  /ck minimap — toggle minimap button     /ck options — settings")
    print("  /ck status — print this session's total")
    print("  /ck new — start a new session     /ck reset — delete this character's history")
  end
end

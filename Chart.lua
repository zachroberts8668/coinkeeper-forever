-- Coinkeeper: the chart window (sessions, days, weeks, sources, zones, wealth).
local ADDON, ns = ...

local floor, abs, max, min, format = math.floor, math.abs, math.max, math.min, string.format

local WIN_W, WIN_H = 620, 440
local AREA_W, AREA_H = 490, 200
local MAX_BARS = 30
local MAX_ROWS = 12

local VIEWS = {
  { key = "sessions", label = "Sessions" },
  { key = "days",     label = "Days" },
  { key = "weeks",    label = "Weeks" },
  { key = "sources",  label = "Sources" },
  { key = "zones",    label = "Zones" },
  { key = "wealth",   label = "Wealth" },
}

local win
local Refresh

---------------------------------------------------------------------------
-- Small widget helpers
---------------------------------------------------------------------------
local function Text(parent, template, point, rel, relPoint, x, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetPoint(point, rel, relPoint, x, y)
  fs:SetJustifyH("LEFT")
  return fs
end

local function HLine(parent, r, g, b, a)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetColorTexture(r, g, b, a)
  t:SetHeight(1)
  return t
end

local function PlaceHLine(line, area, y)
  line:ClearAllPoints()
  line:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", 0, y)
  line:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, y)
end

local function GetLine(pool, parent, i, r, g, b)
  local l = pool[i]
  if not l then
    l = parent:CreateLine(nil, "OVERLAY")
    l:SetThickness(2)
    pool[i] = l
  end
  l:SetColorTexture(r, g, b, 0.95)
  l:Show()
  return l
end

local function Button(parent, width, text, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function ChartArea(parent, w, h)
  local area = CreateFrame("Frame", nil, parent)
  area:SetSize(w, h)
  area:SetPoint("TOPLEFT", 80, 0)
  local bg = area:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.45)
  return area
end

---------------------------------------------------------------------------
-- Grouping sessions into days / weeks
---------------------------------------------------------------------------
local function WeekStart(t)
  local d = date("*t", t)
  local back = (d.wday + 5) % 7 -- days since Monday
  return time({ year = d.year, month = d.month, day = d.day - back, hour = 12 })
end

local function Group(list, weekly)
  local groups, out = {}, {}
  for _, e in ipairs(list) do
    local gStart = weekly and WeekStart(e.start) or e.start
    local key = date("%Y-%m-%d", gStart)
    local g = groups[key]
    if not g then
      g = {
        start = gStart, net = 0, duration = 0, earned = 0, spent = 0, lootValue = 0, count = 0,
        label = weekly and ("Week of " .. date("%b %d", gStart)) or date("%a %b %d", gStart),
      }
      groups[key] = g
      out[#out + 1] = g
    end
    g.net = g.net + e.net
    g.duration = g.duration + e.duration
    g.earned = g.earned + e.earned
    g.spent = g.spent + e.spent
    g.lootValue = g.lootValue + e.lootValue
    g.count = g.count + 1
    if e.current then g.current = true end
  end
  return out
end

---------------------------------------------------------------------------
-- Bar chart panel (sessions / days / weeks)
---------------------------------------------------------------------------
local function BarTooltip(bar)
  local e = bar.item
  if not e then return end
  GameTooltip:SetOwner(bar, "ANCHOR_RIGHT")
  if e.count then
    GameTooltip:AddLine(format("%s  (%d session%s)", e.label, e.count, e.count == 1 and "" or "s"))
  else
    GameTooltip:AddLine(date("%a %b %d, %H:%M", e.start))
    if ns.db.chartScope == "all" then GameTooltip:AddLine(e.char, 0.7, 0.7, 0.7) end
  end
  if e.current then GameTooltip:AddLine("Includes current session", 0.3, 1, 0.3) end
  GameTooltip:AddDoubleLine("Time played", ns.Duration(e.duration), 1, 1, 1, 1, 1, 1)
  GameTooltip:AddDoubleLine("Net", ns.Coins(e.net, true), 1, 1, 1)
  GameTooltip:AddDoubleLine("Earned", ns.Coins(e.earned), 1, 1, 1)
  GameTooltip:AddDoubleLine("Spent", ns.Coins(e.spent), 1, 1, 1)
  local ph = ns.PerHour(e.net, e.duration)
  if ph then GameTooltip:AddDoubleLine("Per hour", ns.Coins(ph, true), 1, 1, 1) end
  if e.lootValue > 0 then GameTooltip:AddDoubleLine("Looted items (est.)", ns.Coins(e.lootValue), 1, 1, 1) end
  if bar.ma then GameTooltip:AddDoubleLine("Moving average", ns.Coins(bar.ma, true), 0.45, 0.75, 1) end
  GameTooltip:Show()
end

local function CreateBarPanel(parent)
  local p = CreateFrame("Frame", nil, parent)
  p:SetAllPoints()
  p.area = ChartArea(p, AREA_W, AREA_H)
  p.zeroLine = HLine(p.area, 0.6, 0.6, 0.6, 0.8)
  p.avgLine = HLine(p.area, 1, 0.82, 0, 0.9)
  p.avgLabel = Text(p.area, "GameFontNormalSmall", "BOTTOMRIGHT", p.area, "BOTTOMRIGHT", 0, 0)
  p.topLabel = Text(p, "GameFontDisableSmall", "TOPRIGHT", p.area, "TOPLEFT", -6, 0)
  p.bottomLabel = Text(p, "GameFontDisableSmall", "BOTTOMRIGHT", p.area, "BOTTOMLEFT", -6, 0)
  p.empty = Text(p.area, "GameFontDisable", "CENTER", p.area, "CENTER", 0, 0)
  p.empty:SetText("No data yet. Go earn some gold!")
  p.caption = Text(p, "GameFontDisableSmall", "TOPLEFT", p.area, "BOTTOMLEFT", 0, -4)
  p.stats1 = Text(p, nil, "TOPLEFT", p.area, "BOTTOMLEFT", -60, -26)
  p.stats2 = Text(p, nil, "TOPLEFT", p.stats1, "BOTTOMLEFT", 0, -6)
  p.bars, p.lines = {}, {}
  return p
end

local function GetBar(p, i)
  local bar = p.bars[i]
  if bar then return bar end
  bar = CreateFrame("Frame", nil, p.area)
  bar.tex = bar:CreateTexture(nil, "ARTWORK")
  bar.tex:SetAllPoints()
  bar:EnableMouse(true)
  bar:SetScript("OnEnter", function(self) self.tex:SetAlpha(1); BarTooltip(self) end)
  bar:SetScript("OnLeave", function(self) self.tex:SetAlpha(self.baseAlpha); GameTooltip:Hide() end)
  p.bars[i] = bar
  return bar
end

-- items: {value, current, ...}; ma: parallel array (may contain nils)
local function DrawBars(p, items, ma, avg, avgText)
  local n = #items
  local lo, hi = min(0, avg), max(0, avg)
  for i, it in ipairs(items) do
    lo, hi = min(lo, it.value), max(hi, it.value)
    if ma[i] then lo, hi = min(lo, ma[i]), max(hi, ma[i]) end
  end
  if hi == lo then hi = lo + 1 end
  local function Y(v) return (v - lo) / (hi - lo) * AREA_H end

  for _, bar in ipairs(p.bars) do bar:Hide() end
  for _, l in ipairs(p.lines) do l:Hide() end
  p.empty:SetShown(n == 0)

  local slot = n > 0 and AREA_W / n or AREA_W
  local barW = max(2, slot * 0.72)
  local y0 = Y(0)
  for i, it in ipairs(items) do
    local bar = GetBar(p, i)
    local y1 = Y(it.value)
    bar:ClearAllPoints()
    bar:SetPoint("BOTTOMLEFT", p.area, "BOTTOMLEFT", (i - 1) * slot + (slot - barW) / 2, min(y0, y1))
    bar:SetSize(barW, max(1, abs(y1 - y0)))
    if it.value >= 0 then bar.tex:SetColorTexture(0.25, 0.8, 0.35) else bar.tex:SetColorTexture(0.85, 0.25, 0.25) end
    bar.baseAlpha = it.current and 1 or 0.7
    bar.tex:SetAlpha(bar.baseAlpha)
    bar.item, bar.ma = it, ma[i]
    bar:Show()
  end

  -- Moving-average trend line through bar centers.
  local li = 0
  for i = 2, n do
    if ma[i - 1] and ma[i] then
      li = li + 1
      local l = GetLine(p.lines, p.area, li, 0.45, 0.75, 1)
      l:SetStartPoint("BOTTOMLEFT", p.area, (i - 1.5) * slot, Y(ma[i - 1]))
      l:SetEndPoint("BOTTOMLEFT", p.area, (i - 0.5) * slot, Y(ma[i]))
    end
  end

  PlaceHLine(p.zeroLine, p.area, y0)
  PlaceHLine(p.avgLine, p.area, Y(avg))
  p.avgLine:SetShown(n > 0)
  p.avgLabel:ClearAllPoints()
  p.avgLabel:SetPoint("BOTTOMRIGHT", p.area, "BOTTOMRIGHT", -4, Y(avg) + 2)
  p.avgLabel:SetText(avgText)
  p.avgLabel:SetShown(n > 0)
  p.topLabel:SetText(ns.ShortCoins(hi))
  p.bottomLabel:SetText(ns.ShortCoins(lo))
end

local function RefreshBars(view)
  local p = win.panels.bars
  local db = ns.db
  local hourly = db.chartMode == "hourly"
  local series = ns.Collect(db.chartScope)
  local unit = "sessions"
  if view == "days" then series, unit = Group(series, false), "days"
  elseif view == "weeks" then series, unit = Group(series, true), "weeks" end

  local totalNet, totalSec, totalLoot, best, worst = 0, 0, 0, nil, nil
  for _, e in ipairs(series) do
    e.value = hourly and (ns.PerHour(e.net, e.duration) or 0) or e.net
    totalNet = totalNet + e.net
    totalSec = totalSec + e.duration
    totalLoot = totalLoot + e.lootValue
    if not best or e.net > best then best = e.net end
    if not worst or e.net < worst then worst = e.net end
  end
  local n = #series
  local avgNet = n > 0 and totalNet / n or 0
  local avgHour = ns.PerHour(totalNet, totalSec) or 0

  -- Trailing moving average over the full series, then keep the visible slice.
  local w = db.maWindow or 0
  local first = max(1, n - MAX_BARS + 1)
  local shown, ma = {}, {}
  for i = first, n do
    shown[#shown + 1] = series[i]
    if w > 1 and i >= 2 then
      local sum, cnt = 0, 0
      for j = max(1, i - w + 1), i do sum = sum + series[j].value; cnt = cnt + 1 end
      ma[#shown] = sum / cnt
    end
  end

  local avg = hourly and avgHour or avgNet
  local per = (unit == "sessions") and "session" or unit:sub(1, -2)
  DrawBars(p, shown, ma, avg, "avg " .. ns.ShortCoins(avg) .. (hourly and "/hr" or ("/" .. per)))

  local trend = (w > 1) and format("  ·  |cff73bfffblue line|r = %d-%s average", w, per) or ""
  p.caption:SetText(format("Last %d of %d %s  ·  bright bar = now%s", #shown, n, unit, trend))
  p.stats1:SetText(format("Avg / %s: %s     Avg / hour: %s     Total net: %s",
    per, ns.Coins(avgNet, true), ns.Coins(avgHour, true), ns.Coins(totalNet, true)))
  p.stats2:SetText(format("Best: %s     Worst: %s     Played: %s     Looted items: %s",
    ns.Coins(best or 0, true), ns.Coins(worst or 0, true), ns.Duration(totalSec), ns.Coins(totalLoot)))
end

---------------------------------------------------------------------------
-- Sources panel (income and spending by category)
---------------------------------------------------------------------------
local function CreateColumn(parent, x, title)
  local col = { rows = {} }
  col.title = Text(parent, "GameFontNormal", "TOPLEFT", parent, "TOPLEFT", x, 0)
  col.title:SetText(title)
  col.total = Text(parent, "GameFontHighlightSmall", "TOPLEFT", col.title, "BOTTOMLEFT", 0, -4)
  for i = 1, MAX_ROWS do
    local y = -40 - (i - 1) * 18
    local r = {}
    r.label = Text(parent, nil, "TOPLEFT", parent, "TOPLEFT", x, y)
    r.label:SetWidth(90)
    r.bar = parent:CreateTexture(nil, "ARTWORK")
    r.bar:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 94, y - 1)
    r.bar:SetHeight(11)
    r.amount = Text(parent, nil, "LEFT", r.bar, "RIGHT", 6, 0)
    col.rows[i] = r
  end
  return col
end

local function FillColumn(col, totals)
  local list = ns.SortedCategories(totals)
  local sum, top = 0, list[1] and list[1].amount or 1
  for _, c in ipairs(list) do sum = sum + c.amount end
  col.total:SetText("Total: " .. ns.Coins(sum))
  for i, r in ipairs(col.rows) do
    local c = list[i]
    if c then
      r.label:SetText(c.label)
      r.bar:SetColorTexture(c.color[1], c.color[2], c.color[3], 0.9)
      r.bar:SetWidth(max(1, 80 * c.amount / top))
      r.amount:SetText(format("%s |cff888888(%d%%)|r", ns.ShortCoins(c.amount), floor(c.amount / sum * 100 + 0.5)))
    end
    r.label:SetShown(c ~= nil)
    r.bar:SetShown(c ~= nil)
    r.amount:SetShown(c ~= nil)
  end
  return #list
end

local function CreateSourcesPanel(parent)
  local p = CreateFrame("Frame", nil, parent)
  p:SetAllPoints()
  p.income = CreateColumn(p, 20, "|cff55ff55Income|r")
  p.expense = CreateColumn(p, 310, "|cffff5555Spending|r")
  p.loot = Text(p, nil, "BOTTOMLEFT", p, "BOTTOMLEFT", 20, 22)
  p.note = Text(p, "GameFontDisableSmall", "BOTTOMLEFT", p, "BOTTOMLEFT", 20, 4)
  p.note:SetText("Sources are worked out from which window was open (vendor, mailbox, auction house, loot...) when your gold changed.")
  p.note:SetWidth(WIN_W - 60)
  return p
end

local function RefreshSources()
  local p = win.panels.sources
  local db = ns.db
  local list
  if db.sourcesRange == "session" then
    list = { { s = ns.session } }
  else
    list = ns.Collect(db.chartScope)
  end
  local agg = ns.Aggregate(list)
  FillColumn(p.income, agg.income)
  FillColumn(p.expense, agg.expense)
  p.loot:SetText(format("Items looted, estimated value: %s  |cff888888(vendor value %s, priced with %s)|r",
    ns.Coins(agg.lootValue), ns.ShortCoins(agg.lootVendor), ns.PriceSourceName()))
end

---------------------------------------------------------------------------
-- Zones panel (gold per hour by zone)
---------------------------------------------------------------------------
local ZONE_COLS = { { "Zone", 0, 210 }, { "Time", 215, 80 }, { "Value", 300, 120 }, { "Per hour", 425, 120 } }

local function CreateZonesPanel(parent)
  local p = CreateFrame("Frame", nil, parent)
  p:SetAllPoints()
  p.rows = {}
  for c, col in ipairs(ZONE_COLS) do
    local h = Text(p, "GameFontNormal", "TOPLEFT", p, "TOPLEFT", 24 + col[2], 0)
    h:SetText(col[1])
  end
  for i = 1, MAX_ROWS do
    local row = {}
    for c, col in ipairs(ZONE_COLS) do
      local fs = Text(p, nil, "TOPLEFT", p, "TOPLEFT", 24 + col[2], -22 - (i - 1) * 18)
      fs:SetWidth(col[3])
      fs:SetWordWrap(false)
      row[c] = fs
    end
    p.rows[i] = row
  end
  p.empty = Text(p, "GameFontDisable", "CENTER", p, "CENTER", 0, 20)
  p.empty:SetText("No zone data yet. Kill things, loot things!")
  p.note = Text(p, "GameFontDisableSmall", "BOTTOMLEFT", p, "BOTTOMLEFT", 20, 4)
  p.note:SetWidth(WIN_W - 60)
  p.note:SetText("Value = gold looted + quest gold + estimated value of looted items. Zones with under 5 minutes played are listed last.")
  return p
end

local function RefreshZones()
  local p = win.panels.zones
  local agg = ns.Aggregate(ns.Collect(ns.db.chartScope))
  local list = {}
  for zone, z in pairs(agg.zones) do
    if z.seconds > 0 or z.value > 0 then
      list[#list + 1] = { zone = zone, seconds = z.seconds, value = z.value, rate = ns.PerHour(z.value, z.seconds) }
    end
  end
  table.sort(list, function(a, b)
    local ra = a.seconds >= 300 and a.rate or -1
    local rb = b.seconds >= 300 and b.rate or -1
    if ra ~= rb then return ra > rb end
    return a.value > b.value
  end)
  for i, row in ipairs(p.rows) do
    local z = list[i]
    if z then
      row[1]:SetText(z.zone)
      row[2]:SetText(ns.Duration(z.seconds))
      row[3]:SetText(ns.Coins(z.value))
      row[4]:SetText(z.rate and ns.Coins(z.rate) or "--")
    end
    for _, fs in ipairs(row) do fs:SetShown(z ~= nil) end
  end
  p.empty:SetShown(#list == 0)
end

---------------------------------------------------------------------------
-- Wealth panel (account gold over time)
---------------------------------------------------------------------------
local function CreateWealthPanel(parent)
  local p = CreateFrame("Frame", nil, parent)
  p:SetAllPoints()
  p.area = ChartArea(p, AREA_W, 160)
  p.lines = {}
  p.topLabel = Text(p, "GameFontDisableSmall", "TOPRIGHT", p.area, "TOPLEFT", -6, 0)
  p.bottomLabel = Text(p, "GameFontDisableSmall", "BOTTOMRIGHT", p.area, "BOTTOMLEFT", -6, 0)
  p.startLabel = Text(p, "GameFontDisableSmall", "TOPLEFT", p.area, "BOTTOMLEFT", 0, -3)
  p.endLabel = Text(p, "GameFontDisableSmall", "TOPRIGHT", p.area, "BOTTOMRIGHT", 0, -3)
  p.endLabel:SetJustifyH("RIGHT")
  p.empty = Text(p.area, "GameFontDisable", "CENTER", p.area, "CENTER", 0, 0)
  p.empty:SetText("Gold history builds up as you play.")
  p.summary = Text(p, "GameFontHighlight", "TOPLEFT", p.area, "BOTTOMLEFT", -60, -22)
  p.chars = {}
  for i = 1, 10 do
    local col, row = (i - 1) % 2, floor((i - 1) / 2)
    p.chars[i] = Text(p, nil, "TOPLEFT", p.summary, "BOTTOMLEFT", col * 280, -8 - row * 16)
  end
  return p
end

local function RefreshWealth()
  local p = win.panels.wealth
  local total = ns.AccountTotal()
  local pts = {}
  for _, pt in ipairs(ns.db.wealth) do pts[#pts + 1] = pt end
  pts[#pts + 1] = { t = time(), total = total }

  -- Downsample long histories.
  local step = max(1, floor(#pts / 200))
  local draw = {}
  for i = 1, #pts, step do draw[#draw + 1] = pts[i] end
  if draw[#draw] ~= pts[#pts] then draw[#draw + 1] = pts[#pts] end

  for _, l in ipairs(p.lines) do l:Hide() end
  local t0, t1 = draw[1].t, draw[#draw].t
  local enough = #draw >= 2 and t1 > t0
  p.empty:SetShown(not enough)
  if enough then
    local lo, hi = draw[1].total, draw[1].total
    for _, pt in ipairs(draw) do lo, hi = min(lo, pt.total), max(hi, pt.total) end
    if hi == lo then hi, lo = hi + 10000, max(0, lo - 10000) end
    local function X(t) return (t - t0) / (t1 - t0) * AREA_W end
    local function Y(v) return (v - lo) / (hi - lo) * 160 end
    for i = 2, #draw do
      local l = GetLine(p.lines, p.area, i - 1, 1, 0.82, 0)
      l:SetStartPoint("BOTTOMLEFT", p.area, X(draw[i - 1].t), Y(draw[i - 1].total))
      l:SetEndPoint("BOTTOMLEFT", p.area, X(draw[i].t), Y(draw[i].total))
    end
    p.topLabel:SetText(ns.ShortCoins(hi))
    p.bottomLabel:SetText(ns.ShortCoins(lo))
    p.startLabel:SetText(date("%b %d", t0))
    p.endLabel:SetText("now")
  else
    p.topLabel:SetText(""); p.bottomLabel:SetText(""); p.startLabel:SetText(""); p.endLabel:SetText("")
  end

  -- Change over the last 7 days.
  local weekAgo, then7 = time() - 7 * 86400, nil
  for _, pt in ipairs(pts) do
    if pt.t <= weekAgo then then7 = pt.total else break end
  end
  then7 = then7 or pts[1].total
  p.summary:SetText(format("Account total: %s     Last 7 days: %s", ns.Coins(total), ns.Coins(total - then7, true)))

  local chars = {}
  for key, c in pairs(ns.db.chars) do chars[#chars + 1] = { key = key, c = c } end
  table.sort(chars, function(a, b) return (a.c.money or 0) > (b.c.money or 0) end)
  for i, fs in ipairs(p.chars) do
    local e = chars[i]
    if e then
      local color = e.c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.c.class]
      local name = color and format("|cff%02x%02x%02x%s|r", color.r * 255, color.g * 255, color.b * 255, e.key) or e.key
      fs:SetText(name .. "  " .. ns.Coins(e.c.money or 0))
    end
    fs:SetShown(e ~= nil)
  end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function UpdateControls(view)
  local db = ns.db
  local c = win.controls
  local barView = view == "sessions" or view == "days" or view == "weeks"
  c.mode:SetShown(barView)
  c.mode:SetText(db.chartMode == "hourly" and "Show: Gold / hour" or "Show: Net total")
  c.range:SetShown(view == "sources")
  c.range:SetText(db.sourcesRange == "session" and "Range: This session" or "Range: All history")
  local scoped = barView or view == "zones" or (view == "sources" and db.sourcesRange ~= "session")
  c.scope:SetShown(scoped)
  c.scope:SetText(db.chartScope == "all" and "All characters" or "This character")
  local anchor = (barView and c.mode) or (view == "sources" and c.range) or nil
  c.scope:ClearAllPoints()
  if anchor then
    c.scope:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
  else
    c.scope:SetPoint("TOPLEFT", win, "TOPLEFT", 24, -72)
  end
  for _, tab in ipairs(win.tabs) do
    if tab.view == view then tab:LockHighlight() else tab:UnlockHighlight() end
  end
end

function Refresh()
  if not win or not win:IsShown() then return end
  local view = ns.db.chartView
  UpdateControls(view)
  for key, panel in pairs(win.panels) do panel:Hide() end
  if view == "sources" then win.panels.sources:Show(); RefreshSources()
  elseif view == "zones" then win.panels.zones:Show(); RefreshZones()
  elseif view == "wealth" then win.panels.wealth:Show(); RefreshWealth()
  else win.panels.bars:Show(); RefreshBars(view) end
end

local function Create()
  local f = CreateFrame("Frame", "CoinkeeperChart", UIParent, ns.BACKDROP_TEMPLATE)
  f:SetSize(WIN_W, WIN_H)
  f:SetPoint("CENTER")
  ns.Backdrop(f, true)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()
  tinsert(UISpecialFrames, "CoinkeeperChart") -- Escape closes it
  win = f

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOP", 0, -18)
  title:SetText("|cffffd700Coinkeeper|r Forever")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)

  f.tabs = {}
  local prev
  for _, v in ipairs(VIEWS) do
    local tab = Button(f, 92, v.label, function()
      ns.db.chartView = v.key
      Refresh()
    end)
    tab.view = v.key
    if prev then tab:SetPoint("LEFT", prev, "RIGHT", 4, 0) else tab:SetPoint("TOPLEFT", 24, -44) end
    f.tabs[#f.tabs + 1] = tab
    prev = tab
  end

  f.controls = {}
  f.controls.mode = Button(f, 140, "", function()
    ns.db.chartMode = ns.db.chartMode == "hourly" and "net" or "hourly"
    Refresh()
  end)
  f.controls.mode:SetPoint("TOPLEFT", 24, -72)
  f.controls.range = Button(f, 140, "", function()
    ns.db.sourcesRange = ns.db.sourcesRange == "session" and "history" or "session"
    Refresh()
  end)
  f.controls.range:SetPoint("TOPLEFT", 24, -72)
  f.controls.scope = Button(f, 120, "", function()
    ns.db.chartScope = ns.db.chartScope == "all" and "char" or "all"
    Refresh()
  end)

  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", 16, -104)
  content:SetPoint("BOTTOMRIGHT", -16, 16)
  f.panels = {
    bars = CreateBarPanel(content),
    sources = CreateSourcesPanel(content),
    zones = CreateZonesPanel(content),
    wealth = CreateWealthPanel(content),
  }

  f:SetScript("OnShow", Refresh)
end

function ns.ToggleChart(view)
  if not win then Create() end
  if view then
    ns.db.chartView = view
    win:Show()
    Refresh()
  else
    win:SetShown(not win:IsShown())
  end
end

ns.OnChange(function(reason)
  if reason == "data" then Refresh() end
end)

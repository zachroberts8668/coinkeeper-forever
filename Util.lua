-- Coinkeeper: shared helpers (formatting, categories).
local ADDON, ns = ...

local floor, abs, format = math.floor, math.abs, string.format

ns.ICON = "Interface\\Icons\\INV_Misc_Coin_01"

local GOLD_ICON   = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

function ns.Round(x) return floor(x + 0.5) end

function ns.Commas(n)
  if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
  return tostring(n)
end

-- Money with coin icons. signed=true adds "+" to positive values.
function ns.Coins(copper, signed)
  copper = ns.Round(copper or 0)
  local sign = ""
  if copper < 0 then
    sign, copper = "|cffff5555-|r", -copper
  elseif signed and copper > 0 then
    sign = "|cff55ff55+|r"
  end
  local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = ns.Commas(g) .. GOLD_ICON end
  if s > 0 then parts[#parts + 1] = s .. SILVER_ICON end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. COPPER_ICON end
  return sign .. table.concat(parts, " ")
end

-- Compact text-only money ("1,234g", "12g 5s", "40s 3c").
function ns.ShortCoins(copper)
  copper = ns.Round(copper or 0)
  local neg = copper < 0
  copper = abs(copper)
  local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
  local txt
  if g >= 100 then txt = ns.Commas(g) .. "g"
  elseif g > 0 then txt = format("%dg %ds", g, s)
  elseif s > 0 then txt = format("%ds %dc", s, c)
  else txt = c .. "c" end
  return (neg and "-" or "") .. txt
end

function ns.Duration(sec)
  sec = math.max(0, floor(sec or 0))
  local h, m = floor(sec / 3600), floor(sec % 3600 / 60)
  if h > 0 then return format("%dh %02dm", h, m) end
  if m > 0 then return format("%dm %02ds", m, sec % 60) end
  return sec .. "s"
end

-- Copper per hour, or nil when the time span is too short to be meaningful.
function ns.PerHour(net, seconds)
  if not seconds or seconds < 60 then return nil end
  return net * 3600 / seconds
end

-- "5000" -> 5000 gold; "12g 50s 3c" -> copper. Returns nil if unparseable.
function ns.ParseMoney(str)
  str = strlower(strtrim(str or ""))
  if str == "" then return nil end
  local n = tonumber(str)
  if n then return floor(n * 10000) end
  local total, found = 0, false
  for num, unit in str:gmatch("(%d+)%s*([gsc])") do
    found = true
    num = tonumber(num)
    if unit == "g" then total = total + num * 10000
    elseif unit == "s" then total = total + num * 100
    else total = total + num end
  end
  return found and total or nil
end

function ns.Print(msg)
  print("|cffffd700Coinkeeper Forever|r: " .. msg)
end

-- Where money comes from / goes to.
ns.CATEGORIES = {
  { key = "loot",      label = "Loot",          color = { 0.95, 0.80, 0.20 } },
  { key = "quest",     label = "Quests",        color = { 1.00, 0.55, 0.10 } },
  { key = "vendor",    label = "Vendor",        color = { 0.40, 0.75, 1.00 } },
  { key = "auction",   label = "Auction House", color = { 0.70, 0.45, 1.00 } },
  { key = "mail",      label = "Mail",          color = { 0.85, 0.85, 0.85 } },
  { key = "trade",     label = "Trade",         color = { 0.30, 0.90, 0.60 } },
  { key = "repair",    label = "Repairs",       color = { 0.90, 0.35, 0.30 } },
  { key = "flight",    label = "Flights",       color = { 0.50, 0.90, 0.90 } },
  { key = "training",  label = "Training",      color = { 0.90, 0.50, 0.75 } },
  { key = "services",  label = "Services",      color = { 0.60, 0.60, 0.90 } },
  { key = "guildbank", label = "Guild Bank",    color = { 0.30, 0.65, 0.30 } },
  { key = "other",     label = "Other",         color = { 0.55, 0.55, 0.55 } },
}
ns.CATEGORY = {}
for _, c in ipairs(ns.CATEGORIES) do ns.CATEGORY[c.key] = c end

-- Sorted {key, label, color, amount} list from a {key = amount} table.
function ns.SortedCategories(totals)
  local out = {}
  for key, amount in pairs(totals or {}) do
    if amount > 0 then
      local c = ns.CATEGORY[key] or ns.CATEGORY.other
      out[#out + 1] = { key = key, label = c.label, color = c.color, amount = amount }
    end
  end
  table.sort(out, function(a, b) return a.amount > b.amount end)
  return out
end

function ns.Backdrop(frame, dialog)
  if dialog then
    frame:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 32, edgeSize = 32,
      insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
  else
    frame:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
  end
end

ns.BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

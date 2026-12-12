-- Coinkeeper: saved data, session tracking, money attribution, loot value,
-- zones, account wealth, goals and alerts.
local ADDON, ns = ...

local floor, max, min, format = math.floor, math.max, math.min, string.format
local GetItemInfoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local MAX_SESSIONS = 500        -- history kept per character
local MAX_WEALTH_POINTS = 2000  -- account gold history points
local WEALTH_BUCKET = 600       -- seconds; one wealth point per 10 minutes at most
local MIN_SESSION_SECONDS = 60  -- shorter sessions with no activity are dropped
local RESUME_WINDOW = 30        -- fallback reload detection for clients without isReload
local PENDING_WINDOW = 5        -- seconds a hooked action (repair, mail) stays "pending"
local GRACE_WINDOW = 3          -- seconds a closed window still claims money changes

local DEFAULTS = {
  chartView = "sessions", chartMode = "net", chartScope = "char", sourcesRange = "session",
  maWindow = 7, alertStep = 1000000, useMarketPrices = true,
  showDisplay = true, locked = false, showLootValue = true,
  minimap = { hide = false, angle = 200 },
}

---------------------------------------------------------------------------
-- Change notifications for the UI modules
---------------------------------------------------------------------------
local readyFns, changeFns = {}, {}
function ns.OnReady(fn) readyFns[#readyFns + 1] = fn end
function ns.OnChange(fn) changeFns[#changeFns + 1] = fn end
-- reason: "tick" (once a second) or "data" (money, loot, settings changed)
function ns.Fire(reason)
  for _, fn in ipairs(changeFns) do fn(reason or "data") end
end

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------
local function Copy(t)
  local o = {}
  for k, v in pairs(t) do o[k] = type(v) == "table" and Copy(v) or v end
  return o
end

local function InitDB()
  CoinkeeperDB = CoinkeeperDB or {}
  local db = CoinkeeperDB
  for k, v in pairs(DEFAULTS) do
    if db[k] == nil then db[k] = type(v) == "table" and Copy(v) or v end
  end
  db.chars = db.chars or {}
  db.wealth = db.wealth or {}
  ns.db = db

  local name = UnitName("player")
  -- Some clients (WoW Forever) return "" from GetRealmName() at login.
  local realm = GetRealmName()
  if (not realm or realm == "") and GetNormalizedRealmName then
    realm = GetNormalizedRealmName()
  end
  if not realm or realm == "" then
    realm = select(2, UnitFullName("player"))
  end
  if not realm or realm == "" then realm = "Unknown" end
  ns.charKey = name .. "-" .. realm
  -- Move data saved under the old empty-realm key ("Name-").
  local oldKey = name .. "-"
  if oldKey ~= ns.charKey and db.chars[oldKey] and not db.chars[ns.charKey] then
    db.chars[ns.charKey], db.chars[oldKey] = db.chars[oldKey], nil
  end
  local c = db.chars[ns.charKey] or { sessions = {} }
  db.chars[ns.charKey] = c
  c.name, c.realm = name, realm
  c.class = select(2, UnitClass("player"))
  c.faction = UnitFactionGroup("player")
  ns.charDB = c
end

---------------------------------------------------------------------------
-- Account wealth and goals
---------------------------------------------------------------------------
function ns.AccountTotal()
  local total = 0
  for _, c in pairs(ns.db.chars) do total = total + (c.money or 0) end
  return total
end

local function RecordWealth()
  local w, total, now = ns.db.wealth, ns.AccountTotal(), time()
  local last = w[#w]
  if last and last.total == total then return end
  if last and now - last.t < WEALTH_BUCKET then
    last.total = total -- keep the bucket's timestamp, update its value
    return
  end
  w[#w + 1] = { t = now, total = total }
  while #w > MAX_WEALTH_POINTS do table.remove(w, 1) end
end

function ns.GoalProgress()
  local g = ns.db.goal
  if not g then return 0 end
  return g.scope == "account" and ns.AccountTotal() or GetMoney()
end

function ns.SetGoal(target, label, scope)
  if target and target > 0 then
    ns.db.goal = { target = target, label = label, scope = scope or "char" }
    ns.db.goal.reached = ns.GoalProgress() >= target
  else
    ns.db.goal = nil
  end
  ns.Fire("data")
end

---------------------------------------------------------------------------
-- Session collection (used by charts, tooltips, rates)
---------------------------------------------------------------------------
-- Returns a start-sorted list of {char, start, duration, net, earned, spent, current, s}.
function ns.Collect(scope)
  local list, t = {}, time()
  local chars = (scope == "all") and ns.db.chars or { [ns.charKey] = ns.charDB }
  local function add(key, s, isCurrent)
    local stop = isCurrent and t or (s.stop or s.lastSeen or s.start)
    list[#list + 1] = {
      char = key, start = s.start, duration = stop - s.start,
      net = (s.endMoney or s.lastMoney) - s.startMoney,
      earned = s.earned or 0, spent = s.spent or 0,
      lootValue = s.lootValue or 0, current = isCurrent, s = s,
    }
  end
  for key, c in pairs(chars) do
    for _, s in ipairs(c.sessions) do add(key, s, false) end
    if key == ns.charKey then
      if ns.session then add(key, ns.session, true) end
    elseif c.current then
      add(key, c.current, false) -- other characters' last session, not finalized yet
    end
  end
  table.sort(list, function(a, b) return a.start < b.start end)
  return list
end

-- Sum income/expense categories, zones and loot value over a Collect() list.
function ns.Aggregate(list)
  local agg = { income = {}, expense = {}, zones = {}, lootValue = 0, lootVendor = 0 }
  for _, e in ipairs(list) do
    local s = e.s
    for k, v in pairs(s.income or {}) do agg.income[k] = (agg.income[k] or 0) + v end
    for k, v in pairs(s.expense or {}) do agg.expense[k] = (agg.expense[k] or 0) + v end
    for zone, z in pairs(s.zones or {}) do
      local a = agg.zones[zone]
      if not a then a = { value = 0, seconds = 0 }; agg.zones[zone] = a end
      a.value = a.value + (z.value or 0)
      a.seconds = a.seconds + (z.seconds or 0)
    end
    agg.lootValue = agg.lootValue + (s.lootValue or 0)
    agg.lootVendor = agg.lootVendor + (s.lootVendor or 0)
  end
  return agg
end

-- Copper/hour over this character's last 10 sessions (including the current one).
function ns.RecentRate()
  local list = ns.Collect("char")
  local net, sec = 0, 0
  for i = max(1, #list - 9), #list do
    net = net + list[i].net
    sec = sec + list[i].duration
  end
  return ns.PerHour(net, sec)
end

---------------------------------------------------------------------------
-- Sessions
---------------------------------------------------------------------------
local function NewSession()
  local m, t = GetMoney(), time()
  return {
    start = t, lastSeen = t, startMoney = m, lastMoney = m,
    earned = 0, spent = 0, income = {}, expense = {}, zones = {},
    lootValue = 0, lootVendor = 0, alertLevel = 0,
  }
end

local function FinalizeSession(s)
  if not s then return end
  s.stop = s.lastSeen or s.start
  s.endMoney = s.lastMoney
  if s.stop - s.start < MIN_SESSION_SECONDS and s.earned == 0 and s.spent == 0
      and (s.lootValue or 0) == 0 then
    return
  end
  s.alertLevel, s.bestAlerted = nil, nil
  local sessions = ns.charDB.sessions
  sessions[#sessions + 1] = s
  while #sessions > MAX_SESSIONS do table.remove(sessions, 1) end
end

local function CurrentZone()
  local z = GetRealZoneText and GetRealZoneText()
  if not z or z == "" then z = "Unknown" end
  return z
end

local function ZoneEntry(zone)
  zone = zone or CurrentZone()
  local zones = ns.session.zones
  local z = zones[zone]
  if not z then z = { value = 0, seconds = 0 }; zones[zone] = z end
  return z
end

---------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------
local function Alert(msg)
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
    RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
  end
  ns.Print(msg)
  if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
end

local function CheckAlerts()
  local s, db = ns.session, ns.db
  local net = s.lastMoney - s.startMoney

  local step = db.alertStep or 0
  if step > 0 then
    local level = floor(net / step)
    if level > (s.alertLevel or 0) then
      s.alertLevel = level
      Alert(format("%s earned this session!", ns.Coins(level * step, true)))
    end
  end

  local history = ns.charDB.sessions
  if not s.bestAlerted and #history >= 3 then
    local best = 0
    for _, old in ipairs(history) do best = max(best, (old.endMoney or 0) - old.startMoney) end
    if best > 0 and net > best then
      s.bestAlerted = true
      Alert("New best session! " .. ns.Coins(net, true))
    end
  end

  local g = db.goal
  if g and not g.reached and ns.GoalProgress() >= g.target then
    g.reached = true
    Alert("Goal reached: " .. (g.label or ns.Coins(g.target)))
  end
end

---------------------------------------------------------------------------
-- Money attribution: which window was open when the money changed?
---------------------------------------------------------------------------
local contexts = {}     -- category -> GetTime() when opened
local pending, recent   -- {cat, t}

local function OpenContext(cat) contexts[cat] = GetTime() end
local function CloseContext(cat)
  if contexts[cat] then
    contexts[cat] = nil
    recent = { cat = cat, t = GetTime() }
  end
end
local function SetPending(cat) pending = { cat = cat, t = GetTime() } end

local function Categorize(delta)
  local now = GetTime()
  if pending then
    local p = pending
    pending = nil
    if now - p.t <= PENDING_WINDOW then return p.cat end
  end
  if contexts.vendor and delta < 0 and InRepairMode and InRepairMode() then return "repair" end
  local best, bestT
  for cat, t in pairs(contexts) do
    if not bestT or t > bestT then best, bestT = cat, t end
  end
  if best then return best end
  if recent and now - recent.t <= GRACE_WINDOW then return recent.cat end
  return "other"
end

local function ApplyMoneyChange()
  local s = ns.session
  if not s then return end
  local m = GetMoney()
  local d = m - s.lastMoney
  if d == 0 then return end
  s.lastMoney = m
  local cat = Categorize(d)
  if d > 0 then
    s.earned = s.earned + d
    s.income[cat] = (s.income[cat] or 0) + d
    if cat == "loot" or cat == "quest" then
      local z = ZoneEntry()
      z.value = z.value + d
    end
  else
    s.spent = s.spent - d
    s.expense[cat] = (s.expense[cat] or 0) - d
  end
  ns.charDB.money = m
  RecordWealth()
  CheckAlerts()
end

---------------------------------------------------------------------------
-- Looted item value
---------------------------------------------------------------------------
local lootPatterns = {}

local function ToPattern(fmt)
  local p = fmt:gsub("%%s", "\001"):gsub("%%d", "\002")
  p = p:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
  p = p:gsub("\001", "(.+)"):gsub("\002", "(%%d+)")
  return "^" .. p .. "$"
end

local function BuildLootPatterns()
  if LOOT_ITEM_SELF_MULTIPLE then lootPatterns[#lootPatterns + 1] = { ToPattern(LOOT_ITEM_SELF_MULTIPLE), true } end
  if LOOT_ITEM_SELF then lootPatterns[#lootPatterns + 1] = { ToPattern(LOOT_ITEM_SELF), false } end
end

local function MarketPrice(link)
  if not ns.db.useMarketPrices then return nil end
  if TSM_API and TSM_API.GetCustomPriceValue and TSM_API.ToItemString then
    local ok, v = pcall(function() return TSM_API.GetCustomPriceValue("DBMarket", TSM_API.ToItemString(link)) end)
    if ok and v and v > 0 then return v end
  end
  if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemLink then
    local ok, v = pcall(Auctionator.API.v1.GetAuctionPriceByItemLink, ADDON, link)
    if ok and v and v > 0 then return v end
  end
end

function ns.PriceSourceName()
  if not ns.db.useMarketPrices then return "vendor prices" end
  if TSM_API then return "TSM market value" end
  if Auctionator and Auctionator.API then return "Auctionator prices" end
  return "vendor prices"
end

local function AddLootValue(session, link, count, zone, tries)
  local sellPrice = select(11, GetItemInfoFn(link))
  if sellPrice == nil then -- item not cached yet; retry shortly
    if tries < 5 then
      C_Timer.After(1, function() AddLootValue(session, link, count, zone, tries + 1) end)
    end
    return
  end
  local vendor = sellPrice * count
  local market = MarketPrice(link)
  local value = market and market * count or vendor
  if value <= 0 then return end
  session.lootVendor = (session.lootVendor or 0) + vendor
  session.lootValue = (session.lootValue or 0) + value
  if session == ns.session then
    local z = ZoneEntry(zone)
    z.value = z.value + value
  end
  ns.Fire("data")
end

local function OnLootMessage(msg)
  for _, p in ipairs(lootPatterns) do
    local link, count = msg:match(p[1])
    if link then
      if link:find("|Hitem:", 1, true) then
        AddLootValue(ns.session, link, (p[2] and tonumber(count)) or 1, CurrentZone(), 0)
      end
      return
    end
  end
end

---------------------------------------------------------------------------
-- Session lifecycle
---------------------------------------------------------------------------
local function StartOrResume(isReload)
  local c = ns.charDB
  local cur = c.current
  local resume = cur and (isReload == true
    or (isReload == nil and cur.lastSeen and time() - cur.lastSeen < RESUME_WINDOW))
  if resume then
    ns.session = cur
    ApplyMoneyChange()
  else
    FinalizeSession(cur)
    ns.session = NewSession()
    c.current = ns.session
  end
  c.money = GetMoney()
  RecordWealth()
end

function ns.StartNewSession()
  ApplyMoneyChange()
  FinalizeSession(ns.session)
  ns.session = NewSession()
  ns.charDB.current = ns.session
  ns.Fire("data")
end

function ns.ResetCharacter()
  wipe(ns.charDB.sessions)
  ns.session = NewSession()
  ns.charDB.current = ns.session
  ns.Fire("data")
end

local function Tick()
  local s = ns.session
  local t = time()
  local d = t - s.lastSeen
  if d > 0 and d <= 10 then
    local z = ZoneEntry()
    z.seconds = z.seconds + d
  end
  s.lastSeen = t
  ns.Fire("tick")
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local OPEN_EVENTS = {
  MERCHANT_SHOW = "vendor", TRAINER_SHOW = "training", MAIL_SHOW = "mail",
  AUCTION_HOUSE_SHOW = "auction", TAXIMAP_OPENED = "flight", TRADE_SHOW = "trade",
  GUILDBANKFRAME_OPENED = "guildbank", BARBER_SHOP_OPEN = "services",
  TRANSMOGRIFY_OPEN = "services", LOOT_OPENED = "loot", QUEST_COMPLETE = "quest",
}
local CLOSE_EVENTS = {
  MERCHANT_CLOSED = "vendor", TRAINER_CLOSED = "training", MAIL_CLOSED = "mail",
  AUCTION_HOUSE_CLOSED = "auction", TAXIMAP_CLOSED = "flight", TRADE_CLOSED = "trade",
  GUILDBANKFRAME_CLOSED = "guildbank", BARBER_SHOP_CLOSE = "services",
  TRANSMOGRIFY_CLOSE = "services", LOOT_CLOSED = "loot", QUEST_FINISHED = "quest",
}
-- Retail opens most NPC windows through the interaction manager.
local INTERACTION_NAMES = {
  Merchant = "vendor", Trainer = "training", MailInfo = "mail", Auctioneer = "auction",
  TaxiNode = "flight", TradePartner = "trade", GuildBanker = "guildbank", Banker = "services",
  Barber = "services", Transmogrifier = "services", ItemUpgrade = "services",
  VoidStorageBanker = "services",
}
local interactionMap = {}
if Enum and Enum.PlayerInteractionType then
  for name, cat in pairs(INTERACTION_NAMES) do
    local id = Enum.PlayerInteractionType[name]
    if id then interactionMap[id] = cat end
  end
end

local events = CreateFrame("Frame")
local function Register(event) pcall(events.RegisterEvent, events, event) end
for e in pairs(OPEN_EVENTS) do Register(e) end
for e in pairs(CLOSE_EVENTS) do Register(e) end
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_MONEY", "PLAYER_LOGOUT", "CHAT_MSG_LOOT",
  "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
  Register(e)
end

local function SafeHook(name, fn)
  if type(_G[name]) == "function" then hooksecurefunc(name, fn) end
end
SafeHook("RepairAllItems", function() SetPending("repair") end)
local function MailHook(index)
  local invoiceType = GetInboxInvoiceInfo and GetInboxInvoiceInfo(index)
  SetPending(invoiceType == "seller" and "auction" or "mail")
end
SafeHook("TakeInboxMoney", MailHook)
SafeHook("AutoLootMailItem", MailHook)

events:SetScript("OnEvent", function(_, event, ...)
  if OPEN_EVENTS[event] then
    OpenContext(OPEN_EVENTS[event])
  elseif CLOSE_EVENTS[event] then
    CloseContext(CLOSE_EVENTS[event])
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
    local cat = interactionMap[...]
    if cat then OpenContext(cat) end
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
    local cat = interactionMap[...]
    if cat then CloseContext(cat) end
  elseif event == "PLAYER_MONEY" then
    if ns.session then
      ApplyMoneyChange()
      ns.Fire("data")
    end
  elseif event == "CHAT_MSG_LOOT" then
    -- pcall: chat text can be a protected "secret" value in some retail contexts
    if ns.session then pcall(OnLootMessage, (...)) end
  elseif event == "PLAYER_ENTERING_WORLD" then
    if ns.session then return end -- only the first loading screen starts a session
    local _, isReload = ...
    InitDB()
    BuildLootPatterns()
    StartOrResume(isReload)
    for _, fn in ipairs(readyFns) do fn() end
    ns.Fire("data")
    C_Timer.NewTicker(1, Tick)
  elseif event == "PLAYER_LOGOUT" then
    if ns.session then
      ns.session.lastSeen = time()
      -- GetMoney() can already return 0 here; keep the last value seen in-game.
      ns.charDB.money = ns.session.lastMoney
    end
  end
end)

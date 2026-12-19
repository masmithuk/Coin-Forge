-- Main: entry point. Creates the App once saved variables load, connects game
-- events to the services, and registers the /cforge command.
local addonName, ns = ...

local events = CreateFrame("Frame")
local handlers = {}
local app, home, minimap, panel, merchant, nameplates, lootRecorder
local placeAuctionHouse

-- Registers a handler for a game event (several handlers may share one). Events differ between game versions,
-- and the retail-based Forever client raises an error for unknown names, which
-- would stop this file loading. So only register events the client knows.
local function on(event, fn)
  local isValid = _G.C_EventUtils and _G.C_EventUtils.IsEventValid
  if isValid and not isValid(event) then return end
  if handlers[event] or pcall(events.RegisterEvent, events, event) then
    handlers[event] = handlers[event] or {}
    table.insert(handlers[event], fn)
  end
end

-- Runs fn at most once per `delay` seconds, after events stop arriving.
local function debounce(delay, fn)
  local pending = false
  return function()
    if pending then return end
    pending = true
    C_Timer.After(delay, function()
      pending = false
      fn()
    end)
  end
end

local function learnName(unit)
  local npcID = ns.GUID.npcID(UnitGUID(unit))
  local name = npcID and UnitName(unit)
  if name and not ns.isSecret(name) then app.loot:setName(npcID, name) end
end

local function printHelp()
  local p = ns.Api.print
  p("commands:")
  p("  /cforge - open or close the home screen")
  p("  /cforge mobs - list the best mobs you've farmed")
  p("  /cforge reset - start a new farming session")
  p("  /cforge skills - show the professions Coin Forge has detected")
  p("  /cforge recipes - with a profession window open, show what the recipe recorder sees")
  p("  /cforge minimap - show or hide the minimap button")
  p("  /cforge config - list settings, /cforge config <name> <value> to change one")
  p("  /cforge history - how the suggestions you acted on turned out")
  p("  /cforge sales [day|week|month|all] - recent sales: paid, after the cut, profit; best items and hour")
  p("  /cforge bags - what the Sell tab finds in each bag")
  p("  /cforge crates [all] - cheapest Waylaid Crates to fill for Merchant's Favor (all = every level)")
  p("  /cforge ah reset - put the auction house window back where Blizzard places it")
  p("  /cforge history clear [days] - clear finished rounds (older than [days]); totals are kept")
end

local function printConfig(args)
  local p = ns.Api.print
  if #args == 0 then
    local keys = {}
    for key in pairs(ns.Settings.schema) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
      local def, value = ns.Settings.schema[key], app.settings[key]
      local shown = def.kind == "money" and ns.Money.format(value)
        or def.kind == "ratio" and (math.floor(value * 100 + 0.5) .. "%")
        or tostring(value)
      p(("  %s = %s  |cff8c8c99%s|r"):format(key, shown, def.help))
    end
    return
  end
  local ok, err = ns.Settings.set(app.settings, args[1], table.concat(args, " ", 2))
  p(ok and ("%s updated."):format(args[1]) or err)
  if ok then
    minimap:Apply()
    nameplates:refreshAll()
  end
end

local function printMobs()
  local mobs = app:topMobs(10)
  if #mobs == 0 then
    ns.Api.print(("No mob has %d+ kills recorded yet. Loot some mobs first."):format(app.settings.mobMinKills))
    return
  end
  for i, m in ipairs(mobs) do
    ns.Api.print(("%d. %s - %s per kill (%d kills)"):format(i, m.name or ("NPC " .. m.npcID),
      ns.Money.short(m.ev), m.kills))
  end
end

local function history(args)
  local p = ns.Api.print
  if args[1] == "clear" then
    local days = tonumber(args[2])
    if args[2] and not days then return p("Usage: /cforge history clear [days]") end
    local removed = app:clearHistory(days)
    return p(("Track record: cleared %d entries%s, totals kept."):format(removed,
      days and (" older than %d days"):format(days) or ""))
  end
  local lines = ns.HomeModel.trackLines(app:trackRecord())
  if #lines == 0 then return p("No track record yet: buy a deal or post from the Sell tab and it starts here.") end
  for _, line in ipairs(lines) do p(line) end
  local advice = app:tidyAdvice()
  if advice then p(ns.HomeModel.tidyText(advice) .. " Type /cforge history clear 30.") end
end

local SALES_SHOWN = 10

local function printSales(args)
  local p, SM = ns.Api.print, ns.SalesModel
  local kind = args[1] or "week"
  if kind ~= "all" and not SM.since(kind, 0) then return p("Usage: /cforge sales [day|week|month|all]") end
  local now = app.clock()
  local since = SM.since(kind, now)
  local rows = {}
  for _, r in ipairs(app:sales()) do
    if not since or r.t >= since then rows[#rows + 1] = r end
  end
  if #rows == 0 then return p((SM.emptyText(kind):gsub("\n", " "))) end
  local rep = app:salesReport(since, rows)
  p(SM.footer(rep))
  for _, line in ipairs(SM.summaryLines(rep, ns.ItemInfo.name)) do p(line) end
  for i = 1, math.min(SALES_SHOWN, #rows) do
    local c = SM.cells(rows[i], ns.ItemInfo.name, now)
    p(("%s: paid %s, got %s, profit %s (%s)"):format(c.name, c.cost, c.net, c.profit, c.when))
  end
end

local CRATES_SHOWN = 10

local function printCrates(args)
  local p = ns.Api.print
  local all = args[1] == "all"
  local level = not all and UnitLevel and UnitLevel("player") or nil
  local rows = app:crateRanking({ level = level })
  if #rows == 0 then return p("No crate bundles priced yet: scan the auction house first.") end
  p(("Cheapest Merchant's Favor%s (hover a crate for every bundle):"):format(
    level and (" at level %d"):format(level) or ""))
  for i = 1, math.min(CRATES_SHOWN, #rows) do
    local r, b = rows[i], rows[i].cheapest
    p(("%d. %s: %d %s for %s%s, %s per Favor"):format(i, r.crate.name, b.qty, b.name,
      b.estimate and "~" or "", ns.Money.short(b.cost), ns.Money.short(b.perFavor)))
  end
end

local function setupCommands()
  local router = ns.Commands.new({
    [""] = function() home:Toggle() end,
    help = printHelp,
    config = printConfig,
    mobs = printMobs,
    history = history,
    sales = printSales,
    crates = printCrates,
    ah = function(args)
      if args[1] ~= "reset" then return ns.Api.print("Drag the auction house window or the Coin Forge panel"
        .. " to move them. /cforge ah reset puts the window back where Blizzard places it.") end
      ns.Mover.reset(app.db.ui.ahFrame or {})
      ns.Api.print("Auction house position reset: it opens in Blizzard's place next time.")
    end,
    bags = function()
      for _, d in ipairs(ns.Bags.diagnose()) do
        ns.Api.print(("bag %d: %d slots, %d items, %d sellable on the AH"):format(d.bag, d.slots, d.items, d.sellable))
      end
    end,
    recipes = function()
      local d = ns.TradeSkillRecorder.diagnose()
      local p = ns.Api.print
      p(("recipe API: %s (classic %s, modern %s)"):format(d.path, tostring(d.hasClassic), tostring(d.hasModern)))
      p(("profession window: %s, %d recipes listed"):format(tostring(d.profession), d.total))
      if d.hasModern then
        p(("modern list: %d recipes, %d learned, %d unlearned, learned flag %s"):format(
          d.modernTotal or 0, d.learned, d.unlearned, d.hasLearnedFlag and "present" or "missing"))
      end
      p("Open a profession window first for useful numbers.")
    end,
    skills = function()
      app:refreshSkills()
      local names = {}
      for name, rank in pairs(app.skills) do names[#names + 1] = name .. " " .. rank end
      table.sort(names)
      ns.Api.print(#names > 0 and ("professions found: " .. table.concat(names, ", "))
        or "no professions found on this character.")
    end,
    reset = function()
      app.session:reset(GetMoney())
      ns.Api.print("New session started.")
    end,
    minimap = function()
      app.settings.showMinimap = not app.settings.showMinimap
      minimap:Apply()
    end,
  })
  _G.SLASH_COINFORGE1, _G.SLASH_COINFORGE2 = "/cforge", "/coinforge"
  SlashCmdList.COINFORGE = function(text) router:run(text) end
end

local function setupAddonCompartment()
  _G.CoinForge_OnCompartmentClick = function() home:Toggle() end
  _G.CoinForge_OnCompartmentEnter = function(_, button)
    GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
    ns.MinimapButton.fillTooltip(GameTooltip, app)
    GameTooltip:Show()
  end
  _G.CoinForge_OnCompartmentLeave = function() GameTooltip:Hide() end
end

local function start()
  _G.CoinForgeDB = _G.CoinForgeDB or {}
  app = ns.App.new(_G.CoinForgeDB, time)
  ns.app = app

  home = ns.HomeScreen.new(app)
  minimap = ns.MinimapButton.new(app, function() home:Toggle() end)
  minimap:Build()
  panel = ns.AuctionPanel.new(app)
  merchant = ns.MerchantOverlay.new(app)
  nameplates = ns.Nameplates.new({ settings = app.settings, valueOf = function(id) return app:mobValue(id) end })
  lootRecorder = ns.LootRecorder.new(app.loot, function(items) app:onItemsLooted(items) end, app.gather)

  app.trades = ns.TradeRecorder.new({
    book = function() return app:book() end,
    dealFor = function(itemID, kinds) return app:dealFor(itemID, kinds) end,
  })
  app.trades:install()
  -- Blizzard re-lays out its windows when others open: keep the AH where it was moved
  if _G.UpdateUIPanelPositions then hooksecurefunc("UpdateUIPanelPositions", function() placeAuctionHouse() end) end

  ns.Tooltip.install({
    settings = app.settings,
    item = {
      info = function(id) return app.prices:getInfo((app:market()), id) end,
      options = function(id) return app:appraisal():options(id) end,
      best = function(id) return app:appraisal():best(id) end,
      disenchant = function(id) return app:disenchantEstimate(id) end,
      refining = function(id) return app:refining(id) end,
      crate = function(id) return app:crateFill(id) end,
      nameOf = ns.ItemInfo.name,
    },
    unit = {
      expected = function(npcID) return app:mobLootValue(npcID) end,
      topDrops = function(npcID)
        return app.loot:topDrops(npcID, function(id) return app:valueOf(id) end, app.settings.mobDropRows)
      end,
      valuableDrops = function(npcID)
        return app.loot:valuableDrops(npcID, function(id) return app:valueOf(id) end, app.settings.valuableDrop, 3)
      end,
      skinning = function(npcID) return app:mobSkinning(npcID) end,
      nameOf = ns.ItemInfo.name,
    },
    node = {
      expected = function(name) return app:nodeValue(name) end,
      topDrops = function(name) return app:nodeDrops(name) end,
      nameOf = ns.ItemInfo.name,
    },
  })

  app.events:on("scanFailed", function(reason) ns.Api.print("Scan stopped: " .. reason .. ".") end)

  app.events:on("scanComplete", function(result)
    ns.Api.print(("Scan complete: %d items priced, %d deals found."):format(result.itemCount, #app.lastOpportunities))
    nameplates:refreshAll()
  end)

  -- A live search updated an item's prices: refresh the deals once searches settle.
  app.events:on("pricesUpdated", debounce(0.5, function()
    if app.scanner.lastResult then app:findOpportunities() else panel:Refresh() end
  end))

  setupCommands()
  setupAddonCompartment()

  if not app.db.ui.welcomed then
    app.db.ui.welcomed = true
    ns.Api.print("loaded. Click the coin on your minimap (or type /cforge) to get started.")
  end

  -- once per session: hint that the track record could do with a clear-out
  C_Timer.After(15, function()
    local advice = app:tidyAdvice()
    if advice then ns.Api.print(ns.HomeModel.tidyText(advice) .. " Type /cforge history clear 30.") end
  end)
end

-- Game events ------------------------------------------------------------------

on("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  events:UnregisterEvent("ADDON_LOADED")
  start()
end)

-- The auction house window (and the Coin Forge panel docked to it) can be dragged;
-- keep it where the player left it.
placeAuctionHouse = function()
  local ah = _G.AuctionHouseFrame
  if not (ah and panel.frame) then return end
  app.db.ui.ahFrame = app.db.ui.ahFrame or {}
  ns.Mover.attach(ah, app.db.ui.ahFrame, { panel.frame })
  if ah:IsShown() then ns.Mover.apply(ah, app.db.ui.ahFrame, panel.frame) end
end

on("AUCTION_HOUSE_SHOW", function()
  -- the deals of the auction house you're at (faction, neutral, or another realm),
  -- recalculated with this character's current skills and recipes
  app:ensureMarket()
  if app.scanner.lastResult then app:findOpportunities() end
  panel:Show(AuctionHouseFrame)
  placeAuctionHouse()
  -- Blizzard may place its window after this event: put it back next frame too
  C_Timer.After(0, placeAuctionHouse)
end)
on("AUCTION_HOUSE_CLOSED", function()
  app.scanner:onEvent("AUCTION_HOUSE_CLOSED")
  panel:Hide()
end)
on("REPLICATE_ITEM_LIST_UPDATE", function() app.scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE") end)

for _, e in ipairs({ "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED", "UNIT_SPELLCAST_SENT",
  "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" }) do
  on(e, function(...) lootRecorder:onEvent(e, ...) end)
end
for _, e in ipairs(ns.TradeRecorder.EVENTS) do
  on(e, function(...) if app and app.trades then app.trades:onEvent(e, ...) end end)
end
for _, e in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED" }) do
  on(e, function(unit)
    if e == "NAME_PLATE_UNIT_ADDED" then learnName(unit) end
    nameplates:onEvent(e, unit)
  end)
end
on("PLAYER_TARGET_CHANGED", function() learnName("target") end)
on("UPDATE_MOUSEOVER_UNIT", function() learnName("mouseover") end)

local updateMerchant = debounce(0.1, function() merchant:Update() end)
on("MERCHANT_SHOW", function()
  updateMerchant()
  if _G.MerchantFrame_Update and not merchant.hooked then
    merchant.hooked = true
    hooksecurefunc("MerchantFrame_Update", updateMerchant)
  end
end)
on("MERCHANT_UPDATE", updateMerchant)

local recordRecipes = debounce(0.5, function() app:recordRecipes() end)
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE" }) do
  on(e, recordRecipes)
end
on("SKILL_LINES_CHANGED", function() app:refreshSkills() end)
on("PLAYER_LOGIN", function() app:refreshSkills() end) -- skill data may not be ready at ADDON_LOADED

-- Selling: live search results and bag changes.
for _, e in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
  on(e, function(...) app.sellSearch:onEvent(e, ...) end)
end
on("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() panel:OnAuctionHouseReady() end)
on("BAG_UPDATE_DELAYED", debounce(0.3, function() panel:OnBagsChanged() end))

-- Item details arrive asynchronously after a scan. Once they settle, re-run the
-- finders (vendor and disenchant deals need them) and repaint the panel.
on("GET_ITEM_INFO_RECEIVED", debounce(1, function()
  app:onItemInfoReceived()
  panel:Refresh()
end))

events:SetScript("OnEvent", function(_, event, ...)
  if not (app or event == "ADDON_LOADED") then return end
  for _, handler in ipairs(handlers[event] or {}) do handler(...) end
end)

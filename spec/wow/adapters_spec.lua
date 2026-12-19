local addon = require("helpers.addon")
local wow = require("helpers.wow_mock")

local ADAPTERS = {
  "src/WoW/Api.lua", "src/WoW/ItemInfo.lua", "src/WoW/Market.lua", "src/WoW/Scanner.lua",
  "src/WoW/Professions.lua", "src/WoW/TradeSkillRecorder.lua", "src/WoW/LootRecorder.lua",
  "src/WoW/Nameplates.lua", "src/WoW/Merchant.lua", "src/WoW/Tooltip.lua", "src/WoW/TradeRecorder.lua",
}

local function link(id) return "|cff1eff00|Hitem:" .. id .. "::::::::60:::::|h[Item " .. id .. "]|h|r" end

describe("WoW adapters", function()
  local ns
  after_each(function() wow.uninstall() end)

  describe("Api", function()
    before_each(function() wow.install(); ns = addon.loadWith(ADAPTERS) end)

    it("parses item ids from links", function()
      assert.equal(4306, ns.Api.itemIDFromLink(link(4306)))
      assert.is_nil(ns.Api.itemIDFromLink(nil))
    end)

    it("detects whether a nested API exists", function()
      _G.C_Foo = { Bar = function() end }
      assert.is_true(ns.Api.has("C_Foo.Bar"))
      assert.is_false(ns.Api.has("C_Foo.Missing"))
      assert.is_false(ns.Api.has("C_Nope.Bar"))
      _G.C_Foo = nil
    end)
  end)

  describe("ItemInfo", function()
    it("returns item details and caches complete results", function()
      local calls = 0
      wow.install({
        GetItemInfo = function(id)
          calls = calls + 1
          return "Thing", link(id), 2, 38, 30, "Armor", "Cloth", 1, "INVTYPE_CHEST", 123, 450, 4, 1
        end,
      })
      ns = addon.loadWith(ADAPTERS)
      local info = ns.ItemInfo.get(5)
      assert.same({ name = "Thing", link = link(5), quality = 2, itemLevel = 38, classID = 4,
        sellPrice = 450, texture = 123 }, info)
      ns.ItemInfo.get(5)
      assert.equal(1, calls)
    end)

    it("returns nil while the item is not cached by the client", function()
      wow.install()
      ns = addon.loadWith(ADAPTERS)
      assert.is_nil(ns.ItemInfo.get(5))
    end)
  end)

  describe("Market", function()
    before_each(function() wow.install(); ns = addon.loadWith(ADAPTERS) end)

    it("keys markets by realm and faction, or Neutral at goblin towns", function()
      assert.equal("Forever|Horde", ns.Market.key("Forever", "Horde", "Orgrimmar"))
      assert.equal("Forever|Neutral", ns.Market.key("Forever", "Alliance", "Booty Bay"))
      assert.is_true(ns.Market.isNeutralKey("Forever|Neutral"))
      assert.equal("Neutral AH", ns.Market.label("Forever|Neutral"))
      assert.equal("Horde AH", ns.Market.label("Forever|Horde"))
    end)

    it("reads the current market from the game", function()
      _G.GetSubZoneText = function() return "Gadgetzan" end
      local key, neutral = ns.Market.current()
      assert.equal("Forever|Neutral", key)
      assert.is_true(neutral)
    end)
  end)

  describe("Scanner", function()
    local replicate, events, prices, db, now

    before_each(function()
      replicate = {
        -- name, texture, count, quality, usable, level, levelType, minBid, minIncrement,
        -- buyout, bid, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID, hasAllInfo
        { "Silk", 1, 20, 1, true, 1, "", 1, 1, 2000, 0, false, nil, "a", "a", 0, 4306, true },
        { "Silk", 1, 10, 1, true, 1, "", 1, 1, 1500, 0, false, nil, "b", "b", 0, 4306, true },
        { "Bid only", 1, 1, 1, true, 1, "", 1, 1, 0, 0, false, nil, "c", "c", 0, 99, true },
      }
      now = 100000
      wow.install({
        C_AuctionHouse = {
          ReplicateItems = function() end,
          GetNumReplicateItems = function() return #replicate end,
          GetReplicateItemInfo = function(i) return unpack(replicate[i + 1]) end,
        },
        time = function() return now end,
      })
      ns = addon.loadWith(ADAPTERS)
      db = {}
      prices = ns.PriceDB.new(db, function() return now end)
      events = ns.Events.new()
    end)

    it("scans, stores unit prices and announces completion", function()
      local scanner = ns.Scanner.new(prices, events, db)
      local result
      events:on("scanComplete", function(r) result = r end)
      assert.is_true(scanner:start("Forever|Horde"))
      scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE")
      assert.equal(1, result.itemCount)
      assert.equal(100, prices:getInfo("Forever|Horde", 4306).low) -- 2000/20
      assert.is_false(scanner.running)
    end)

    it("refuses a second scan inside the 15 minute server limit", function()
      local scanner = ns.Scanner.new(prices, events, db)
      scanner:start("Forever|Horde")
      scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE")
      local ok, wait = scanner:start("Forever|Horde")
      assert.is_false(ok)
      assert.equal(900, wait)
      now = now + 901
      assert.is_true((scanner:start("Forever|Horde")))
    end)

    it("keeps a separate cooldown for each realm (PvE and PvP rulesets)", function()
      local scanner = ns.Scanner.new(prices, events, db)
      local PVE, PVP = "CAMWOW EU4 Realm 3 PvE|Alliance", "CAMWOW EU4 Realm 1 PvP|Horde"
      assert.is_true((scanner:start(PVE)))
      scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE")
      assert.equal(0, scanner:cooldownLeft(PVP))
      assert.is_true((scanner:start(PVP)))
      scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE")
      assert.is_false((scanner:start(PVE)))
      assert.equal(900, scanner:cooldownLeft(PVE))
    end)

    it("shares the cooldown between a realm's faction and neutral auction houses", function()
      local scanner = ns.Scanner.new(prices, events, db)
      scanner:start("Forever|Horde")
      scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE")
      assert.is_false((scanner:start("Forever|Neutral")))
    end)

    it("drops the old account-wide cooldown", function()
      db.scanner = { lastStart = now }
      local scanner = ns.Scanner.new(prices, events, db)
      assert.is_true((scanner:start("Forever|Horde")))
    end)

    describe("when a scan gets stuck", function()
      local timers
      local function runTimers()
        local due = timers
        timers = {}
        for _, t in ipairs(due) do t.fn() end
      end
      before_each(function()
        timers = {}
        _G.C_Timer = { After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end }
      end)

      it("gives up when the server never sends scan data, and allows another try", function()
        local scanner = ns.Scanner.new(prices, events, db)
        local reason
        events:on("scanFailed", function(r) reason = r end)
        assert.is_true(scanner:start("Forever|Horde"))
        assert.equal(ns.Scanner.WAIT, timers[1].delay)
        runTimers()
        assert.is_false(scanner.running)
        assert.matches("no scan data", reason)
        assert.equal(0, scanner:cooldownLeft("Forever|Horde"))
        assert.is_true((scanner:start("Forever|Horde")))
      end)

      it("doesn't give up once the data has arrived", function()
        local scanner = ns.Scanner.new(prices, events, db)
        local done
        events:on("scanComplete", function() done = true end)
        scanner:start("Forever|Horde")
        scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE")
        runTimers() -- the watchdog and the batch steps
        runTimers()
        assert.is_true(done)
        assert.is_false(scanner.running)
      end)

      it("stops with the error instead of hanging when reading a result fails", function()
        _G.C_AuctionHouse.GetReplicateItemInfo = function() error("bad index") end
        local scanner = ns.Scanner.new(prices, events, db)
        local reason
        events:on("scanFailed", function(r) reason = r end)
        scanner:start("Forever|Horde")
        scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE")
        assert.is_false(scanner.running)
        assert.matches("bad index", reason)
      end)

      it("gives up if the auction house is closed before the data arrives", function()
        local scanner = ns.Scanner.new(prices, events, db)
        local reason
        events:on("scanFailed", function(r) reason = r end)
        scanner:start("Forever|Horde")
        scanner:onEvent("AUCTION_HOUSE_CLOSED")
        assert.is_false(scanner.running)
        assert.matches("closed", reason)
        assert.equal(0, scanner:cooldownLeft("Forever|Horde"))
      end)
    end)

    it("ignores the update event when no scan is running", function()
      local scanner = ns.Scanner.new(prices, events, db)
      scanner:onEvent("REPLICATE_ITEM_LIST_UPDATE")
      assert.same({}, prices:markets())
    end)
  end)

  describe("TradeRecorder", function()
    local book, rec, deals, now, mail, buyback
    local DAY = 86400
    local OPTS = { unsoldDays = 14, cut = 0.05 }
    local NAMES = { [2589] = "Linen Cloth", [4306] = "Silk Cloth", [5] = "Spider Leg" }

    before_each(function()
      now = 1000 * DAY
      mail, buyback = {}, {}
      deals = { [4306] = { kind = "flip", profit = 300, qty = 3 }, [5] = { kind = "vendorFlip", profit = 40, qty = 2 } }
      wow.install({
        time = function() return now end,
        ERR_AUCTION_EXPIRED_S = "Your auction of %s has expired.",
        GetItemInfo = function(id) return NAMES[id] end,
        C_Item = { GetItemID = function(location) return location.itemID end },
        C_AuctionHouse = {
          PostCommodity = function() return true end,
          PostItem = function() return true end,
          CalculateCommodityDeposit = function(_, _, qty) return 2 * qty end,
          CalculateItemDeposit = function() return 15 end,
          StartCommoditiesPurchase = function() end,
          ConfirmCommoditiesPurchase = function() end,
          PlaceBid = function() end,
          GetNumItemSearchResults = function() return 1 end,
          GetItemSearchResultInfo = function() return { auctionID = 77, quantity = 2, buyoutAmount = 500 } end,
        },
        BuyMerchantItem = function() end,
        BuybackItem = function() end,
        GetMerchantItemID = function() return 5 end,
        GetMerchantItemInfo = function() return "Spider Leg", 1, 60, 1 end,
        GetNumBuybackItems = function() return #buyback end,
        GetBuybackItemInfo = function(i) local b = buyback[i]; return "x", 1, b.price, b.qty end,
        GetBuybackItemLink = function(i) return "|Hitem:" .. buyback[i].id .. ":|h" end,
        GetInboxNumItems = function() return #mail end,
        GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", "Sold", 0, 0, mail[i].daysLeft end,
        GetInboxInvoiceInfo = function(i)
          local m = mail[i]
          return m.type, m.item, "buyer", m.bid, 0, 0, m.cut, 0, 0, 0, m.count
        end,
      })
      ns = addon.loadWith(ADAPTERS)
      book = ns.History.new({}, function() return now end):market("Forever|Horde")
      rec = ns.TradeRecorder.new({
        book = function() return book end,
        dealFor = function(itemID, kinds)
          local d = deals[itemID]
          for _, k in ipairs(kinds) do if d and d.kind == k then return d end end
        end,
      })
      rec:install()
    end)

    local function rounds(kind)
      local list = {}
      for _, r in ipairs(book:rounds(OPTS)) do if r.kind == kind then list[#list + 1] = r end end
      return list
    end

    it("records a commodity purchase tagged with its deal", function()
      C_AuctionHouse.StartCommoditiesPurchase(4306, 3)
      rec:onEvent("COMMODITY_PRICE_UPDATED", 100, 300)
      C_AuctionHouse.ConfirmCommoditiesPurchase(4306, 3)
      rec:onEvent("COMMODITY_PURCHASE_SUCCEEDED")
      local flip = rounds("flip")[1]
      assert.same({ 4306, 300, 300 }, { flip.itemID, flip.cost, flip.predicted })
    end)

    it("doesn't record a commodity purchase that failed", function()
      C_AuctionHouse.StartCommoditiesPurchase(4306, 3)
      C_AuctionHouse.ConfirmCommoditiesPurchase(4306, 3)
      rec:onEvent("COMMODITY_PURCHASE_FAILED")
      rec:onEvent("COMMODITY_PURCHASE_SUCCEEDED")
      assert.equal(0, #book.data.entries)
    end)

    it("records an item purchase from the auction's search result", function()
      rec:onEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4306 })
      C_AuctionHouse.PlaceBid(77, 500)
      rec:onEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
      local e = book.data.entries[1]
      assert.same({ "buy", 4306, 2, 250, "flip" }, { e.e, e.id, e.q, e.p, e.kind })
    end)

    it("logs buys that weren't suggested as untagged", function()
      C_AuctionHouse.StartCommoditiesPurchase(2589, 5)
      rec:onEvent("COMMODITY_PRICE_UPDATED", 10, 50)
      C_AuctionHouse.ConfirmCommoditiesPurchase(2589, 5)
      rec:onEvent("COMMODITY_PURCHASE_SUCCEEDED")
      assert.is_nil(book.data.entries[1].kind)
    end)

    it("records posts with the suggested price and deposit", function()
      rec:expectPost(2589, 12)
      C_AuctionHouse.PostCommodity({ itemID = 2589 }, 2, 20, 10)
      C_AuctionHouse.PostItem({ itemID = 4306 }, 3, 1, nil, 900)
      local a, b = book.data.entries[1], book.data.entries[2]
      assert.same({ "post", 2589, 20, 10, 12, 40 }, { a.e, a.id, a.q, a.p, a.s, a.d })
      assert.same({ 4306, 1, 900, 15 }, { b.id, b.q, b.p, b.d })
      assert.is_nil(b.s) -- posted without Coin Forge's suggestion
    end)

    it("records sales from the sale mail once, and expiries from the system message", function()
      C_AuctionHouse.PostCommodity({ itemID = 2589 }, 2, 20, 10)
      C_AuctionHouse.PostItem({ itemID = 4306 }, 3, 1, nil, 900)
      mail = { { type = "seller", item = "Linen Cloth", bid = 200, cut = 10, count = 20, daysLeft = 29.9 } }
      rec:onEvent("MAIL_INBOX_UPDATE")
      rec:onEvent("MAIL_INBOX_UPDATE") -- read again: not a second sale
      rec:onEvent("CHAT_MSG_SYSTEM", "Your auction of Silk Cloth has expired.")
      local sell = book:summary(OPTS).sell
      assert.same({ 2, 1, 1, 190 - 15 }, { sell.rounds, sell.sold, sell.unsold, sell.actual })
    end)

    it("ignores sale mail for items it never saw posted", function()
      mail = { { type = "seller", item = "Spider Leg", bid = 200, cut = 10, count = 1, daysLeft = 29 } }
      rec:onEvent("MAIL_INBOX_UPDATE")
      rec:onEvent("CHAT_MSG_SYSTEM", "Your auction of Spider Leg has expired.")
      rec:onEvent("CHAT_MSG_SYSTEM", "You feel rested.")
      assert.equal(0, #book.data.entries)
    end)

    it("records vendor buys and sales to a merchant", function()
      BuyMerchantItem(3, 2)
      rec:onEvent("MERCHANT_SHOW")
      buyback = { { id = 2589, qty = 1, price = 5 } }
      rec:onEvent("MERCHANT_SHOW")
      buyback[2] = { id = 5, qty = 2, price = 160 }
      rec:onEvent("MERCHANT_UPDATE")
      local e = book.data.entries
      assert.same({ "buy", 5, 2, 60, "vendorFlip" }, { e[1].e, e[1].id, e[1].q, e[1].p, e[1].kind })
      assert.same({ "vendorSale", 5, 2, 80 }, { e[2].e, e[2].id, e[2].q, e[2].p })
      assert.equal(2, #e)
    end)

    it("doesn't count buying back as a sale", function()
      buyback = { { id = 2589, qty = 1, price = 5 }, { id = 5, qty = 2, price = 160 } }
      rec:onEvent("MERCHANT_SHOW")
      BuybackItem(1)
      buyback = { { id = 5, qty = 2, price = 160 } }
      rec:onEvent("MERCHANT_UPDATE")
      assert.equal(0, #book.data.entries)
    end)

    it("handles a full buyback list dropping its oldest item", function()
      buyback = { { id = 1, qty = 1, price = 1 }, { id = 2, qty = 1, price = 1 } }
      rec:onEvent("MERCHANT_SHOW")
      buyback = { { id = 2, qty = 1, price = 1 }, { id = 5, qty = 1, price = 80 } }
      rec:onEvent("MERCHANT_UPDATE")
      assert.equal(1, #book.data.entries)
      assert.equal(5, book.data.entries[1].id)
    end)
  end)

  describe("Professions", function()
    it("reads profession skills from the skill list", function()
      local lines = {
        { "Professions", true }, { "Enchanting", false, false, 150 }, { "Tailoring", false, false, 75 },
        { "Defense", false, false, 300 },
      }
      wow.install({
        GetNumSkillLines = function() return #lines end,
        GetSkillLineInfo = function(i) return unpack(lines[i]) end,
      })
      ns = addon.loadWith(ADAPTERS)
      assert.same({ Enchanting = 150, Tailoring = 75 }, ns.Professions.read())
    end)

    it("reads skills from C_SkillInfo on WoW Forever, expanding collapsed headers first", function()
      local lines = {
        { name = "Secondary Skills", isHeader = true, isCollapsed = false },
        { name = "Cooking", rank = 40 },
        { name = "Professions", isHeader = true, isCollapsed = true },
      }
      local hidden = { { name = "Enchanting", rank = 120 }, { name = "Tailoring", rank = 90 } }
      wow.install({
        C_SkillInfo = {
          GetNumSkillLines = function() return #lines end,
          GetSkillLineInfo = function(i) return lines[i] end,
          ExpandSkillHeader = function(i)
            lines[i].isCollapsed = false
            for n, h in ipairs(hidden) do table.insert(lines, i + n, h) end
          end,
        },
      })
      ns = addon.loadWith(ADAPTERS)
      assert.same({ Cooking = 40, Enchanting = 120, Tailoring = 90 }, ns.Professions.read())
    end)

    it("falls back to GetProfessions on clients without the skill list", function()
      wow.install({
        GetProfessions = function() return 1, nil end,
        GetProfessionInfo = function() return "Mining", 0, 200 end,
      })
      ns = addon.loadWith(ADAPTERS)
      assert.same({ Mining = 200 }, ns.Professions.read())
    end)
  end)

  describe("TradeSkillRecorder", function()
    it("records recipes from the classic trade skill window", function()
      local skills = {
        { "Cloth", "header" },
        { "Bolt of Silk Cloth", "optimal", out = 4305, made = { 1, 1 }, reagents = { { 4306, 4 } } },
      }
      wow.install({
        GetTradeSkillLine = function() return "Tailoring", 150, 225 end,
        GetNumTradeSkills = function() return #skills end,
        GetTradeSkillInfo = function(i) return skills[i][1], skills[i][2] end,
        GetTradeSkillItemLink = function(i) return skills[i].out and link(skills[i].out) end,
        GetTradeSkillNumMade = function(i) return unpack(skills[i].made) end,
        GetTradeSkillNumReagents = function(i) return #skills[i].reagents end,
        GetTradeSkillReagentInfo = function(i, r) return "Silk", 1, skills[i].reagents[r][2] end,
        GetTradeSkillReagentItemLink = function(i, r) return link(skills[i].reagents[r][1]) end,
      })
      ns = addon.loadWith(ADAPTERS)
      local db = {}
      local count = ns.TradeSkillRecorder.record(db, "Thrall-Forever")
      assert.equal(1, count)
      local list = ns.TradeSkillRecorder.recipesFor(db, "Thrall-Forever")
      assert.equal(1, #list)
      local r = list[1]
      assert.equal("Bolt of Silk Cloth", r.name)
      assert.equal("Tailoring", r.profession)
      assert.equal(4305, r.outputItemID)
      assert.same({ { itemID = 4306, qty = 4 } }, r.reagents)
      assert.is_true(r.knownByPlayer)

      local forAlt = ns.TradeSkillRecorder.recipesFor(db, "Jaina-Forever")[1]
      assert.is_false(forAlt.knownByPlayer)
      assert.same({ "Thrall-Forever" }, forAlt.crafters)
    end)

    it("records recipes from the modern trade skill API", function()
      wow.install({
        C_TradeSkillUI = {
          GetAllRecipeIDs = function() return { 77 } end,
          GetBaseProfessionInfo = function() return { professionName = "Alchemy" } end,
          GetRecipeSchematic = function()
            return { name = "Healing Potion", outputItemID = 929, quantityMin = 1, quantityMax = 3,
              reagentSlotSchematics = { { quantityRequired = 2, reagents = { { itemID = 2453 } } } } }
          end,
        },
      })
      ns = addon.loadWith(ADAPTERS)
      local db = {}
      assert.equal(1, ns.TradeSkillRecorder.record(db, "Me"))
      local r = ns.TradeSkillRecorder.recipesFor(db, "Me")[1]
      assert.equal(2, r.outputQty)
      assert.equal("Alchemy", r.profession)
    end)

    describe("learned recipes (WoW Forever lists unlearned ones too)", function()
      local learned
      before_each(function()
        learned = { [77] = true, [78] = false }
        wow.install({
          C_TradeSkillUI = {
            GetAllRecipeIDs = function() return { 77, 78 } end,
            GetBaseProfessionInfo = function() return { professionName = "First Aid" } end,
            GetRecipeInfo = function(id) return { recipeID = id, learned = learned[id] } end,
            GetRecipeSchematic = function(id)
              return { name = "Recipe " .. id, outputItemID = 1000 + id, quantityMin = 1, quantityMax = 1,
                reagentSlotSchematics = { { quantityRequired = 1, reagents = { { itemID = 2589 } } } } }
            end,
          },
        })
        ns = addon.loadWith(ADAPTERS)
      end)

      it("only marks recipes you've learned as known", function()
        local db = {}
        ns.TradeSkillRecorder.record(db, "Dorf-Shammy")
        local list = ns.TradeSkillRecorder.recipesFor(db, "Dorf-Shammy")
        assert.equal(1, #list)
        assert.equal("Recipe 77", list[1].name)
        assert.is_true(list[1].knownByPlayer)
      end)

      it("can include recipes nobody has learned, marked as such", function()
        local db = {}
        ns.TradeSkillRecorder.record(db, "Dorf-Shammy")
        local list = ns.TradeSkillRecorder.recipesFor(db, "Dorf-Shammy", { includeUnlearned = true })
        assert.equal(2, #list)
        assert.is_false(list[2].knownByPlayer)
        assert.is_false(list[2].learnedBySomeone)
        assert.is_true(list[1].learnedBySomeone)
      end)

      it("corrects recipes that were wrongly recorded as known", function()
        local db = { recipes = { ["First Aid:1078"] = { key = "First Aid:1078", name = "Recipe 78",
          profession = "First Aid", outputItemID = 1078, outputQty = 1, reagents = {},
          crafters = { ["Dorf-Shammy"] = true } } } }
        ns.TradeSkillRecorder.record(db, "Dorf-Shammy")
        assert.is_nil(db.recipes["First Aid:1078"].crafters["Dorf-Shammy"])
        assert.equal(1, #ns.TradeSkillRecorder.recipesFor(db, "Dorf-Shammy"))
      end)

      it("diagnoses which recipe API is used and what it reports", function()
        local d = ns.TradeSkillRecorder.diagnose()
        assert.equal("modern", d.path)
        assert.equal("First Aid", d.profession)
        assert.equal(2, d.total)
        assert.equal(1, d.learned)
        assert.equal(1, d.unlearned)
        assert.is_true(d.hasLearnedFlag)
      end)

      it("keeps other characters who did learn it", function()
        local db = { recipes = { ["First Aid:1078"] = { key = "First Aid:1078", name = "Recipe 78",
          profession = "First Aid", outputItemID = 1078, outputQty = 1, reagents = {},
          crafters = { ["Alt-Shammy"] = true } } } }
        ns.TradeSkillRecorder.record(db, "Dorf-Shammy")
        local r = ns.TradeSkillRecorder.recipesFor(db, "Dorf-Shammy")
        assert.equal(2, #r)
        local alt
        for _, x in ipairs(r) do if x.name == "Recipe 78" then alt = x end end
        assert.same({ "Alt-Shammy" }, alt.crafters)
        assert.is_false(alt.knownByPlayer)
      end)
    end)

    it("skips recipes whose links are not loaded yet", function()
      wow.install({
        GetTradeSkillLine = function() return "Tailoring", 1, 75 end,
        GetNumTradeSkills = function() return 1 end,
        GetTradeSkillInfo = function() return "X", "easy" end,
        GetTradeSkillItemLink = function() return nil end,
      })
      ns = addon.loadWith(ADAPTERS)
      assert.equal(0, ns.TradeSkillRecorder.record({}, "Me"))
    end)
  end)

  describe("LootRecorder", function()
    local slots
    before_each(function()
      slots = {
        { type = 1, link = link(10), sources = { "Creature-0-1-0-1-500-AAA", 2 } },
        { type = 2, sources = { "Creature-0-1-0-1-500-AAA", 150, "Creature-0-1-0-1-500-BBB", 50 } },
      }
      wow.install({
        GetNumLootItems = function() return #slots end,
        GetLootSlotType = function(s) return slots[s].type end,
        GetLootSlotLink = function(s) return slots[s].link end,
        GetLootSourceInfo = function(s) return unpack(slots[s].sources) end,
      })
      ns = addon.loadWith(ADAPTERS)
    end)

    it("counts kills on open and records only the slots actually looted", function()
      local loot = ns.LootDB.new({})
      local taken = {}
      local rec = ns.LootRecorder.new(loot, function(items) taken[#taken + 1] = items end)
      rec:onEvent("LOOT_OPENED")
      assert.equal(2, loot:get(500).kills)
      rec:onEvent("LOOT_SLOT_CLEARED", 2) -- take the coin only
      rec:onEvent("LOOT_CLOSED")
      local m = loot:get(500)
      assert.equal(200, m.copper)
      assert.is_nil(m.drops[10])
      assert.equal(0, #taken)
    end)

    describe("gathering", function()
      local clock, spells
      before_each(function()
        clock = 1000
        spells = { [2575] = "Mining", [2366] = "Herb Gathering", [8613] = "Skinning", [133] = "Fireball" }
        _G.GetTime = function() return clock end
        _G.C_Spell = { GetSpellName = function(id) return spells[id] end }
      end)
      after_each(function() _G.C_Spell = nil end)

      local function newRecorder()
        local loot, gather = ns.LootDB.new({}), ns.GatherDB.new({})
        local taken = {}
        local rec = ns.LootRecorder.new(loot, function(items) taken[#taken + 1] = items end, gather)
        return rec, loot, gather, taken
      end

      it("records a mining node by the name of what you cast Mining on", function()
        slots = { { type = 1, link = link(2770), sources = { "GameObject-0-1-0-1-1731-AAA", 2 } } }
        local rec, loot, gather, taken = newRecorder()
        rec:onEvent("UNIT_SPELLCAST_SENT", "player", "Copper Vein", "cast-1", 2575)
        rec:onEvent("LOOT_OPENED")
        rec:onEvent("LOOT_SLOT_CLEARED", 1)
        local n = gather:get("Copper Vein")
        assert.equal(1, n.gathers)
        assert.equal("Mining", n.kind)
        assert.same({ [2770] = 2 }, n.drops)
        assert.same({}, loot.db.mobs)
        assert.same({ { itemID = 2770, qty = 2 } }, taken[1]) -- counts towards the session
      end)

      it("records herbs as Herbalism", function()
        slots = { { type = 1, link = link(2447), sources = { "GameObject-0-1-0-1-1617-BBB", 1 } } }
        local rec, _, gather = newRecorder()
        rec:onEvent("UNIT_SPELLCAST_SENT", "player", "Peacebloom", "cast-2", 2366)
        rec:onEvent("LOOT_OPENED")
        assert.equal("Herbalism", gather:get("Peacebloom").kind)
      end)

      it("puts loot from skinning a corpse into the mob's skinning stats", function()
        slots = { { type = 1, link = link(2318), sources = { "Creature-0-1-0-1-500-AAA", 1 } } }
        local rec, loot = newRecorder()
        rec:onEvent("LOOT_OPENED") -- the kill
        rec:onEvent("LOOT_CLOSED")
        rec:onEvent("UNIT_SPELLCAST_SENT", "player", "Plainstrider", "cast-3", 8613)
        rec:onEvent("LOOT_OPENED") -- the skinning
        rec:onEvent("LOOT_SLOT_CLEARED", 1)
        local m = loot:get(500)
        assert.equal(1, m.kills)
        assert.same({}, m.drops)
        assert.same({ [2318] = 1 }, m.skins.drops)
      end)

      it("ignores loot from objects that weren't gathered (chests, quest objects)", function()
        slots = { { type = 1, link = link(1), sources = { "GameObject-0-1-0-1-99-CCC", 1 } } }
        local rec, _, gather = newRecorder()
        rec:onEvent("UNIT_SPELLCAST_SENT", "player", "Ogre", "cast-4", 133) -- not a gathering spell
        rec:onEvent("LOOT_OPENED")
        rec:onEvent("LOOT_SLOT_CLEARED", 1)
        assert.same({}, gather.db.nodes)
      end)

      it("forgets a gathering cast after a few seconds", function()
        slots = { { type = 1, link = link(2770), sources = { "GameObject-0-1-0-1-1731-DDD", 1 } } }
        local rec, _, gather = newRecorder()
        rec:onEvent("UNIT_SPELLCAST_SENT", "player", "Copper Vein", "cast-5", 2575)
        clock = clock + 60
        rec:onEvent("LOOT_OPENED")
        assert.same({}, gather.db.nodes)
      end)

      it("forgets a gathering cast that was interrupted", function()
        slots = { { type = 1, link = link(2318), sources = { "Creature-0-1-0-1-500-AAA", 1 } } }
        local rec, loot = newRecorder()
        rec:onEvent("UNIT_SPELLCAST_SENT", "player", "Plainstrider", "cast-7", 8613)
        rec:onEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "cast-7", 8613)
        rec:onEvent("LOOT_OPENED") -- looting a corpse normally
        rec:onEvent("LOOT_SLOT_CLEARED", 1)
        assert.same({ [2318] = 1 }, loot:get(500).drops)
        assert.is_nil(loot:get(500).skins)
      end)

      it("only counts skinning on the corpse it was cast on", function()
        slots = { { type = 1, link = link(2318), sources = { "Creature-0-1-0-1-500-AAA", 1 } } }
        local rec, loot = newRecorder()
        loot:setName(500, "Kobold Miner")
        rec:onEvent("UNIT_SPELLCAST_SENT", "player", "Plainstrider", "cast-8", 8613)
        rec:onEvent("LOOT_OPENED")
        rec:onEvent("LOOT_SLOT_CLEARED", 1)
        assert.is_nil(loot:get(500).skins)
      end)

      it("ignores spells cast by other units", function()
        slots = { { type = 1, link = link(2770), sources = { "GameObject-0-1-0-1-1731-EEE", 1 } } }
        local rec, _, gather = newRecorder()
        rec:onEvent("UNIT_SPELLCAST_SENT", "pet", "Copper Vein", "cast-6", 2575)
        rec:onEvent("LOOT_OPENED")
        assert.same({}, gather.db.nodes)
      end)
    end)

    it("reports looted items for the session tracker", function()
      local loot = ns.LootDB.new({})
      local taken
      local rec = ns.LootRecorder.new(loot, function(items) taken = items end)
      rec:onEvent("LOOT_OPENED")
      rec:onEvent("LOOT_SLOT_CLEARED", 1)
      assert.same({ { itemID = 10, qty = 2 } }, taken)
      assert.equal(2, loot:get(500).drops[10])
    end)
  end)

  describe("Nameplates", function()
    before_each(function() wow.install(); ns = addon.loadWith(ADAPTERS) end)

    it("marks mobs above the value threshold with enough kills", function()
      local s = { mobMinValue = 1000, mobMinKills = 5 }
      assert.is_true(ns.Nameplates.shouldMark(1500, 5, s))
      assert.is_false(ns.Nameplates.shouldMark(1500, 4, s))
      assert.is_false(ns.Nameplates.shouldMark(500, 50, s))
      assert.is_false(ns.Nameplates.shouldMark(nil, nil, s))
    end)

    it("adds and removes a marker on a nameplate", function()
      local plate = require("helpers.wow_mock").frame(nil, "Plate")
      _G.C_NamePlate = { GetNamePlateForUnit = function() return plate end }
      _G.UnitGUID = function() return "Creature-0-1-0-1-500-AAA" end
      local np = ns.Nameplates.new({
        settings = { mobMinValue = 1, mobMinKills = 1, showNameplates = true },
        valueOf = function() return 5000, 3 end,
      })
      np:onEvent("NAME_PLATE_UNIT_ADDED", "nameplate1")
      assert.is_true(plate.CoinForgeMarker.shown)
      np:onEvent("NAME_PLATE_UNIT_REMOVED", "nameplate1")
      assert.is_false(plate.CoinForgeMarker.shown)
    end)
  end)

  describe("Merchant", function()
    it("reads merchant items, skipping token-cost items", function()
      local items = {
        { "Thread", 1, 100, 5, -1, true, true, false, id = 2321 },
        { "Token thing", 1, 0, 1, -1, true, true, true, id = 9 },
      }
      wow.install({
        GetMerchantNumItems = function() return #items end,
        GetMerchantItemInfo = function(i) return unpack(items[i]) end,
        GetMerchantItemID = function(i) return items[i].id end,
      })
      ns = addon.loadWith(ADAPTERS)
      local list = ns.Merchant.read()
      assert.same({ { index = 1, itemID = 2321, price = 100, stack = 5, available = -1 } }, list)
      local vendorPrices = {}
      ns.Merchant.recordPrices(list, vendorPrices)
      assert.equal(20, vendorPrices[2321])
    end)
  end)

  describe("Tooltip", function()
    before_each(function() wow.install(); ns = addon.loadWith(ADAPTERS) end)

    it("builds item lines with value, vendor, disenchant and best action", function()
      local lines = ns.Tooltip.itemLines(1, 2, {
        info = function() return { value = 1000, low = 900, days = 3, ageDays = 0 } end,
        options = function() return { auction = 950, vendor = 100 } end,
        best = function() return "auction", 950 end,
      })
      assert.same({ "AH value", "10s  x2 = 20s" }, lines[1])
      assert.same({ "AH lowest", "9s" }, lines[2])
      assert.same({ "Vendor", "1s  x2 = 2s" }, lines[3])
      assert.same({ "Best: Auction", "9s 50c" }, lines[#lines])
    end)

    it("warns when price data is old", function()
      local lines = ns.Tooltip.itemLines(1, 1, {
        info = function() return { value = 1000, low = 900, days = 3, ageDays = 4 } end,
        options = function() return { auction = 950 } end,
        best = function() return "auction", 950 end,
      })
      local found = false
      for _, l in ipairs(lines) do if l[1]:find("4 days old") then found = true end end
      assert.is_true(found)
    end)

    describe("turn into", function()
      local names = { [3576] = "Tin Bar", [2581] = "Heavy Linen Bandage" }
      local function lines(result)
        local out = {}
        ns.Tooltip.refineLines(out, result, function(id) return names[id] end)
        return out
      end

      it("lists what the item can become, per item, with the gain over selling it", function()
        local out = lines({ asIs = 95, options = {
          { name = "Smelt Tin", outputItemID = 3576, inQty = 1, outQty = 1, valueEach = 190, gain = 95,
            knownByPlayer = true },
          { name = "Heavy Linen Bandage", outputItemID = 2581, inQty = 2, outQty = 1, valueEach = 38, gain = -57,
            knownByPlayer = false, crafters = { "Alt-Shammy" } },
        } })
        assert.same({ "Turn into", "" }, { out[1][1], out[1][2] })
        assert.equal("  Tin Bar", out[2][1])
        assert.equal("1s 90c each (+95c)", out[2][2])
        assert.same({ 0.35, 0.9, 0.4 }, out[2][3]) -- better: green
        assert.equal("  Heavy Linen Bandage (2 to 1, Alt-Shammy)", out[3][1])
        assert.equal("38c each (-57c)", out[3][2])
        assert.same({ 0.95, 0.35, 0.35 }, out[3][3]) -- worse: red
      end)

      it("says when the result has no price yet", function()
        local out = lines({ options = { { name = "Smelt Tin", outputItemID = 3576, inQty = 1, outQty = 1,
          knownByPlayer = true } } })
        assert.equal("no price yet", out[2][2])
      end)

      it("shows at most three options and nothing when there are none", function()
        local many = {}
        for i = 1, 5 do many[i] = { name = "R" .. i, outputItemID = i, inQty = 1, outQty = 1, valueEach = 10 } end
        assert.equal(4, #lines({ options = many })) -- heading + 3
        assert.same({}, lines({ options = {} }))
        assert.same({}, lines(nil))
      end)
    end)

    describe("disenchant estimate", function()
      local function lines(estimate)
        return ns.Tooltip.itemLines(1, 1, {
          info = function() return nil end,
          options = function() return {} end,
          best = function() return nil end,
          disenchant = function() return estimate end,
          nameOf = function(id) return ({ [11137] = "Vision Dust", [11135] = "Greater Mystic Essence" })[id] end,
        })
      end

      it("shows the estimate and the likely materials", function()
        local out = lines({ value = 12000, canDo = true, complete = true, outcome = {
          { itemID = 11137, chance = 0.75, min = 1, max = 2, price = 5000 },
          { itemID = 11135, chance = 0.20, min = 1, max = 2, price = 20000 },
        } })
        assert.same({ "Disenchant (estimate)", "1g 20s" }, out[1])
        assert.same({ "  1-2 Vision Dust (75%)", "50s each" }, out[2])
        assert.same({ "  1-2 Greater Mystic Essence (20%)", "2g each" }, out[3])
      end)

      it("says when your Enchanting skill is too low", function()
        local out = lines({ value = 12000, canDo = false, skillNeeded = 150, complete = true, outcome = {} })
        assert.same({ "Disenchant (needs Enchanting 150)", "1g 20s" }, out[1])
      end)

      it("says when material prices are missing", function()
        local out = lines({ value = 0, canDo = true, complete = false, outcome = {
          { itemID = 11137, chance = 1, min = 1, max = 1 },
        } })
        assert.same({ "Disenchant (estimate)", "no material prices yet" }, out[1])
        assert.same({ "  1 Vision Dust (100%)", "?" }, out[2])
      end)
    end)

    describe("waylaid crates", function()
      local function lines(fill)
        return ns.Tooltip.itemLines(1, 1, {
          info = function() return nil end,
          options = function() return {} end,
          best = function() return nil end,
          crate = function() return fill end,
        })
      end
      local crate = { name = "Apprentice Herbs", favor = 5 }

      it("shows the cheapest bundle, its cost per Favor and the others", function()
        local out = lines({ crate = crate, cheapest = { qty = 10, name = "Earthroot", cost = 400, perFavor = 80 },
          bundles = {
            { qty = 10, name = "Earthroot", cost = 400, perFavor = 80 },
            { qty = 20, name = "Peacebloom", cost = 600, perFavor = 120, estimate = true },
            { qty = 10, name = "Mageroyal" },
          } })
        assert.same({ "Cheapest fill: 10 Earthroot", "4s" }, { out[1][1], out[1][2] })
        assert.same({ 0.35, 0.9, 0.4 }, out[1][3])
        assert.same({ "Merchant's Favor", "5 (80c each)" }, out[2])
        assert.same({ "  10 Earthroot", "4s" }, { out[3][1], out[3][2] })
        assert.same({ "  20 Peacebloom", "~6s" }, { out[4][1], out[4][2] })
        assert.same({ "  10 Mageroyal", "no price yet" }, { out[5][1], out[5][2] })
      end)

      it("says when no bundle has a price yet", function()
        local out = lines({ crate = crate, bundles = { { qty = 10, name = "Earthroot" } } })
        assert.same({ "Cheapest fill", "scan the AH first" }, { out[1][1], out[1][2] })
      end)
    end)

    it("shows nothing for items with no data", function()
      local lines = ns.Tooltip.itemLines(1, 1, {
        info = function() return nil end,
        options = function() return {} end,
        best = function() return nil end,
      })
      assert.same({}, lines)
    end)

    it("builds unit lines for learned mobs", function()
      local lines = ns.Tooltip.unitLines(500, {
        expected = function() return 2500, 12 end,
        topDrops = function() return { { itemID = 10, perKill = 0.25, value = 2000 } } end,
        nameOf = function() return "Runecloth" end,
      })
      assert.equal("Loot per kill", lines[1][1])
      assert.matches("25s", lines[1][2])
      assert.matches("12 kills", lines[1][2])
      assert.matches("Runecloth", lines[2][1])
    end)

    it("shows valuable drops with their chance and worth, without repeating best drops", function()
      local names = { [10] = "Runecloth", [20] = "Pattern: Robe", [30] = "Black Pearl" }
      local lines = ns.Tooltip.unitLines(500, {
        expected = function() return 2500, 40 end,
        topDrops = function() return { { itemID = 10, perKill = 0.25, value = 2000 },
          { itemID = 30, perKill = 0.1, value = 1500 } } end,
        valuableDrops = function() return { { itemID = 20, perKill = 0.025, each = 120000 },
          { itemID = 30, perKill = 0.1, each = 15000 } } end,
        nameOf = function(id) return names[id] end,
      })
      assert.equal("Valuable drops", lines[4][1])
      assert.same({ "  Pattern: Robe 3%", "12g each" }, { lines[5][1], lines[5][2] })
      assert.equal(5, #lines)
    end)

    it("shows a chance for every listed drop, <1% for the very rare", function()
      local names = { [10] = "Linen Cloth", [11] = "Lucky Charm" }
      local lines = ns.Tooltip.unitLines(500, {
        expected = function() return 100, 300 end,
        topDrops = function() return { { itemID = 10, perKill = 0.6, value = 60 },
          { itemID = 11, perKill = 1 / 300, value = 3 } } end,
        nameOf = function(id) return names[id] end,
      })
      assert.same({ "  Linen Cloth 60%", "60c" }, { lines[2][1], lines[2][2] })
      assert.equal("  Lucky Charm <1%", lines[3][1])
    end)

    it("shows rare drops under 1% as <1%", function()
      local lines = ns.Tooltip.unitLines(500, {
        expected = function() return 2500, 300 end,
        topDrops = function() return {} end,
        valuableDrops = function() return { { itemID = 20, perKill = 1 / 300, each = 120000 } } end,
        nameOf = function() return "Pattern: Robe" end,
      })
      assert.equal("  Pattern: Robe <1%", lines[3][1])
    end)

    it("shows skinning separately from the kill's loot", function()
      local base = {
        expected = function() return 2500, 12 end,
        topDrops = function() return {} end,
        nameOf = function(id) return ({ [2318] = "Light Leather" })[id] end,
      }
      base.skinning = function()
        return { ev = 1500, count = 8, canDo = true, drops = { { itemID = 2318, perKill = 1.5, value = 1500 } } }
      end
      local lines = ns.Tooltip.unitLines(500, base)
      assert.same({ "Skinning per corpse", "15s (8 skinned)" }, { lines[2][1], lines[2][2] })
      assert.equal("  Light Leather x1.5", lines[3][1])

      base.skinning = function() return { ev = 1500, count = 8, canDo = false, drops = {} } end
      assert.equal("Skinning per corpse (needs Skinning)", ns.Tooltip.unitLines(500, base)[2][1])

      base.skinning = function() return nil end
      assert.equal(1, #ns.Tooltip.unitLines(500, base))
    end)

    it("shows a gathering node's value and yields", function()
      local lines = ns.Tooltip.nodeLines("Copper Vein", {
        expected = function() return 1800, 12 end,
        topDrops = function() return { { itemID = 2770, perGather = 2.3, value = 1500 },
          { itemID = 774, perGather = 0.06, value = 300 } } end,
        nameOf = function(id) return ({ [2770] = "Copper Ore", [774] = "Malachite" })[id] end,
      })
      assert.same({ "Per gather", "18s (12 gathers)" }, lines[1])
      assert.same({ "  Copper Ore x2.3", "15s" }, lines[2])
      assert.same({ "  Malachite 6%", "3s" }, lines[3])
      assert.same({}, ns.Tooltip.nodeLines("Nope", { expected = function() return nil end }))
    end)

    it("adds node lines to world object tooltips", function()
      _G.GameTooltipTextLeft1 = require("helpers.wow_mock").frame(nil)
      _G.GameTooltipTextLeft1.text = "Copper Vein"
      ns.Tooltip.install({
        settings = { showTooltips = true },
        item = {}, unit = {},
        node = {
          expected = function(name) if name == "Copper Vein" then return 1800, 12 end end,
          topDrops = function() return {} end,
          nameOf = function() return nil end,
        },
      })
      _G.GameTooltip:Fire("OnShow")
      local added
      for _, call in ipairs(_G.GameTooltip.calls) do
        if call[1] == "AddDoubleLine" and call[2] == "Per gather" then added = call[3] end
      end
      assert.equal("18s (12 gathers)", added)
      _G.GameTooltipTextLeft1 = nil
    end)

    describe("in instances, where the game hides some unit data", function()
      local SECRET = "Creature-0-1-0-1-622-SECRET"
      local printed, calls
      local function unitDeps(expected)
        return {
          settings = { showTooltips = true },
          item = {},
          unit = { expected = expected, topDrops = function() return {} end, nameOf = function() end },
          node = { expected = function(name) calls = calls + 1; if name == "Copper Vein" then return 1, 1 end end,
            topDrops = function() return {} end, nameOf = function() end },
        }
      end
      before_each(function()
        printed, calls = {}, 0
        _G.issecretvalue = function(v) return v == SECRET end
        _G.UnitGUID = function() return SECRET end
        _G.GameTooltip.GetUnit = function() return "Goblin Engineer", "mouseover" end
        _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = msg end }
      end)
      after_each(function() _G.issecretvalue = nil end)

      it("skips mobs whose GUID is secret", function()
        assert.is_nil(ns.GUID.npcID(SECRET))
        assert.is_false(ns.GUID.isObject(SECRET))
        local asked = false
        ns.Tooltip.install(unitDeps(function() asked = true end))
        _G.GameTooltip:Fire("OnTooltipSetUnit")
        assert.is_false(asked)
        assert.same({}, printed)
      end)

      it("skips tooltips whose title is secret", function()
        _G.GameTooltip.GetUnit = function() return nil end
        _G.GameTooltipTextLeft1 = require("helpers.wow_mock").frame(nil)
        _G.GameTooltipTextLeft1.text = SECRET
        ns.Tooltip.install(unitDeps(function() end))
        _G.GameTooltip:Fire("OnShow")
        assert.equal(0, calls)
        _G.GameTooltipTextLeft1 = nil
      end)

      it("reports a failing tooltip hook once and pauses it instead of erroring every refresh", function()
        _G.UnitGUID = function() return "Creature-0-1-0-1-622-AAA" end
        local tries = 0
        ns.Tooltip.install(unitDeps(function() tries = tries + 1; error("boom") end))
        _G.GameTooltip:Fire("OnTooltipSetUnit")
        _G.GameTooltip:Fire("OnTooltipSetUnit")
        _G.GameTooltip:Fire("OnTooltipSetUnit")
        assert.equal(1, tries)
        assert.equal(1, #printed)
        assert.matches("boom", printed[1])
      end)
    end)

    it("returns no unit lines for unknown mobs", function()
      assert.same({}, ns.Tooltip.unitLines(1, { expected = function() return nil end }))
    end)
  end)
end)

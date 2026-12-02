local addon = require("helpers.addon")

describe("WaylaidCrates", function()
  local ns, W
  before_each(function()
    ns = addon.loadCore()
    W = ns.WaylaidCrates
  end)

  local PEACEBLOOM, SILVERLEAF, EARTHROOT, MAGEROYAL, BRIARTHORN = 2447, 765, 2449, 785, 2450

  describe("finding a crate", function()
    it("matches a crate by its item name", function()
      local crate = W.byName("Waylaid Crate: Apprentice Herbs")
      assert.equal("Apprentice Herbs", crate.name)
      assert.equal(5, #crate.bundles)
    end)

    it("tells similar names apart", function()
      assert.equal("Earthly Expert Herbs", W.byName("Waylaid Crate: Earthly Expert Herbs").name)
      assert.equal("Flowering Expert Herbs", W.byName("Waylaid Crate: Flowering Expert Herbs").name)
    end)

    it("ignores the unread crate and other items", function()
      assert.is_nil(W.byName("Waylaid Crate"))
      assert.is_nil(W.byName("Peacebloom"))
      assert.is_nil(W.byName(nil))
    end)

    it("has every crate with at least two bundles", function()
      assert.equal(30, #W.all())
      for _, c in ipairs(W.all()) do
        assert.is_true(#c.bundles >= 2, c.name)
        for _, b in ipairs(c.bundles) do
          assert.is_number(b.itemID)
          assert.is_true(b.qty > 0)
        end
      end
    end)
  end)

  describe("buying a quantity", function()
    local listings = { { price = 10, count = 5 }, { price = 12, count = 10 }, { price = 50, count = 100 } }

    it("walks the cheapest listings", function()
      assert.equal(5 * 10 + 5 * 12, W.buyCost(listings, 10))
      assert.equal(5 * 10 + 10 * 12 + 5 * 50, W.buyCost(listings, 20))
    end)

    it("returns nil when not enough is listed", function()
      assert.is_nil(W.buyCost({ { price = 10, count = 3 } }, 10))
      assert.is_nil(W.buyCost(nil, 10))
    end)
  end)

  describe("evaluating a crate", function()
    local crate
    before_each(function() crate = W.byName("Waylaid Crate: Apprentice Herbs") end)

    local function evaluate(costs)
      return W.evaluate(crate, function(itemID, qty)
        local c = costs[itemID]
        if c then return c.unit * qty, c.estimate end
      end)
    end

    it("puts the cheapest bundle first, with its cost per Favor", function()
      local r = evaluate({
        [PEACEBLOOM] = { unit = 30 }, [SILVERLEAF] = { unit = 25 }, [EARTHROOT] = { unit = 40 },
        [MAGEROYAL] = { unit = 90 }, [BRIARTHORN] = { unit = 70 },
      })
      assert.equal(EARTHROOT, r.cheapest.itemID)
      assert.equal(400, r.cheapest.cost)
      assert.equal(80, r.cheapest.perFavor) -- 400 / 5 Favor
      assert.same({ EARTHROOT, SILVERLEAF, PEACEBLOOM, BRIARTHORN, MAGEROYAL }, {
        r.bundles[1].itemID, r.bundles[2].itemID, r.bundles[3].itemID, r.bundles[4].itemID, r.bundles[5].itemID,
      })
    end)

    it("lists bundles without a price last and still picks from the priced ones", function()
      local r = evaluate({ [MAGEROYAL] = { unit = 90 } })
      assert.equal(MAGEROYAL, r.cheapest.itemID)
      assert.equal(MAGEROYAL, r.bundles[1].itemID)
      assert.is_nil(r.bundles[2].cost)
      assert.equal(5, #r.bundles)
    end)

    it("has no cheapest bundle when nothing is priced", function()
      local r = evaluate({})
      assert.is_nil(r.cheapest)
      assert.equal(5, #r.bundles)
    end)

    it("keeps whether a cost is an estimate", function()
      local r = evaluate({ [EARTHROOT] = { unit = 40, estimate = true } })
      assert.is_true(r.cheapest.estimate)
    end)
  end)

  describe("ranking every crate", function()
    it("orders crates by cost per Favor and leaves unpriced ones out", function()
      local prices = { [4231] = 100, [2770] = 10 } -- Cured Light Hide, Copper Ore
      local rows = W.rank(function(itemID, qty)
        if prices[itemID] then return prices[itemID] * qty end
      end)
      assert.equal(2, #rows)
      assert.equal("Apprentice Fabrics", rows[1].crate.name) -- 200 for 10 Favor = 20 each
      assert.equal(20, rows[1].cheapest.perFavor)
      assert.equal("Apprentice Ore", rows[2].crate.name)      -- 200 for 5 Favor = 40 each
    end)

    it("can be limited to crates a level can fill", function()
      local rows = W.rank(function(_, qty) return qty end, { level = 15 })
      for _, r in ipairs(rows) do assert.is_true(r.crate.level <= 15) end
      assert.is_true(#rows > 0)
    end)
  end)
end)

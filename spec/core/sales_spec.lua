local addon = require("helpers.addon")

describe("Sales", function()
  local ns, now, book
  local HOUR, DAY = 3600, 86400
  local OPTS = { cut = 0.05 }
  local function hourOf(t) return math.floor(t / HOUR) % 24 end

  before_each(function()
    ns = addon.loadCore()
    now = 1000 * DAY -- midnight
    book = ns.History.new({}, function() return now end):market("Forever|Horde")
  end)

  local function rows() return ns.Sales.rows(book.data.entries, OPTS) end

  it("turns each sale into a row: bought for, after the cut and profit", function()
    book:buy(4304, 10, 100) -- untagged buys count too
    book:post(4304, 10, 150, nil, 5)
    now = now + 19 * HOUR
    book:sold(4304, 10, 1425)
    local r = rows()[1]
    assert.same({ itemID = 4304, qty = 10, t = now, net = 1425, boughtQty = 10, cost = 1000, profit = 425 },
      { itemID = r.itemID, qty = r.qty, t = r.t, net = r.net, boughtQty = r.boughtQty, cost = r.cost,
        profit = r.profit })
  end)

  it("pairs buys oldest first across partial sales, newest sale first", function()
    book:buy(4304, 5, 100)
    book:buy(4304, 5, 120)
    book:post(4304, 10, 200, nil, 0)
    book:sold(4304, 3, 570)
    now = now + HOUR
    book:sold(4304, 4, 760)
    local list = rows()
    assert.equal(2, #list)
    assert.same({ 4, 2 * 100 + 2 * 120, 760 - 440 }, { list[1].qty, list[1].cost, list[1].profit })
    assert.same({ 3, 300, 270 }, { list[2].qty, list[2].cost, list[2].profit })
  end)

  it("estimates the money from the post price when the mail wasn't read", function()
    book:buy(4304, 2, 100)
    book:post(4304, 2, 200, nil, 0)
    book:sold(4304, 2, nil)
    assert.same({ 380, 180 }, { rows()[1].net, rows()[1].profit })
  end)

  it("has no profit for items you never bought (farmed or crafted)", function()
    book:post(2589, 20, 10, nil, 0)
    book:sold(2589, 20, 190)
    local r = rows()[1]
    assert.same({ 0, 0 }, { r.boughtQty, r.cost })
    assert.is_nil(r.profit)
  end)

  it("counts profit only on the bought share of a sale", function()
    book:buy(2589, 5, 8)
    book:post(2589, 20, 10, nil, 0)
    book:sold(2589, 20, 190) -- 5 bought, 15 farmed
    local r = rows()[1]
    assert.same({ 5, 40, math.floor(190 * 5 / 20 - 40) }, { r.boughtQty, r.cost, r.profit })
  end)

  it("doesn't charge an AH sale for units you already sold to a vendor", function()
    book:buy(4304, 5, 100)
    book:vendorSale(4304, 5, 120)
    book:buy(4304, 5, 300)
    book:post(4304, 5, 400, nil, 0)
    book:sold(4304, 5, 1900)
    assert.same({ 1500, 400 }, { rows()[1].cost, rows()[1].profit })
  end)

  describe("report", function()
    local function sale(id, qty, cost, net, hour)
      now = 1000 * DAY + hour * HOUR
      book:buy(id, qty, cost / qty)
      book:post(id, qty, net, nil, 0)
      book:sold(id, qty, net)
    end

    it("ranks items by total profit and by profit per item, and finds the best hour", function()
      sale(4304, 100, 10000, 25000, 19) -- Thick Leather +150 each, +15000
      sale(4234, 10, 1000, 4000, 20)    -- Heavy Leather +300 each, +3000
      sale(4306, 50, 5000, 6000, 9)     -- Silk +20 each, +1000
      sale(4306, 50, 5000, 6000, 19)
      local rep = ns.Sales.report(rows(), { hourOf = hourOf })
      assert.equal(4, rep.count)
      assert.equal(15000 + 3000 + 2000, rep.profit)
      assert.same({ 4304, 15000 }, { rep.best[1].itemID, rep.best[1].profit })
      assert.same({ 4234, 300 }, { rep.perUnit[1].itemID, rep.perUnit[1].each })
      assert.same({ 4306, 2000, 100 }, { rep.best[3].itemID, rep.best[3].profit, rep.best[3].qty })
      assert.equal(19, rep.bestHour)
      assert.equal(16000, rep.hours[19])
      assert.equal(0, rep.hours[0])
    end)

    it("keeps to sales since a time, and leaves losses out of the best lists", function()
      sale(4304, 10, 1000, 2000, 1)
      sale(4306, 10, 1000, 500, 5)
      local rep = ns.Sales.report(rows(), { hourOf = hourOf, since = 1000 * DAY + 3 * HOUR })
      assert.equal(1, rep.count)
      assert.equal(-500, rep.profit)
      assert.same({}, rep.best)
      assert.is_nil(rep.bestHour)
    end)

    it("is empty with no sales", function()
      local rep = ns.Sales.report({}, { hourOf = hourOf })
      assert.same({ 0, 0, 0 }, { rep.count, rep.net, rep.profit })
    end)
  end)
end)

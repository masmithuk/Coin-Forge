local addon = require("helpers.addon")

describe("SalesModel", function()
  local ns, SM
  local DAY = 86400
  local function name(id) return ({ [4304] = "Thick Leather", [4234] = "Heavy Leather" })[id] end

  before_each(function()
    ns = addon.loadCore()
    SM = ns.SalesModel
  end)

  it("gives the start of each period", function()
    assert.equal(10 * DAY - 7 * DAY, SM.since("week", 10 * DAY))
    assert.equal(9 * DAY, SM.since("day", 10 * DAY))
    assert.is_nil(SM.since("all", 10 * DAY))
  end)

  it("fills a row like the screenshot: qty x item, bought for, after the cut, profit, when", function()
    local cells = SM.cells({ itemID = 4304, qty = 512, t = 0, net = 291354, boughtQty = 512, cost = 251717,
      profit = 39637 }, name, 3 * 3600)
    assert.same({ name = "512 x Thick Leather", cost = "25g 17s", net = "29g 13s",
      profit = "+3g 96s", when = "3h ago" }, cells)
  end)

  it("marks sales with nothing bought, and partly bought ones", function()
    local farmed = SM.cells({ itemID = 4304, qty = 20, t = 0, net = 190, boughtQty = 0, cost = 0 }, name, 30)
    assert.same({ "-", "-", "just now" }, { farmed.cost, farmed.profit, farmed.when })
    local part = SM.cells({ itemID = 4304, qty = 20, t = 0, net = 190, boughtQty = 5, cost = 40, profit = 7 },
      name, 2 * DAY)
    assert.same({ "40c (5 of 20)", "2d ago" }, { part.cost, part.when })
  end)

  it("sums up the best items, best per item and best hour", function()
    local lines = SM.summaryLines({ count = 3, net = 1, profit = 1, hours = {}, bestHour = 19,
      best = { { itemID = 4304, profit = 1238134, qty = 512 } },
      perUnit = { { itemID = 4234, each = 124, qty = 10 } } }, name)
    lines.hours = nil
    assert.same({
      "Best items: Thick Leather +123g 81s",
      "Best profit per item: Heavy Leather 1s 24c each",
    }, { lines[1], lines[2] })
    assert.matches("^Best hour: 19:00 to 20:00", lines[3])
  end)

  it("explains an empty list", function()
    assert.matches("mailbox", SM.emptyText("all"))
    assert.matches("7 days", SM.emptyText("week"))
  end)

  it("draws profit by hour as bar heights from 0 to 1", function()
    local hours = {}
    for h = 0, 23 do hours[h] = 0 end
    hours[19], hours[9], hours[3] = 400, 100, -50
    local bars = SM.bars({ hours = hours })
    assert.same({ 1, 0.25, 0 }, { bars[20], bars[10], bars[4] })
  end)
end)

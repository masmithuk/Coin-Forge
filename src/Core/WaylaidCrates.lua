-- WaylaidCrates: the cheapest bundle to fill each Waylaid Crate at current
-- auction house prices, and which crates give Merchant's Favor most cheaply.
-- Reads Data/WaylaidCrates; prices come in through a `costOf` function.
local _, ns = ...

local WaylaidCrates = {}
ns.WaylaidCrates = WaylaidCrates

local PREFIX = "Waylaid Crate: "

local crates, byName
local function load()
  if crates then return end
  crates, byName = {}, {}
  for i, c in ipairs(ns.Data.WaylaidCrates) do
    local bundles = {}
    for j, b in ipairs(c.bundles) do bundles[j] = { itemID = b[1], qty = b[2], name = b[3] } end
    crates[i] = { name = c.name, level = c.level, favor = c.favor, bundles = bundles }
    byName[c.name] = crates[i]
  end
end

function WaylaidCrates.all()
  load()
  return crates
end

--- The crate for an item name such as "Waylaid Crate: Apprentice Herbs", or
--- nil (including the crate whose label hasn't been read yet).
function WaylaidCrates.byName(itemName)
  if type(itemName) ~= "string" or itemName:sub(1, #PREFIX) ~= PREFIX then return nil end
  load()
  return byName[itemName:sub(#PREFIX + 1)]
end

--- Copper to buy `qty` from listings sorted cheapest first ({ price, count }),
--- or nil when fewer than `qty` are listed.
function WaylaidCrates.buyCost(listings, qty)
  local total, left = 0, qty
  for _, l in ipairs(listings or {}) do
    local take = math.min(left, l.count)
    total = total + take * l.price
    left = left - take
    if left == 0 then return total end
  end
  return nil
end

--- Prices every bundle of a crate.
--- @param costOf function(itemID, qty) -> copper or nil, isEstimate
--- @return { crate, bundles = sorted cheapest first (unpriced last), each
---   { itemID, qty, name, cost, perFavor, estimate }, cheapest = first priced or nil }
function WaylaidCrates.evaluate(crate, costOf)
  local bundles = {}
  for i, b in ipairs(crate.bundles) do
    local cost, estimate = costOf(b.itemID, b.qty)
    bundles[i] = {
      itemID = b.itemID, qty = b.qty, name = b.name, cost = cost, estimate = estimate and true or nil,
      perFavor = cost and crate.favor and math.floor(cost / crate.favor + 0.5) or nil, order = i,
    }
  end
  table.sort(bundles, function(a, b)
    if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
    if a.cost and a.cost ~= b.cost then return a.cost < b.cost end
    return a.order < b.order
  end)
  for _, b in ipairs(bundles) do b.order = nil end
  return { crate = crate, bundles = bundles, cheapest = bundles[1].cost and bundles[1] or nil }
end

--- Every crate with a priced bundle, cheapest Merchant's Favor first.
--- @param opts { level = only crates this level can fill } (optional)
function WaylaidCrates.rank(costOf, opts)
  local level = opts and opts.level
  local rows = {}
  for _, crate in ipairs(WaylaidCrates.all()) do
    if not level or crate.level <= level then
      local r = WaylaidCrates.evaluate(crate, costOf)
      if r.cheapest then rows[#rows + 1] = r end
    end
  end
  table.sort(rows, function(a, b)
    if a.cheapest.perFavor ~= b.cheapest.perFavor then return a.cheapest.perFavor < b.cheapest.perFavor end
    return a.crate.name < b.crate.name
  end)
  return rows
end

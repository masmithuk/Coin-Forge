-- Sales: every auction you sold, what you paid for it, and what made the most.
--
-- Reads the History log (buy / post / sold entries) and turns each sale into a row:
--   qty x item    sold together (one sale mail, or one "sold" entry)
--   bought for    what those units cost you, paired with your buys of the item oldest first
--                 (any buy counts: deals, other AH buys, vendor buys)
--   after the cut what the sale paid (the mail's money, or estimated from the post price)
--   profit        after the cut minus bought for, on the bought share only. Units you
--                 never bought (looted, gathered, crafted) have no cost, so no profit.
--
-- report() sums the rows: best items by total profit, best profit per item, and
-- profit by hour of the day, so you can see what to flip and when to post.
local _, ns = ...

local Sales = {}
ns.Sales = Sales

local function queueFor(map, id)
  local q = map[id]
  if not q then
    q = {}
    map[id] = q
  end
  return q
end

-- Takes up to `units` from the oldest lots in `queue` ({ left, price } each).
-- Returns units taken and their total price.
local function take(queue, units)
  local got, total = 0, 0
  for _, lot in ipairs(queue or {}) do
    if units <= 0 then break end
    local n = math.min(lot.left, units)
    if n > 0 then
      lot.left = lot.left - n
      got, total, units = got + n, total + n * lot.price, units - n
    end
  end
  return got, total
end

--- One row per sale, newest first.
--- @param entries History log entries, oldest first
--- @param opts { cut = 0.05 } the AH cut, to estimate sales whose mail wasn't read
--- @return list of { itemID, qty, t, net, boughtQty, cost, profit (nil if nothing was bought) }
function Sales.rows(entries, opts)
  local cut = opts and opts.cut or 0.05
  local buys, posts, rows = {}, {}, {}
  for _, e in ipairs(entries) do
    if e.e == "buy" then
      local q = queueFor(buys, e.id)
      q[#q + 1] = { left = e.q, price = e.p }
    elseif e.e == "post" then
      local q = queueFor(posts, e.id)
      q[#q + 1] = { left = e.q, price = e.p }
    elseif e.e == "expired" then
      take(posts[e.id], e.q)
    elseif e.e == "vendorSale" then
      take(buys[e.id], e.q) -- sold to a merchant: those units can't be on the AH
    elseif e.e == "sold" then
      local listed, gross = take(posts[e.id], e.q)
      local net = e.n
      if not net then
        -- no mail read: units matched to a post sell at its price, less the cut
        net = math.floor(gross * (1 - cut))
        if listed < e.q and listed > 0 then net = math.floor(net * e.q / listed) end
      end
      local boughtQty, cost = take(buys[e.id], e.q)
      local row = { itemID = e.id, qty = e.q, t = e.t, net = net, boughtQty = boughtQty, cost = cost }
      if boughtQty > 0 then row.profit = math.floor(net * boughtQty / e.q - cost) end
      rows[#rows + 1] = row
    end
  end
  local newest = {}
  for i = #rows, 1, -1 do newest[#newest + 1] = rows[i] end
  return newest
end

local function top(list, field, n)
  table.sort(list, function(a, b)
    if a[field] ~= b[field] then return a[field] > b[field] end
    return a.itemID < b.itemID
  end)
  local out = {}
  for i = 1, math.min(n, #list) do out[i] = list[i] end
  return out
end

--- Totals and rankings over the rows.
--- @param opts { hourOf = fn(time) -> 0..23, since = time or nil, top = 3 }
--- @return { count, net, profit, best = { {itemID, profit, qty} }, perUnit = { {itemID, each, qty} },
---   hours = { [0..23] = profit }, bestHour = 0..23 or nil }
function Sales.report(rows, opts)
  local n = opts.top or 3
  local rep = { count = 0, net = 0, profit = 0, hours = {} }
  for h = 0, 23 do rep.hours[h] = 0 end
  local items, order = {}, {}
  for _, r in ipairs(rows) do
    if not opts.since or r.t >= opts.since then
      rep.count = rep.count + 1
      rep.net = rep.net + r.net
      if r.profit then
        rep.profit = rep.profit + r.profit
        local h = opts.hourOf(r.t)
        rep.hours[h] = rep.hours[h] + r.profit
        local it = items[r.itemID]
        if not it then
          it = { itemID = r.itemID, profit = 0, qty = 0 }
          items[r.itemID] = it
          order[#order + 1] = it
        end
        it.profit, it.qty = it.profit + r.profit, it.qty + r.boughtQty
      end
    end
  end

  local winners = {}
  for _, it in ipairs(order) do
    if it.profit > 0 then
      winners[#winners + 1] = { itemID = it.itemID, profit = it.profit, qty = it.qty,
        each = math.floor(it.profit / it.qty) }
    end
  end
  rep.best = top(winners, "profit", n)
  local copy = {}
  for i, w in ipairs(winners) do copy[i] = w end
  rep.perUnit = top(copy, "each", n)

  local best = 0
  for h = 0, 23 do
    if rep.hours[h] > best then rep.bestHour, best = h, rep.hours[h] end
  end
  return rep
end

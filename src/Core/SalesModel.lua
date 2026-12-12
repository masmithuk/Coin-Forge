-- SalesModel: text for the Sales view, the home screen and /cforge sales, kept testable.
local _, ns = ...

local SalesModel = {}
ns.SalesModel = SalesModel

local DAY = 86400

--- Period tabs, shortest first.
SalesModel.PERIODS = {
  { kind = "day", label = "24 hours", days = 1, help = "Sales in the last 24 hours." },
  { kind = "week", label = "7 days", days = 7, help = "Sales in the last 7 days." },
  { kind = "month", label = "30 days", days = 30, help = "Sales in the last 30 days." },
  { kind = "all", label = "All", help = "Every sale in your track record (cleared entries aren't listed)." },
}

local function period(kind)
  for _, p in ipairs(SalesModel.PERIODS) do if p.kind == kind then return p end end
  return nil
end

--- The earliest sale time a period shows, or nil for all.
function SalesModel.since(kind, now)
  local p = period(kind)
  return p and p.days and (now - p.days * DAY) or nil
end

local function signed(copper)
  copper = math.floor(copper or 0)
  return (copper >= 0 and "+" or "") .. ns.Money.short(copper)
end
SalesModel.signed = signed

--- "just now", "5m ago", "3h ago", "2d ago".
function SalesModel.ago(t, now)
  local s = math.max(0, now - t)
  if s < 60 then return "just now" end
  if s < 3600 then return math.floor(s / 60) .. "m ago" end
  if s < DAY then return math.floor(s / 3600) .. "h ago" end
  return math.floor(s / DAY) .. "d ago"
end

--- Cells for one Sales.rows() row.
function SalesModel.cells(row, nameOf, now)
  local cost = "-"
  if row.boughtQty > 0 then
    cost = ns.Money.short(row.cost)
    if row.boughtQty < row.qty then cost = cost .. (" (%d of %d)"):format(row.boughtQty, row.qty) end
  end
  return {
    name = ("%d x %s"):format(row.qty, nameOf(row.itemID) or ("Item " .. row.itemID)),
    cost = cost,
    net = ns.Money.short(row.net),
    profit = row.profit and signed(row.profit) or "-",
    when = SalesModel.ago(row.t, now),
  }
end

local function hourRange(h) return ("%02d:00 to %02d:00"):format(h, (h + 1) % 24) end

--- "Best hour: 19:00 to 20:00, +49g 3s 1c", or nil before any profit.
function SalesModel.hourText(rep)
  if not rep.bestHour then return nil end
  return ("Best hour: %s, %s"):format(hourRange(rep.bestHour), signed(rep.hours[rep.bestHour]))
end

--- Up to three lines: best items, best per item, best hour. Empty before any profitable flip.
function SalesModel.summaryLines(rep, nameOf)
  local lines = {}
  local function names(list, fmt)
    local parts = {}
    for _, it in ipairs(list) do parts[#parts + 1] = fmt(nameOf(it.itemID) or ("Item " .. it.itemID), it) end
    return table.concat(parts, ", ")
  end
  if rep.best and #rep.best > 0 then
    lines[#lines + 1] = "Best items: " .. names(rep.best, function(n, it) return n .. " " .. signed(it.profit) end)
  end
  if rep.perUnit and #rep.perUnit > 0 then
    lines[#lines + 1] = "Best profit per item: " .. names(rep.perUnit, function(n, it)
      return n .. " " .. ns.Money.short(it.each) .. " each"
    end)
  end
  local hour = SalesModel.hourText(rep)
  if hour then lines[#lines + 1] = hour end
  return lines
end

--- "12 sales, 3g after the cut, +1g profit on what you bought".
function SalesModel.footer(rep)
  return ("%d sales, %s after the cut, %s profit on what you bought."):format(rep.count,
    ns.Money.short(rep.net), signed(rep.profit))
end

function SalesModel.emptyText(kind)
  local p = period(kind)
  if p and p.days then
    return ("No sales in the last %s.\nTry a longer period above."):format(p.label)
  end
  return "No sales recorded yet.\nCoin Forge reads your sales from the auction house mail in your mailbox, "
    .. "so open your mailbox after things sell."
end

--- Bar heights (0 to 1) for hours 0..23, as a list indexed 1..24. Losses draw as 0.
function SalesModel.bars(rep)
  local top = 0
  for h = 0, 23 do top = math.max(top, rep.hours[h] or 0) end
  local bars = {}
  for h = 0, 23 do
    local v = rep.hours[h] or 0
    bars[h + 1] = (top > 0 and v > 0) and v / top or 0
  end
  return bars
end

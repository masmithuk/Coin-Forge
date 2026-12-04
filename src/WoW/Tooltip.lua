-- Tooltip: price lines on item tooltips and loot value on mob tooltips.
local _, ns = ...

local Tooltip = {}
ns.Tooltip = Tooltip

local ACTION_LABELS = { auction = "Auction", vendor = "Vendor", disenchant = "Disenchant" }
local STALE_DAYS = 2

local function amount(value, count)
  local text = ns.Money.short(value)
  if count and count > 1 then text = text .. "  x" .. count .. " = " .. ns.Money.short(value * count) end
  return text
end

--- @param deps { info(itemID) -> PriceDB info, options(itemID), best(itemID),
---   crate(itemID) -> App:crateFill result (optional) }
--- @return list of { left, right }
function Tooltip.itemLines(itemID, count, deps)
  local lines = {}
  Tooltip.crateLines(lines, deps.crate and deps.crate(itemID))
  local info = deps.info(itemID)
  if info then
    lines[#lines + 1] = { "AH value", amount(info.value, count) }
    lines[#lines + 1] = { "AH lowest", ns.Money.short(info.low) }
    if info.ageDays >= STALE_DAYS then
      lines[#lines + 1] = { ("Prices are %d days old"):format(info.ageDays), "" }
    end
  end
  local options = deps.options(itemID)
  if options.vendor then lines[#lines + 1] = { "Vendor", amount(options.vendor, count) } end
  Tooltip.disenchantLines(lines, deps.disenchant and deps.disenchant(itemID), deps.nameOf)
  Tooltip.refineLines(lines, deps.refining and deps.refining(itemID), deps.nameOf)
  local action, value = deps.best(itemID)
  if action and #lines > 1 then
    lines[#lines + 1] = { "Best: " .. ACTION_LABELS[action], ns.Money.short(value) }
  end
  return lines
end

local BETTER, WORSE, UNKNOWN = { 0.35, 0.9, 0.4 }, { 0.95, 0.35, 0.35 }, { 0.6, 0.6, 0.65 }
local MAX_REFINE_LINES = 3

--- Appends "Turn into": what the item can be crafted or converted into (see
--- App:refining), valued per item you start with, after the AH cut, with the
--- gain or loss against selling it as it is. Green is better, red is worse.
function Tooltip.refineLines(lines, result, nameOf)
  if not result or #result.options == 0 then return end
  lines[#lines + 1] = { "Turn into", "" }
  for i = 1, math.min(#result.options, MAX_REFINE_LINES) do
    local o = result.options[i]
    local notes = {}
    if o.inQty ~= o.outQty then notes[#notes + 1] = o.inQty .. " to " .. o.outQty end
    if not o.knownByPlayer and o.crafters and #o.crafters > 0 then
      notes[#notes + 1] = table.concat(o.crafters, ", ")
    end
    local name = (nameOf and nameOf(o.outputItemID)) or o.name
    local left = "  " .. name .. (#notes > 0 and (" (" .. table.concat(notes, ", ") .. ")") or "")
    local right, color = "no price yet", UNKNOWN
    if o.valueEach then
      right = ns.Money.short(o.valueEach) .. " each"
      if o.gain then
        right = right .. (" (%s%s)"):format(o.gain >= 0 and "+" or "", ns.Money.short(o.gain))
        color = o.gain > 0 and BETTER or WORSE
      end
    end
    lines[#lines + 1] = { left, right, color }
  end
end

local function bundleCost(b)
  if not b.cost then return "no price yet" end
  return (b.estimate and "~" or "") .. ns.Money.short(b.cost)
end

--- Appends the cheapest way to fill a Waylaid Crate (see App:crateFill), its
--- cost per Merchant's Favor, and every bundle's cost, cheapest first. Costs
--- marked ~ are estimates: too few were listed in the last scan.
function Tooltip.crateLines(lines, fill)
  if not fill then return end
  local best = fill.cheapest
  if not best then
    lines[#lines + 1] = { "Cheapest fill", "scan the AH first", UNKNOWN }
    return
  end
  lines[#lines + 1] = { ("Cheapest fill: %d %s"):format(best.qty, best.name), bundleCost(best), BETTER }
  if fill.crate.favor then
    lines[#lines + 1] = { "Merchant's Favor", ("%d (%s each)"):format(fill.crate.favor, ns.Money.short(best.perFavor)) }
  end
  for _, b in ipairs(fill.bundles) do
    lines[#lines + 1] = { ("  %d %s"):format(b.qty, b.name), bundleCost(b), b == best and BETTER or nil }
  end
end

--- Appends the disenchant estimate (see App:disenchantEstimate) and the
--- likely materials. Shown only to characters with Enchanting.
function Tooltip.disenchantLines(lines, e, nameOf)
  if not e then return end
  local label = e.canDo and "Disenchant (estimate)" or ("Disenchant (needs Enchanting %d)"):format(e.skillNeeded)
  local value = (e.value > 0) and ns.Money.short(e.value) or "no material prices yet"
  lines[#lines + 1] = { label, value }
  for _, o in ipairs(e.outcome) do
    local qty = o.min == o.max and tostring(o.min) or (o.min .. "-" .. o.max)
    local name = nameOf and nameOf(o.itemID) or "?"
    lines[#lines + 1] = {
      ("  %s %s (%d%%)"):format(qty, name, math.floor(o.chance * 100 + 0.5)),
      o.price and (ns.Money.short(o.price) .. " each") or "?",
    }
  end
end

-- "45%" for less than one per kill/gather, "x2.3" for more.
local function rateText(per)
  if per < 1 then return ("%d%%"):format(math.floor(per * 100 + 0.5)) end
  return ("x%.1f"):format(per)
end

local function dropLines(lines, drops, per, nameOf)
  for _, drop in ipairs(drops) do
    lines[#lines + 1] = { "  " .. (nameOf(drop.itemID) or "?") .. " " .. rateText(drop[per]),
      ns.Money.short(drop.value) }
  end
end

local GOLD = { 1, 0.82, 0 }

-- Chance per kill for a valuable drop: "<1%" rather than a misleading "0%".
local function chanceText(per)
  if per < 0.005 then return "<1%" end
  return rateText(per)
end

--- Appends "Valuable drops": expensive items this mob has dropped, with the
--- chance per kill and what one is worth. Items already listed above are skipped.
local function valuableLines(lines, valuable, shown, nameOf)
  local rows = {}
  for _, drop in ipairs(valuable or {}) do
    if not shown[drop.itemID] then
      rows[#rows + 1] = { "  " .. (nameOf(drop.itemID) or "?") .. " " .. chanceText(drop.perKill),
        ns.Money.short(drop.each) .. " each", GOLD }
    end
  end
  if #rows == 0 then return end
  lines[#lines + 1] = { "Valuable drops", "" }
  for _, row in ipairs(rows) do lines[#lines + 1] = row end
end

--- @param deps { expected(npcID) -> ev, kills (loot only); topDrops(npcID); nameOf(itemID);
---   valuableDrops(npcID) -> list of { itemID, perKill, each } (optional);
---   skinning(npcID) -> { ev, count, canDo, drops } or nil (optional) }
function Tooltip.unitLines(npcID, deps)
  local ev, kills = deps.expected(npcID)
  if not ev then return {} end
  local lines = { { "Loot per kill", ("%s (%d kills)"):format(ns.Money.short(ev), kills) } }
  local top = deps.topDrops(npcID)
  dropLines(lines, top, "perKill", deps.nameOf)
  if deps.valuableDrops then
    local shown = {}
    for _, drop in ipairs(top) do shown[drop.itemID] = true end
    valuableLines(lines, deps.valuableDrops(npcID), shown, deps.nameOf)
  end
  local skin = deps.skinning and deps.skinning(npcID)
  if skin then
    local label = skin.canDo and "Skinning per corpse" or "Skinning per corpse (needs Skinning)"
    lines[#lines + 1] = { label, ("%s (%d skinned)"):format(ns.Money.short(skin.ev), skin.count) }
    dropLines(lines, skin.drops or {}, "perKill", deps.nameOf)
  end
  return lines
end

--- Lines for a gathering node (vein, herb) you've gathered before.
--- @param deps { expected(name) -> ev, gathers; topDrops(name); nameOf(itemID) }
function Tooltip.nodeLines(name, deps)
  local ev, gathers = deps.expected(name)
  if not ev then return {} end
  local lines = { { "Per gather", ("%s (%d gather%s)"):format(ns.Money.short(ev), gathers,
    gathers == 1 and "" or "s") } }
  dropLines(lines, deps.topDrops(name), "perGather", deps.nameOf)
  return lines
end

local function addLines(tooltip, lines)
  if #lines == 0 then return end
  tooltip:AddLine("Coin Forge", 1, 0.82, 0)
  for _, l in ipairs(lines) do
    local c = l[3] or { 1, 1, 1 }
    tooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, c[1], c[2], c[3])
  end
end

--- Hooks the game tooltips. `deps` holds item and unit dependencies plus settings.
-- A tooltip hook that errors would error again on every refresh (several times
-- a second while you hover a unit). Instead the first error is reported once
-- in chat and that hook is paused for the rest of the session.
local paused = {}
local function safely(name, fn)
  return function(...)
    if paused[name] then return end
    local ok, err = pcall(fn, ...)
    if not ok then
      paused[name] = true
      ns.Api.print(("%s tooltip lines paused until /reload after an error: %s"):format(name, tostring(err)))
    end
  end
end
Tooltip.safely = safely

function Tooltip.install(deps)
  local function onItem(tooltip, itemID)
    if deps.settings.showTooltips and itemID then addLines(tooltip, Tooltip.itemLines(itemID, 1, deps.item)) end
  end
  local function onUnit(tooltip, guid)
    local npcID = ns.GUID.npcID(guid)
    if deps.settings.showTooltips and npcID then addLines(tooltip, Tooltip.unitLines(npcID, deps.unit)) end
  end

  -- World objects (veins, herbs) have no item or unit: match them by the
  -- tooltip's title against the nodes you've gathered.
  if deps.node and GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnShow", safely("Node", function(tooltip)
      if not deps.settings.showTooltips or tooltip.coinForgeNode then return end
      -- type() is safe on hidden values; testing them directly isn't
      if type(tooltip:GetUnit()) ~= "nil" or type(tooltip:GetItem()) ~= "nil" then return end
      local title = _G[(tooltip:GetName() or "GameTooltip") .. "TextLeft1"]
      local name = title and title:GetText()
      if not name or ns.isSecret(name) then return end
      local lines = Tooltip.nodeLines(name, deps.node)
      if #lines == 0 then return end
      tooltip.coinForgeNode = true
      addLines(tooltip, lines)
      tooltip:Show() -- resize to fit
    end))
    GameTooltip:HookScript("OnHide", function(tooltip) tooltip.coinForgeNode = nil end)
  end

  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, safely("Item", function(tooltip, data)
      onItem(tooltip, data and data.id)
    end))
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, safely("Mob", function(tooltip, data)
      onUnit(tooltip, data and data.guid)
    end))
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", safely("Item", function(tooltip)
      local _, link = tooltip:GetItem()
      onItem(tooltip, ns.Api.itemIDFromLink(link))
    end))
    GameTooltip:HookScript("OnTooltipSetUnit", safely("Mob", function(tooltip)
      local _, unit = tooltip:GetUnit()
      onUnit(tooltip, unit and UnitGUID(unit))
    end))
  end
end

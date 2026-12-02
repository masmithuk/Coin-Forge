-- Waylaid Crates (WoW Forever): every crate and the bundles that fill it.
--
-- Any one bundle fills a crate. `favor` is the Merchant's Favor a filled
-- crate is reported to give; the Artisan amounts are expected, not confirmed.
-- If the game changes a crate, edit this file only - Core/WaylaidCrates.lua
-- reads it. Crates are matched by item name ("Waylaid Crate: Apprentice Herbs").
local _, ns = ...

-- bundle: { itemID, qty, name }
ns.Data.WaylaidCrates = {
  -- Ore
  { name = "Apprentice Ore", level = 10, favor = 5,
    bundles = { { 2770, 20, "Copper Ore" }, { 2771, 20, "Tin Ore" } } },
  { name = "Journeyman Ore", level = 10, favor = 10,
    bundles = { { 2775, 10, "Silver Ore" }, { 2772, 20, "Iron Ore" } } },
  { name = "Expert Ore", level = 20, favor = 15,
    bundles = { { 2776, 10, "Gold Ore" }, { 3858, 20, "Mithril Ore" } } },
  { name = "Artisan Ore", level = 35, favor = 20,
    bundles = { { 7911, 10, "Truesilver Ore" }, { 10620, 20, "Thorium Ore" }, { 11370, 20, "Dark Iron Ore" } } },

  -- Ingots
  { name = "Apprentice Ingots", level = 10, favor = 10,
    bundles = { { 2840, 20, "Copper Bar" }, { 3576, 20, "Tin Bar" }, { 2841, 10, "Bronze Bar" } } },
  { name = "Journeyman Ingots", level = 10, favor = 20,
    bundles = { { 2842, 10, "Silver Bar" }, { 3575, 20, "Iron Bar" } } },
  { name = "Expert Ingots", level = 20, favor = 30,
    bundles = { { 3860, 20, "Mithril Bar" }, { 3859, 15, "Steel Bar" }, { 3577, 10, "Gold Bar" } } },
  { name = "Artisan Ingots", level = 35, favor = 40,
    bundles = { { 11371, 2, "Dark Iron Bar" }, { 6037, 10, "Truesilver Bar" }, { 12359, 20, "Thorium Bar" } } },

  -- Herbs
  { name = "Apprentice Herbs", level = 10, favor = 5,
    bundles = { { 2447, 20, "Peacebloom" }, { 765, 20, "Silverleaf" }, { 2449, 10, "Earthroot" },
      { 785, 10, "Mageroyal" }, { 2450, 10, "Briarthorn" } } },
  { name = "Journeyman Herbs", level = 10, favor = 10,
    bundles = { { 3820, 10, "Stranglekelp" }, { 2453, 10, "Bruiseweed" }, { 3355, 10, "Wild Steelbloom" },
      { 3369, 10, "Grave Moss" }, { 3356, 10, "Kingsblood" } } },
  { name = "Earthly Expert Herbs", level = 20, favor = 15,
    bundles = { { 3357, 20, "Liferoot" }, { 3818, 10, "Fadeleaf" }, { 3821, 10, "Goldthorn" },
      { 3358, 10, "Khadgar's Whisker" } } },
  { name = "Flowering Expert Herbs", level = 20, favor = 15,
    bundles = { { 3819, 10, "Wintersbite" }, { 4625, 10, "Firebloom" }, { 8831, 20, "Purple Lotus" },
      { 8836, 10, "Arthas' Tears" } } },
  { name = "Earthly Artisan Herbs", level = 35, favor = 20,
    bundles = { { 13464, 10, "Golden Sansam" }, { 8838, 20, "Sungrass" }, { 8839, 10, "Blindweed" },
      { 8845, 10, "Ghost Mushroom" }, { 8846, 10, "Gromsblood" } } },
  { name = "Flowering Artisan Herbs", level = 35, favor = 20,
    bundles = { { 13463, 20, "Dreamfoil" }, { 13465, 20, "Mountain Silversage" }, { 13466, 20, "Plaguebloom" },
      { 13467, 20, "Icecap" } } },

  -- Parts
  { name = "Apprentice Parts", level = 10, favor = 10,
    bundles = { { 4359, 16, "Handful of Copper Bolts" }, { 4361, 16, "Copper Tube" },
      { 4363, 4, "Copper Modulator" } } },
  { name = "Journeyman Parts", level = 10, favor = 20,
    bundles = { { 4371, 8, "Bronze Tube" }, { 4375, 7, "Whirring Bronze Gizmo" }, { 4382, 4, "Bronze Framework" },
      { 10558, 45, "Gold Power Core" } } },
  { name = "Expert Parts", level = 20, favor = 30,
    bundles = { { 4387, 8, "Iron Strut" }, { 10559, 5, "Mithril Tube" }, { 10560, 12, "Unstable Trigger" },
      { 10561, 5, "Mithril Casing" } } },
  { name = "Artisan Parts", level = 35, favor = 40,
    bundles = { { 15994, 5, "Thorium Widget" }, { 18631, 5, "Truesilver Transformer" },
      { 16000, 2, "Thorium Tube" } } },

  -- Textiles (cloth and leather)
  { name = "Apprentice Textiles", level = 10, favor = 5,
    bundles = { { 2589, 40, "Linen Cloth" }, { 2318, 20, "Light Leather" } } },
  { name = "Journeyman Textiles", level = 10, favor = 10,
    bundles = { { 2592, 20, "Wool Cloth" }, { 4306, 40, "Silk Cloth" }, { 2319, 20, "Medium Leather" } } },
  { name = "Expert Textiles", level = 20, favor = 15,
    bundles = { { 4338, 40, "Mageweave Cloth" }, { 4234, 20, "Heavy Leather" } } },
  { name = "Artisan Textiles", level = 35, favor = 20,
    bundles = { { 14047, 40, "Runecloth" }, { 4304, 20, "Thick Leather" }, { 8170, 20, "Rugged Leather" } } },

  -- Fabrics (cloth and hide)
  { name = "Apprentice Fabrics", level = 10, favor = 10,
    bundles = { { 4231, 2, "Cured Light Hide" }, { 2996, 20, "Bolt of Linen Cloth" } } },
  { name = "Journeyman Fabrics", level = 10, favor = 20,
    bundles = { { 2997, 6, "Bolt of Woolen Cloth" }, { 4305, 10, "Bolt of Silk Cloth" },
      { 4233, 2, "Cured Medium Hide" } } },
  { name = "Expert Fabrics", level = 20, favor = 30,
    bundles = { { 4339, 8, "Bolt of Mageweave" }, { 4236, 2, "Cured Heavy Hide" } } },
  { name = "Artisan Fabrics", level = 35, favor = 40,
    bundles = { { 14048, 8, "Bolt of Runecloth" }, { 8172, 2, "Cured Thick Hide" } } },

  -- Curiosities (enchanting materials)
  { name = "Apprentice Curiosities", level = 10, favor = 5,
    bundles = { { 10940, 20, "Strange Dust" }, { 10939, 4, "Greater Magic Essence" },
      { 10978, 6, "Small Glimmering Shard" }, { 11084, 2, "Large Glimmering Shard" } } },
  { name = "Journeyman Curiosities", level = 10, favor = 10,
    bundles = { { 11083, 20, "Soul Dust" }, { 11082, 4, "Greater Astral Essence" },
      { 11138, 6, "Small Glowing Shard" }, { 11139, 2, "Large Glowing Shard" } } },
  { name = "Expert Curiosities", level = 20, favor = 15,
    bundles = { { 11137, 20, "Vision Dust" }, { 11135, 4, "Greater Mystic Essence" },
      { 11177, 6, "Small Radiant Shard" }, { 11178, 2, "Large Radiant Shard" } } },
  { name = "Artisan Curiosities", level = 35, favor = 20,
    bundles = { { 11176, 20, "Dream Dust" }, { 11175, 4, "Greater Nether Essence" },
      { 14343, 6, "Small Brilliant Shard" }, { 14344, 2, "Large Brilliant Shard" } } },
}

local core = core or minetest
local XE = rawget(_G, "xd_economy")

XE.MARKET_CATEGORIES = {
	{ id = "mining",   label = "Mining & Ores",    accent = "#38BDF8", active_bg = "#16324F", icons = { "default:pick_diamond", "mcl_tools:pick_diamond", "default:cobble" } },
	{ id = "farming",  label = "Farming & Food",   accent = "#34D399", active_bg = "#133B31", icons = { "farming:wheat", "mcl_farming:wheat_item", "default:apple" } },
	{ id = "woods",    label = "Woods & Nature",   accent = "#FBBF24", active_bg = "#3F2E14", icons = { "default:tree", "mcl_core:tree", "default:sapling" } },
	{ id = "building", label = "Building & Decor", accent = "#A78BFA", active_bg = "#2D214F", icons = { "default:brick", "mcl_core:brick_block", "default:glass" } },
	{ id = "crafting", label = "Crafting & Misc",  accent = "#2DD4BF", active_bg = "#133A40", icons = { "default:mese_crystal", "mcl_core:emerald", "default:book" } },
}

XE.SUBCATEGORY_DEFS = {
	mining = {
		{ id = "stone",        label = "Stone & Cobble",  icons = { "default:cobble", "default:stone", "mcl_core:cobble" } },
		{ id = "sand_gravel",  label = "Sand & Gravel",   icons = { "default:sand", "default:gravel", "mcl_core:sand" } },
		{ id = "clay_flint",   label = "Clay & Obsidian", icons = { "default:obsidian", "default:clay_lump", "default:flint" } },
		{ id = "coal",         label = "Coal & Fuel",     icons = { "default:coal_lump", "mcl_core:coal_lump", "default:coalblock" } },
		{ id = "iron",         label = "Iron & Steel",    icons = { "default:steel_ingot", "default:iron_lump", "mcl_core:iron_ingot" } },
		{ id = "copper_tin",   label = "Copper & Bronze", icons = { "default:bronze_ingot", "default:copper_ingot", "default:tin_ingot" } },
		{ id = "gold",         label = "Gold",            icons = { "default:gold_ingot", "default:gold_lump", "mcl_core:gold_ingot" } },
		{ id = "mese",         label = "Mese & Crystals", icons = { "default:mese_crystal", "default:mese", "default:mese_crystal_fragment" } },
		{ id = "gems",         label = "Diamonds & Gems", icons = { "default:diamond", "mcl_core:diamond", "mcl_core:emerald" } },
		{ id = "ores",         label = "Raw Ores",        icons = { "default:stone_with_diamond", "default:stone_with_gold", "default:stone_with_iron" } },
		{ id = "metal_blocks", label = "Mineral Blocks",  icons = { "default:diamondblock", "default:goldblock", "default:steelblock" } },
		{ id = "other_mining", label = "Other Minerals",  icons = { "default:permafrost", "default:stone" } },
	},
	farming = {
		{ id = "seeds",         label = "Seeds",            icons = { "farming:seed_wheat", "farming:seed_cotton" } },
		{ id = "crops",         label = "Crops & Grain",    icons = { "farming:wheat", "farming:cotton", "farming:straw" } },
		{ id = "fruits",        label = "Fruits & Berries", icons = { "default:apple", "default:blueberries" } },
		{ id = "mushrooms",     label = "Mushrooms",        icons = { "flowers:mushroom_red", "flowers:mushroom_brown" } },
		{ id = "reeds",         label = "Reeds & Cactus",   icons = { "default:cactus", "default:papyrus" } },
		{ id = "meals",         label = "Bread & Meals",    icons = { "farming:bread", "farming:flour" } },
		{ id = "soil",          label = "Dirt & Soil",      icons = { "default:dirt_with_grass", "default:dirt" } },
		{ id = "sea",           label = "Kelp & Coral",     icons = { "default:coral_orange", "default:sand_with_kelp", "flowers:waterlily" } },
		{ id = "other_farming", label = "Other Farming",    icons = { "default:apple" } },
	},
	woods = {
		{ id = "logs",        label = "Tree Logs",       icons = { "default:tree", "default:pine_tree", "default:jungletree" } },
		{ id = "planks",      label = "Wood Planks",     icons = { "default:wood", "default:junglewood", "default:pine_wood" } },
		{ id = "sticks",      label = "Sticks",          icons = { "default:stick" } },
		{ id = "saplings",    label = "Saplings",        icons = { "default:sapling", "default:pine_sapling" } },
		{ id = "leaves",      label = "Leaves & Bushes", icons = { "default:leaves", "default:bush_leaves" } },
		{ id = "flowers",     label = "Flowers",         icons = { "flowers:rose", "flowers:tulip", "flowers:dandelion_yellow" } },
		{ id = "grasses",     label = "Grass & Ferns",   icons = { "default:grass_1", "default:fern_1", "default:junglegrass" } },
		{ id = "snow_ice",    label = "Snow & Ice",      icons = { "default:ice", "default:snowblock", "default:snow" } },
		{ id = "other_woods", label = "Other Nature",    icons = { "default:tree" } },
	},
	building = {
		{ id = "bricks",         label = "Bricks & Blocks", icons = { "default:brick", "default:stonebrick", "default:desert_stonebrick" } },
		{ id = "glass",          label = "Glass & Panes",   icons = { "default:glass", "default:obsidian_glass", "xpanes:pane_flat" } },
		{ id = "lighting",       label = "Torches & Lamps", icons = { "default:torch", "default:meselamp" } },
		{ id = "storage",        label = "Chests & Utility",icons = { "default:chest", "default:furnace", "default:bookshelf" } },
		{ id = "wool",           label = "Wool & Carpets",  icons = { "wool:red", "wool:blue", "wool:white" } },
		{ id = "dyes",           label = "Dyes",            icons = { "dye:red", "dye:blue", "dye:yellow" } },
		{ id = "stairs",         label = "Stairs",          icons = { "stairs:stair_stonebrick", "stairs:stair_wood", "stairs:stair_cobble" } },
		{ id = "slabs",          label = "Slabs",           icons = { "stairs:slab_stonebrick", "stairs:slab_wood", "stairs:slab_cobble" } },
		{ id = "fences_walls",   label = "Fences & Walls",  icons = { "default:fence_wood", "walls:cobble" } },
		{ id = "doors",          label = "Doors & Gates",   icons = { "doors:door_wood", "doors:door_steel" } },
		{ id = "other_building", label = "Other Decor",     icons = { "default:brick" } },
	},
	crafting = {
		{ id = "paper_books",    label = "Paper & Books",     icons = { "default:book", "default:paper" } },
		{ id = "explosives",     label = "TNT & Powder",      icons = { "tnt:tnt", "tnt:gunpowder" } },
		{ id = "rails",          label = "Rails & Carts",     icons = { "carts:rail", "carts:powerrail" } },
		{ id = "vessels",        label = "Vessels & Bottles", icons = { "vessels:glass_bottle", "vessels:steel_bottle" } },
		{ id = "tech",           label = "Tech & Circuits",   icons = { "default:mese_crystal_fragment" } },
		{ id = "mob_drops",      label = "Drops & Materials", icons = { "farming:string" } },
		{ id = "other_crafting", label = "Misc Items",        icons = { "default:mese_crystal_fragment" } },
	},
}

XE.AUCTION_CATEGORIES = {
	{ id = "all",     label = "All Auctions",  accent = "#FBBF24", active_bg = "#3F2E14", icons = { "default:chest", "mcl_chests:chest", "xd_economy:auction_terminal" } },
	{ id = "weapons", label = "Weapons",       accent = "#FB7185", active_bg = "#451A28", icons = { "default:sword_diamond", "mcl_tools:sword_diamond", "default:sword_steel" } },
	{ id = "tools",   label = "Tools",         accent = "#38BDF8", active_bg = "#16324F", icons = { "default:pick_mese", "default:pick_diamond", "mcl_tools:pick_diamond" } },
	{ id = "armor",   label = "Armor & Gear",  accent = "#818CF8", active_bg = "#252452", icons = { "3d_armor:chestplate_diamond", "mcl_armor:chestplate_diamond", "default:steelblock", "default:steel_ingot" } },
	{ id = "custom",  label = "Custom & Rare", accent = "#C084FC", active_bg = "#361D4F", icons = { "default:book", "default:skeleton_key", "xd_economy:portable_link" } },
}

function XE.resolve_icon_list(candidates, fallback)
	if type(candidates) == "table" then
		for _, name in ipairs(candidates) do
			if core.registered_items[name] then
				return name
			end
		end
	end
	if fallback and core.registered_items[fallback] then
		return fallback
	end
	return "xd_economy:portable_link"
end

XE.catalog_index = {
	built = false,
	all_items = {},
	indexed_set = {},
	by_cat_sub = {},
	active_subcats = {},
	subcat_icons = {},
	cat_icons = {},
	auc_cat_icons = {},
	search_icon = "xd_economy:portable_link",
}

local function has_any(hay, patterns)
	for _, p in ipairs(patterns) do
		if hay:find(p, 1, true) then
			return true
		end
	end
	return false
end

function XE.classify_commodity(item_name)
	local def = core.registered_items[item_name]
	if not def then
		return "crafting", "other_crafting"
	end

	local groups = def.groups or {}
	local lname = item_name:lower()
	local ldesc = XE.get_item_label(item_name):lower()
	local hay = lname .. " " .. ldesc
	local mod_prefix = lname:match("^([^:]+):") or ""

	if mod_prefix == "stairs" or mod_prefix == "walls" or mod_prefix == "xpanes"
		or mod_prefix == "doors" or mod_prefix == "wool" or mod_prefix == "dye"
		or mod_prefix == "beds" or (mod_prefix == "vessels" and has_any(hay, { "shelf" }))
		or (groups.wool or 0) > 0 or (groups.dye or 0) > 0
		or has_any(hay, { "stair", "slab", "brick", "glass", "pane", "fence", "gate", "door", "trapdoor",
			"carpet", "wall", "torch", "lamp", "lantern", "chest", "furnace", "sign", "ladder", "bookshelf" }) then
		if has_any(hay, { "stair" }) then return "building", "stairs" end
		if has_any(hay, { "slab" }) then return "building", "slabs" end
		if mod_prefix == "walls" or has_any(hay, { "fence", "wall" }) then return "building", "fences_walls" end
		if mod_prefix == "doors" or has_any(hay, { "door", "trapdoor", "gate" }) then return "building", "doors" end
		if mod_prefix == "wool" or (groups.wool or 0) > 0 or has_any(hay, { "wool", "carpet" }) then return "building", "wool" end
		if mod_prefix == "dye" or (groups.dye or 0) > 0 or has_any(hay, { "dye" }) then return "building", "dyes" end
		if mod_prefix == "xpanes" or has_any(hay, { "glass", "pane" }) then return "building", "glass" end
		if has_any(hay, { "torch", "lamp", "lantern", "meselamp", "glow" }) then return "building", "lighting" end
		if has_any(hay, { "chest", "furnace", "bookshelf", "shelf", "sign", "ladder", "bed" }) then return "building", "storage" end
		if has_any(hay, { "brick" }) then return "building", "bricks" end
		return "building", "other_building"
	end

	if mod_prefix == "farming" or mod_prefix == "mcl_farming"
		or (mod_prefix == "flowers" and has_any(hay, { "mushroom", "waterlily" }))
		or (groups.seed or 0) > 0 or (groups.food or 0) > 0 or (groups.eatable or 0) > 0
		or has_any(hay, { "wheat", "cotton", "seed", "flour", "bread", "apple", "berry", "blueberries",
			"mushroom", "papyrus", "cactus", "kelp", "coral", "carrot", "potato", "melon", "pumpkin",
			"sugar", "bamboo", "straw", "hay", "dirt", "soil", "compost", "meat", "pork", "beef", "fish" }) then
		if (groups.seed or 0) > 0 or has_any(hay, { "seed" }) then return "farming", "seeds" end
		if has_any(hay, { "mushroom" }) then return "farming", "mushrooms" end
		if has_any(hay, { "papyrus", "cactus", "bamboo", "reed", "sugar" }) then return "farming", "reeds" end
		if has_any(hay, { "kelp", "coral", "waterlily" }) then return "farming", "sea" end
		if has_any(hay, { "dirt", "soil", "compost", "turf" }) then return "farming", "soil" end
		if has_any(hay, { "apple", "berry", "blueberries", "melon", "pumpkin" }) then return "farming", "fruits" end
		if has_any(hay, { "bread", "flour", "meat", "pork", "beef", "fish", "pie", "soup", "cookie" }) then return "farming", "meals" end
		if has_any(hay, { "wheat", "cotton", "straw", "hay", "carrot", "potato" }) then return "farming", "crops" end
		return "farming", "other_farming"
	end

	if (groups.tree or 0) > 0 or (groups.wood or 0) > 0 or (groups.leaves or 0) > 0
		or (groups.sapling or 0) > 0 or (groups.flora or 0) > 0 or (groups.flower or 0) > 0
		or mod_prefix == "flowers"
		or has_any(hay, { "tree", "wood", "plank", "log", "sapling", "leaves", "needles", "bush",
			"stick", "flower", "grass", "fern", "ivy", "moss", "snow", "ice" }) then
		if has_any(hay, { "stick" }) then return "woods", "sticks" end
		if (groups.sapling or 0) > 0 or has_any(hay, { "sapling" }) then return "woods", "saplings" end
		if (groups.tree or 0) > 0 or has_any(hay, { "tree", "log", "stem" }) then return "woods", "logs" end
		if (groups.wood or 0) > 0 or has_any(hay, { "wood", "plank" }) then return "woods", "planks" end
		if (groups.leaves or 0) > 0 or has_any(hay, { "leaves", "needles", "bush" }) then return "woods", "leaves" end
		if has_any(hay, { "snow", "ice" }) then return "woods", "snow_ice" end
		if (groups.flower or 0) > 0 or mod_prefix == "flowers" or has_any(hay, { "flower", "rose", "tulip", "dandelion", "geranium", "viola", "chrysanthemum" }) then
			return "woods", "flowers"
		end
		if has_any(hay, { "grass", "fern", "moss", "ivy" }) then return "woods", "grasses" end
		return "woods", "other_woods"
	end

	if (groups.stone or 0) > 0 or (groups.sand or 0) > 0
		or has_any(hay, { "stone", "cobble", "gravel", "flint", "obsidian", "sand", "clay", "permafrost",
			"coal", "iron", "steel", "copper", "tin", "bronze", "gold", "mese", "diamond", "emerald",
			"lapis", "quartz", "amethyst", "netherite", "lump", "ingot", "ore", "mineral", "crystal", "gem" }) then
		if has_any(hay, { "stone_with_", "ore", "mineral" }) then return "mining", "ores" end
		if has_any(hay, { "steelblock", "goldblock", "copperblock", "tinblock", "bronzeblock", "diamondblock", "coalblock", "emeraldblock" })
			or lname == "default:mese" then
			return "mining", "metal_blocks"
		end
		if has_any(hay, { "coal" }) then return "mining", "coal" end
		if has_any(hay, { "iron", "steel" }) then return "mining", "iron" end
		if has_any(hay, { "copper", "tin", "bronze" }) then return "mining", "copper_tin" end
		if has_any(hay, { "gold" }) then return "mining", "gold" end
		if has_any(hay, { "mese" }) then return "mining", "mese" end
		if has_any(hay, { "diamond", "emerald", "lapis", "quartz", "amethyst", "gem", "crystal" }) then return "mining", "gems" end
		if has_any(hay, { "sand", "gravel" }) and not has_any(hay, { "sandstone" }) then return "mining", "sand_gravel" end
		if has_any(hay, { "clay", "flint", "obsidian" }) then return "mining", "clay_flint" end
		if has_any(hay, { "stone", "cobble", "permafrost" }) then return "mining", "stone" end
		return "mining", "other_mining"
	end

	if mod_prefix == "vessels" or has_any(hay, { "vessel", "bottle", "drinking_glass" }) then return "crafting", "vessels" end
	if mod_prefix == "tnt" or has_any(hay, { "tnt", "gunpowder" }) then return "crafting", "explosives" end
	if mod_prefix == "carts" or has_any(hay, { "rail", "cart" }) then return "crafting", "rails" end
	if has_any(hay, { "paper", "book" }) then return "crafting", "paper_books" end
	if has_any(hay, { "mesecon", "wire", "piston", "logic", "switch", "detector" }) then return "crafting", "tech" end
	if has_any(hay, { "string", "bone", "feather", "leather", "wool", "slime" }) then return "crafting", "mob_drops" end
	return "crafting", "other_crafting"
end

function XE.ensure_item_indexed(item_name)
	local idx = XE.catalog_index
	if idx.indexed_set[item_name] then
		return
	end
	if not XE.can_trade_on_order_book(item_name) then
		return
	end
	local cat, sub = XE.classify_commodity(item_name)
	local lbl = XE.get_item_label(item_name)
	local entry = {
		name = item_name,
		label = lbl,
		label_lower = lbl:lower(),
		name_lower = item_name:lower(),
		cat = cat,
		sub = sub,
	}
	idx.indexed_set[item_name] = entry
	table.insert(idx.all_items, entry)
	idx.by_cat_sub[cat] = idx.by_cat_sub[cat] or {}
	idx.by_cat_sub[cat][sub] = idx.by_cat_sub[cat][sub] or {}
	table.insert(idx.by_cat_sub[cat][sub], entry)
	table.sort(idx.by_cat_sub[cat][sub], function(a, b)
		if a.label ~= b.label then return a.label < b.label end
		return a.name < b.name
	end)
end

function XE.build_catalog_index()
	local idx = XE.catalog_index
	idx.all_items = {}
	idx.indexed_set = {}
	idx.by_cat_sub = {}
	idx.active_subcats = {}
	idx.subcat_icons = {}
	idx.cat_icons = {}
	idx.auc_cat_icons = {}
	idx.search_icon = XE.resolve_icon_list({ "default:mese_crystal_fragment", "mcl_core:compass", "xd_economy:portable_link" })

	for cat_id, sub_list in pairs(XE.SUBCATEGORY_DEFS) do
		idx.by_cat_sub[cat_id] = {}
		for _, sdef in ipairs(sub_list) do
			idx.by_cat_sub[cat_id][sdef.id] = {}
		end
	end

	for name, def in pairs(core.registered_items) do
		if XE.can_trade_on_order_book(name) then
			local is_hidden = def.groups and (def.groups.not_in_creative_inventory or 0) > 0
			local has_book = XE.state.books[name] ~= nil
			if (not is_hidden) or has_book then
				local cat, sub = XE.classify_commodity(name)
				local lbl = XE.get_item_label(name)
				local entry = {
					name = name,
					label = lbl,
					label_lower = lbl:lower(),
					name_lower = name:lower(),
					cat = cat,
					sub = sub,
				}
				idx.indexed_set[name] = entry
				table.insert(idx.all_items, entry)
				idx.by_cat_sub[cat] = idx.by_cat_sub[cat] or {}
				idx.by_cat_sub[cat][sub] = idx.by_cat_sub[cat][sub] or {}
				table.insert(idx.by_cat_sub[cat][sub], entry)
			end
		end
	end

	local function sort_entries(list)
		table.sort(list, function(a, b)
			if a.label ~= b.label then return a.label < b.label end
			return a.name < b.name
		end)
	end

	sort_entries(idx.all_items)

	for _, cdef in ipairs(XE.MARKET_CATEGORIES) do
		local cid = cdef.id
		idx.active_subcats[cid] = {}
		local first_in_cat = nil
		for _, sdef in ipairs(XE.SUBCATEGORY_DEFS[cid] or {}) do
			local bucket = idx.by_cat_sub[cid][sdef.id] or {}
			if #bucket > 0 then
				sort_entries(bucket)
				if not first_in_cat then
					first_in_cat = bucket[1].name
				end
				local sc_icon = XE.resolve_icon_list(sdef.icons, bucket[1].name)
				idx.subcat_icons[sdef.id] = sc_icon
				table.insert(idx.active_subcats[cid], {
					id = sdef.id,
					label = sdef.label,
					count = #bucket,
					icon = sc_icon,
				})
			end
		end
		idx.cat_icons[cid] = XE.resolve_icon_list(cdef.icons, first_in_cat)
	end

	for _, acat in ipairs(XE.AUCTION_CATEGORIES) do
		idx.auc_cat_icons[acat.id] = XE.resolve_icon_list(acat.icons, "xd_economy:auction_terminal")
	end

	idx.built = true
end

function XE.get_subcategories(cat_id)
	if not XE.catalog_index.built then
		XE.build_catalog_index()
	end
	return XE.catalog_index.active_subcats[cat_id] or {}
end

function XE.get_subcategory_items(cat_id, sub_id)
	if not XE.catalog_index.built then
		XE.build_catalog_index()
	end
	local cat_tbl = XE.catalog_index.by_cat_sub[cat_id]
	return (cat_tbl and cat_tbl[sub_id]) or {}
end

function XE.search_commodities(query)
	if not XE.catalog_index.built then
		XE.build_catalog_index()
	end
	local q = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if q == "" then
		return XE.catalog_index.all_items
	end
	local out = {}
	for _, entry in ipairs(XE.catalog_index.all_items) do
		if entry.label_lower:find(q, 1, true) or entry.name_lower:find(q, 1, true) then
			table.insert(out, entry)
		end
	end
	return out
end

function XE.classify_unique_stack(stack)
	if not stack or stack:is_empty() then
		return "custom"
	end
	local name = stack:get_name()
	local def = core.registered_items[name] or {}
	local hay = (name .. " " .. XE.get_item_label(name)):lower()
	local groups = def.groups or {}

	if (groups.armor_head or 0) > 0 or (groups.armor_torso or 0) > 0
		or (groups.armor_legs or 0) > 0 or (groups.armor_feet or 0) > 0
		or (groups.armor_shield or 0) > 0
		or has_any(hay, { "helmet", "chestplate", "leggings", "boots", "shield", "armor", "elytra" }) then
		return "armor"
	end

	if has_any(hay, { "sword", "bow", "crossbow", "spear", "trident", "dagger", "club", "battleaxe", "gun", "rifle", "wand" }) then
		return "weapons"
	end

	if def.type == "tool" or def.tool_capabilities
		or has_any(hay, { "pick", "shovel", "axe", "hoe", "shears", "screwdriver", "hammer", "drill", "wrench", "rod" }) then
		return "tools"
	end

	return "custom"
end

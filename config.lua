local core = core or minetest
local XE = rawget(_G, "xd_economy")

local function get_num(key, default)
	local v = tonumber(core.settings:get("xd_economy." .. key))
	if v == nil or v ~= v then
		return default
	end
	return v
end

local function get_bool(key, default)
	local v = core.settings:get_bool("xd_economy." .. key)
	if v == nil then
		return default
	end
	return v
end

XE.HARD_PRICE_FLOORS = {
	["default:diamond"]             = 100,
	["default:stone_with_diamond"]  = 125,
	["default:diamondblock"]        = 900,
	["default:pick_diamond"]        = 300,
	["default:sword_diamond"]       = 200,
	["default:axe_diamond"]         = 300,
	["default:shovel_diamond"]      = 110,
	["farming:hoe_diamond"]         = 200,
	["3d_armor:helmet_diamond"]     = 500,
	["3d_armor:chestplate_diamond"] = 800,
	["3d_armor:leggings_diamond"]   = 700,
	["3d_armor:boots_diamond"]      = 400,
	["3d_armor:shield_diamond"]     = 600,
	["mcl_core:diamond"]            = 100,
	["mcl_core:stone_with_diamond"] = 125,
	["mcl_core:diamondblock"]       = 900,
	["mcl_tools:pick_diamond"]      = 300,
	["mcl_tools:sword_diamond"]     = 200,
	["mcl_tools:axe_diamond"]       = 300,
	["mcl_tools:shovel_diamond"]    = 110,
}

XE.config = {
	autosave_interval_seconds = math.max(60, math.floor(get_num("autosave_interval_hours", 0.5) * 3600)),
	market_order_lifetime_seconds = 86400,
	exchange_tax_rate = math.max(0, math.min(0.5, get_num("market_tax_rate", 0.015))),
	listing_fee_rate = math.max(0, math.min(0.25, get_num("listing_fee_rate", 0.01))),
	auction_base_tax_rate = math.max(0, math.min(0.5, get_num("auction_base_tax_rate", 0.01))),
	auction_luxury_tax_rate = math.max(0, math.min(0.5, get_num("auction_luxury_tax_rate", 0.025))),
	luxury_tax_threshold = 1000,
	max_orders_per_player = math.max(1, math.floor(get_num("max_orders_per_player", 14))),
	max_auctions_per_player = math.max(1, math.floor(get_num("max_auctions_per_player", 10))),
	daily_volume_cap = math.max(0, math.floor(get_num("daily_volume_cap", 500000))),
	price_band_percent = math.max(0.05, math.min(2.0, get_num("price_band_percent", 0.25))),
	price_inertia_volume = math.max(50, math.floor(get_num("price_inertia_volume", 1500))),
	max_price_shift_per_trade = math.max(0.005, math.min(0.25, get_num("max_price_shift_per_trade", 0.04))),
	stacked_pressure_threshold = math.max(32, math.floor(get_num("stacked_pressure_threshold", 250))),

	-- Hybrid VWAP + Order-Book Circuit-Breaker settings
	price_band_multiplier = math.max(1.05, math.min(100.0, get_num("price_band_multiplier", 2.0))),
	vwap_min_trades = math.max(1, math.floor(get_num("vwap_min_trades", 50))),
	orderbook_spread_multiplier = math.max(1.05, math.min(100.0, get_num("orderbook_spread_multiplier", 1.25))),
	patch_override_multiplier = math.max(1.1, math.min(1000.0, get_num("patch_override_multiplier", 15.0))),
	patch_override_active = get_bool("patch_override_active", false),

	min_playtime_seconds = math.max(0, math.floor(get_num("min_playtime_seconds", 0))),
	allow_remote_command = get_bool("allow_remote_command", true),
	min_bid_increment_rate = 0.05,
	min_bid_increment_flat = 5,
	max_tx_items = 3200,
	max_tx_stacks = 32,
	max_transactions_history = 15,
	npc_interact_range = 10,
}
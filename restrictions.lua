local core = core or minetest
local XE = rawget(_G, "xd_economy")

local label_cache = {}
local rate_buckets = {}

function XE.clean_display_text(str)
	if type(str) ~= "string" or str == "" then
		return ""
	end
	if core.get_translated_string then
		str = core.get_translated_string("en", str)
	end
	if core.strip_colors then
		str = core.strip_colors(str)
	end
	str = str:gsub("\27%([^)]*%)", ""):gsub("\27.", "")
	return str
end

function XE.get_item_label(item_name)
	if label_cache[item_name] then
		return label_cache[item_name]
	end
	local def = core.registered_items[item_name]
	if not def then
		return tostring(item_name or "")
	end
	local desc = XE.clean_display_text(def.short_description or def.description or item_name)
	local first_line = desc:match("^([^\n]+)") or item_name
	if first_line == "" then
		first_line = item_name
	end
	label_cache[item_name] = first_line
	return first_line
end

function XE.parse_pos_int(raw, max_limit)
	if type(raw) == "string" then
		raw = raw:gsub("^%s+", ""):gsub("%s+$", "")
		if not raw:match("^%d+$") then
			return nil
		end
	end
	local n = tonumber(raw)
	if not n or n ~= n or n == math.huge or n == -math.huge then
		return nil
	end
	if n ~= math.floor(n) or n < 1 then
		return nil
	end
	local cap = max_limit or 100000000
	if n > cap then
		return nil
	end
	return n
end

function XE.get_max_tx_qty(item_name)
	local def = item_name and core.registered_items[item_name]
	local stack_max = math.max(1, (def and def.stack_max) or 99)
	return math.min(XE.config.max_tx_items, XE.config.max_tx_stacks * stack_max)
end

function XE.get_hard_price_floor(item_name)
	local f = item_name and XE.HARD_PRICE_FLOORS and XE.HARD_PRICE_FLOORS[item_name]
	if type(f) == "number" and f >= 1 then
		return math.floor(f)
	end
	return 1
end

function XE.check_action_rate(player_name)
	local now = core.get_us_time and (core.get_us_time() / 1000000) or os.time()
	local b = rate_buckets[player_name]
	if not b or (now - b.window_start) >= 1.0 then
		rate_buckets[player_name] = { window_start = now, count = 1 }
		return true
	end
	if b.count >= 10 then
		return false, "Too many actions per second."
	end
	b.count = b.count + 1
	return true
end

function XE.clear_player_rate(player_name)
	rate_buckets[player_name] = nil
end

function XE.is_admin(player_name)
	return core.check_player_privs(player_name, { exchange_admin = true })
		or core.check_player_privs(player_name, { server = true })
end

function XE.is_same_ip_alt(player_a, player_b, explicit_b_ip)
	if not player_a or not player_b or player_a == player_b then
		return false
	end
	local ip_a = XE.get_known_ip(player_a)
	local ip_b = explicit_b_ip or XE.get_known_ip(player_b)
	if ip_a and ip_b and ip_a ~= "" and ip_a == ip_b then
		return true
	end
	return false
end

function XE.check_player_eligible(player_name)
	XE.ensure_player(player_name)
	if XE.is_admin(player_name) then
		return true
	end
	local req = XE.config.min_playtime_seconds
	if req > 0 then
		local st = XE.state.stats[player_name]
		if (st.playtime or 0) < req then
			local rem = math.ceil((req - (st.playtime or 0)) / 60)
			return false, "Play " .. rem .. "m more to Trade"
		end
	end
	return true
end

function XE.check_daily_volume(player_name, trade_credits)
	if XE.is_admin(player_name) and core.is_singleplayer() then
		return true
	end
	local cap = XE.config.daily_volume_cap
	if cap <= 0 then
		return true
	end
	XE.ensure_player(player_name)
	local today = math.floor(os.time() / 86400)
	local st = XE.state.stats[player_name]
	local used_player = (st.day_index == today) and (st.daily_volume or 0) or 0
	if used_player + trade_credits > cap then
		return false, "Daily Trade Limit Reached"
	end

	local ip = XE.get_known_ip(player_name)
	if ip and ip ~= "" then
		local ipst = XE.state.ip_stats[ip]
		local used_ip = (ipst and ipst.day_index == today) and (ipst.daily_volume or 0) or 0
		if used_ip + trade_credits > cap then
			return false, "IP Daily Trade Limit Reached"
		end
	end
	return true
end

function XE.check_item_tradable(stack)
	if not stack or stack:is_empty() then
		return false, "No Item Held"
	end
	local name = stack:get_name()
	local def = core.registered_items[name]
	if not def or name == "" or name == "air" or name == "ignore" then
		return false, "Invalid Item"
	end
	if name == "xd_economy:market_npc_spawner" or name == "xd_economy:auction_npc_spawner" then
		return false, "NPC Spawners Cannot Be Traded"
	end
	if core.get_item_group(name, "untradable") > 0 or core.get_item_group(name, "soulbound") > 0 then
		return false, "Soulbound / Untradable"
	end
	local meta = stack:get_meta()
	if meta:get_string("soulbound") ~= "" or meta:get_int("untradable") == 1 then
		return false, "Bound Item"
	end
	return true
end

function XE.is_fungible_commodity(stack)
	if not stack or stack:is_empty() then
		return false
	end
	local name = stack:get_name()
	local def = core.registered_items[name]
	if not def then
		return false
	end
	if name == "xd_economy:market_npc_spawner" or name == "xd_economy:auction_npc_spawner" then
		return false
	end
	if (stack:get_stack_max() or 1) <= 1 then
		return false
	end
	if stack:get_wear() > 0 then
		return false
	end
	local meta_tbl = stack:get_meta():to_table()
	if meta_tbl and meta_tbl.fields and next(meta_tbl.fields) ~= nil then
		return false
	end
	if meta_tbl and meta_tbl.inventory and next(meta_tbl.inventory) ~= nil then
		return false
	end
	return true
end

function XE.can_trade_on_order_book(item_name)
	local def = core.registered_items[item_name]
	if not def or item_name == "" or item_name == "air" or item_name == "ignore" then
		return false, "Unknown Item"
	end
	if item_name == "xd_economy:market_npc_spawner" or item_name == "xd_economy:auction_npc_spawner" then
		return false, "Untradable Item"
	end
	if core.get_item_group(item_name, "untradable") > 0 or core.get_item_group(item_name, "soulbound") > 0 then
		return false, "Untradable Item"
	end
	if (def.stack_max or 99) <= 1 or def.type == "tool" then
		return false, "Use /auction for Unique Gear"
	end
	return true
end

function XE.can_list_on_showcase(stack)
	local ok, err = XE.check_item_tradable(stack)
	if not ok then
		return false, err
	end
	if XE.is_fungible_commodity(stack) then
		return false, "Use /market for Stackable Items"
	end
	return true
end

function XE.get_price_bounds(item_name)
	local hard_floor = XE.get_hard_price_floor(item_name)
	local book = XE.state.books[item_name]
	if not book or not book.ref_price or book.ref_price <= 0 then
		return hard_floor, nil, nil
	end
	local ref = math.max(hard_floor, book.ref_price)
	local delta = XE.config.price_band_percent
	local raw_min = math.floor(ref * (1 - delta))
	local raw_max = math.ceil(ref * (1 + delta))
	local floor_p = math.max(hard_floor, math.min(math.floor(ref) - 2, raw_min))
	local ceil_p  = math.max(floor_p + 2, math.ceil(ref) + 2, raw_max)
	return floor_p, ceil_p, ref
end

function XE.clamp_to_price_bounds(item_name, candidate_price, side)
	local hard_floor = XE.get_hard_price_floor(item_name)
	local p = math.max(hard_floor, math.floor(tonumber(candidate_price) or hard_floor))
	local cfg = XE.config
	local book = XE.state.books[item_name]
	local trade_count = (book and book.trade_count) or 0
	local vwap = book and book.ref_price
	local min_trades = cfg.vwap_min_trades or 50

	if trade_count >= min_trades and type(vwap) == "number" and vwap > 0 then
		local active_mult = (cfg.patch_override_active == true)
			and (cfg.patch_override_multiplier or 15.0)
			or (cfg.price_band_multiplier or 2.0)
		local vwap_floor = math.max(hard_floor, math.floor(vwap / active_mult))
		local vwap_cap = math.max(hard_floor, math.ceil(vwap * active_mult))
		if p < vwap_floor then p = vwap_floor end
		if p > vwap_cap then p = vwap_cap end
	end

	if XE.get_best_book_prices then
		local highest_buy, lowest_sell = XE.get_best_book_prices(item_name)
		local anchor = lowest_sell or highest_buy
		if anchor then
			local spread_mult = cfg.orderbook_spread_multiplier or 1.25
			local book_floor = math.max(hard_floor, math.floor(anchor / spread_mult))
			local book_cap = math.max(hard_floor, math.ceil(anchor * spread_mult))
			if side == "bid" or side == "buy" then
				if p > book_cap then p = book_cap end
			elseif side == "ask" or side == "sell" then
				if p < book_floor then p = book_floor end
			else
				if p < book_floor then p = book_floor end
				if p > book_cap then p = book_cap end
			end
		end
	end

	return math.max(hard_floor, p)
end

function XE.check_price_collar(_, item_name, unit_price, side)
	if XE.validate_order_price then
		return XE.validate_order_price(item_name, side or "buy", unit_price)
	end
	local hard_floor = XE.get_hard_price_floor(item_name)
	if not unit_price or unit_price < hard_floor then
		return false, string.format("Below Min Floor (%s)", XE.format_money(hard_floor))
	end
	return true
end

function XE.count_player_orders(player_name)
	local count = 0
	local ip = XE.get_known_ip(player_name)
	for _, ord in pairs(XE.state.orders_by_id) do
		if ord.qty > 0 then
			if ord.owner == player_name then
				count = count + 1
			elseif ip and ip ~= "" and XE.is_same_ip_alt(player_name, ord.owner, ord.owner_ip) then
				count = count + 1
			end
		end
	end
	return count
end

function XE.count_player_auctions(player_name)
	local count = 0
	local ip = XE.get_known_ip(player_name)
	for _, auc in pairs(XE.state.auctions) do
		if auc.seller == player_name then
			count = count + 1
		elseif ip and ip ~= "" and XE.is_same_ip_alt(player_name, auc.seller, auc.seller_ip) then
			count = count + 1
		end
	end
	return count
end
local core = core or minetest
local XE = rawget(_G, "xd_economy")

local function is_positive_int(v)
	return type(v) == "number"
		and v == v
		and v ~= math.huge
		and v >= 1
		and v == math.floor(v)
end

local function format_mult(n)
	if n >= 1 and n == math.floor(n) then
		return tostring(math.floor(n))
	end
	return (string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", ""))
end

local function ensure_book(item_name)
	if not XE.state.books[item_name] then
		XE.state.books[item_name] = {
			bids = {},
			asks = {},
			ref_price = nil,
			last_price = nil,
			trade_count = 0,
			volume_items = 0,
		}
	elseif XE.state.books[item_name].trade_count == nil then
		XE.state.books[item_name].trade_count = 0
	end
	return XE.state.books[item_name]
end

local function sort_bids(bids)
	table.sort(bids, function(id_a, id_b)
		local a = XE.state.orders_by_id[id_a]
		local b = XE.state.orders_by_id[id_b]
		if not a or not b then
			return (id_a or 0) < (id_b or 0)
		end
		if a.price ~= b.price then
			return a.price > b.price
		end
		return a.id < b.id
	end)
end

local function sort_asks(asks)
	table.sort(asks, function(id_a, id_b)
		local a = XE.state.orders_by_id[id_a]
		local b = XE.state.orders_by_id[id_b]
		if not a or not b then
			return (id_a or 0) < (id_b or 0)
		end
		if a.price ~= b.price then
			return a.price < b.price
		end
		return a.id < b.id
	end)
end

local function prune_book_list(list)
	local clean = {}
	for _, id in ipairs(list) do
		local ord = XE.state.orders_by_id[id]
		if ord and ord.qty > 0 then
			table.insert(clean, id)
		elseif ord then
			XE.state.orders_by_id[id] = nil
		end
	end
	return clean
end

local function update_reference_price(item_name, book, exec_price, qty)
	local hard_floor = XE.get_hard_price_floor(item_name)
	local clamped_exec = math.max(hard_floor, exec_price)
	book.last_price = clamped_exec
	book.trade_count = (book.trade_count or 0) + 1
	book.volume_items = (book.volume_items or 0) + qty
	if not book.ref_price or book.ref_price <= 0 then
		book.ref_price = clamped_exec
	else
		local inertia = XE.config.price_inertia_volume
		local max_step = XE.config.max_price_shift_per_trade
		local alpha = math.min(max_step, qty / (qty + inertia))
		book.ref_price = math.max(hard_floor, (book.ref_price * (1 - alpha)) + (clamped_exec * alpha))
	end
end

-- Pure RAM scan for best active Buy (highest bid) and Sell (lowest ask) unit prices.
-- Zero disk I/O and no table mutation so it is safe for frequent UI validation calls.
function XE.get_best_book_prices(item_name)
	local book = XE.state.books[item_name]
	if not book then
		return nil, nil
	end

	local highest_buy = nil
	if book.bids then
		for _, id in ipairs(book.bids) do
			local ord = XE.state.orders_by_id[id]
			if ord and ord.qty > 0 and is_positive_int(ord.price) then
				if not highest_buy or ord.price > highest_buy then
					highest_buy = ord.price
				end
			end
		end
	end

	local lowest_sell = nil
	if book.asks then
		for _, id in ipairs(book.asks) do
			local ord = XE.state.orders_by_id[id]
			if ord and ord.qty > 0 and is_positive_int(ord.price) then
				if not lowest_sell or ord.price < lowest_sell then
					lowest_sell = ord.price
				end
			end
		end
	end

	return highest_buy, lowest_sell
end

--- Hybrid VWAP + Order-Book Circuit-Breaker Validator (Zero Disk I/O)
-- @param item_name  string  Registered itemstring
-- @param side       string  "buy"/"bid" or "sell"/"ask"
-- @param unit_price number  Proposed integer unit price
-- @return boolean, string|nil  (true, nil) if valid; (false, block_reason) if blocked
function XE.validate_order_price(item_name, side, unit_price)
	if not is_positive_int(unit_price) then
		return false, "Price Must Be Int >= 1"
	end

	-- 0. HARD PRICE FLOOR (In-code minimum for rare/OP items)
	local hard_floor = XE.get_hard_price_floor and XE.get_hard_price_floor(item_name) or 1
	if unit_price < hard_floor then
		return false, string.format("Below Min Floor (%s)", XE.format_money(hard_floor))
	end

	local cfg = XE.config
	local book = XE.state.books[item_name]
	local trade_count = (book and book.trade_count) or 0
	local vwap = book and book.ref_price

	local min_trades = cfg.vwap_min_trades or 50
	local band_mult = cfg.price_band_multiplier or 2.0
	local patch_mult = cfg.patch_override_multiplier or 15.0
	local patch_active = cfg.patch_override_active == true
	local spread_mult = cfg.orderbook_spread_multiplier or 1.25

	-- 1. OUTER WALL: VWAP Circuit-Breaker (Dual-Layer Mode only: trade_count >= vwap_min_trades)
	if trade_count >= min_trades and type(vwap) == "number" and vwap > 0 then
		local active_mult = patch_active and patch_mult or band_mult
		local vwap_cap = math.max(hard_floor, math.ceil(vwap * active_mult))
		local vwap_floor = math.max(hard_floor, math.floor(vwap / active_mult))

		if unit_price > vwap_cap then
			return false, string.format("Price > %sx VWAP Cap", format_mult(active_mult))
		end
		if unit_price < vwap_floor then
			return false, string.format("Price < %sx VWAP Floor", format_mult(1 / active_mult))
		end
	end

	-- 2. INNER WALL: Order-Book Spread Limit (Active in both Price Discovery and Dual-Layer Modes)
	local highest_buy, lowest_sell = XE.get_best_book_prices(item_name)

	if side == "buy" or side == "bid" then
		local anchor = lowest_sell or highest_buy
		if anchor then
			local book_cap = math.max(hard_floor, math.ceil(anchor * spread_mult))
			if unit_price > book_cap then
				return false, string.format("Overbidding > %sx Book", format_mult(spread_mult))
			end
		end
	elseif side == "sell" or side == "ask" then
		local anchor = lowest_sell or highest_buy
		if anchor then
			local book_floor = math.max(hard_floor, math.floor(anchor / spread_mult))
			if unit_price < book_floor then
				return false, string.format("Underbidding < %sx Book", format_mult(1 / spread_mult))
			end
		end
	else
		return false, "Invalid Order Side"
	end

	return true, nil
end

function XE.settle_expired_orders()
	local now = os.time()
	local lifetime = XE.config.market_order_lifetime_seconds or 86400
	local expired_ids = {}

	for id, ord in pairs(XE.state.orders_by_id) do
		if ord and ord.qty > 0 then
			if not ord.expires_at then
				ord.expires_at = (ord.created_at or now) + lifetime
			end
			if ord.expires_at <= now then
				table.insert(expired_ids, id)
			end
		end
	end

	if #expired_ids == 0 then
		return false
	end

	local touched_books = {}
	for _, id in ipairs(expired_ids) do
		local ord = XE.state.orders_by_id[id]
		if ord and ord.qty > 0 then
			local rem_qty = ord.qty
			local price = ord.price
			local owner = ord.owner
			local side = ord.side
			local item_name = ord.item_name
			local label = XE.get_item_label(item_name)

			ord.qty = 0
			XE.state.orders_by_id[id] = nil
			touched_books[item_name] = true

			if side == "bid" then
				local refund = rem_qty * price
				XE.add_escrow_credits(owner, refund,
					string.format("Buy Order #%d expired (24h): +%s refunded to Escrow.", id, XE.format_money(refund)))
			else
				XE.grant_commodity_items(owner, item_name, rem_qty, true,
					string.format("Sell Order #%d expired (24h): %dx %s returned to Escrow.", id, rem_qty, label))
			end
		end
	end

	for item_name, _ in pairs(touched_books) do
		local book = XE.state.books[item_name]
		if book then
			book.bids = prune_book_list(book.bids)
			book.asks = prune_book_list(book.asks)
		end
	end

	XE.storage_mark_dirty()
	return true
end

function XE.apply_order_book_pressure()
	local threshold = XE.config.stacked_pressure_threshold
	local inertia = XE.config.price_inertia_volume
	local changed = false

	for item_name, book in pairs(XE.state.books) do
		if book.ref_price and book.ref_price > 0 then
			local hard_floor = XE.get_hard_price_floor(item_name)
			local min_p, max_p = XE.get_price_bounds(item_name)
			if min_p and max_p then
				local low_zone = min_p + math.max(1, math.floor((book.ref_price - min_p) * 0.25))
				local high_zone = max_p - math.max(1, math.floor((max_p - book.ref_price) * 0.25))

				local floor_ask_vol, floor_ask_orders, total_bid_vol = 0, 0, 0
				local ceil_bid_vol, ceil_bid_orders, total_ask_vol = 0, 0, 0

				for _, id in ipairs(book.asks or {}) do
					local ask = XE.state.orders_by_id[id]
					if ask and ask.qty > 0 then
						total_ask_vol = total_ask_vol + ask.qty
						if ask.price <= low_zone then
							floor_ask_vol = floor_ask_vol + ask.qty
							floor_ask_orders = floor_ask_orders + 1
						end
					end
				end

				for _, id in ipairs(book.bids or {}) do
					local bid = XE.state.orders_by_id[id]
					if bid and bid.qty > 0 then
						total_bid_vol = total_bid_vol + bid.qty
						if bid.price >= high_zone then
							ceil_bid_vol = ceil_bid_vol + bid.qty
							ceil_bid_orders = ceil_bid_orders + 1
						end
					end
				end

				if floor_ask_orders >= 3 and floor_ask_vol >= threshold and floor_ask_vol > (total_bid_vol * 2) then
					local drift = math.min(0.015, floor_ask_vol / (floor_ask_vol + inertia * 4))
					book.ref_price = math.max(hard_floor, (book.ref_price * (1 - drift)) + (min_p * drift))
					changed = true
				elseif ceil_bid_orders >= 3 and ceil_bid_vol >= threshold and ceil_bid_vol > (total_ask_vol * 2) then
					local drift = math.min(0.015, ceil_bid_vol / (ceil_bid_vol + inertia * 4))
					book.ref_price = math.max(hard_floor, (book.ref_price * (1 - drift)) + (max_p * drift))
					changed = true
				end
			end
		end
	end

	if changed then
		XE.storage_mark_dirty()
	end
end

function XE.get_player_held_map(player)
	local map = {}
	if not player then
		return map
	end
	local inv = player:get_inventory()
	local list = inv and inv:get_list("main") or {}
	for _, st in ipairs(list) do
		if not st:is_empty() and XE.is_fungible_commodity(st) then
			local n = st:get_name()
			map[n] = (map[n] or 0) + st:get_count()
		end
	end
	return map
end

function XE.count_fungible_in_inventory(player, item_name)
	if not player then
		return 0
	end
	local inv = player:get_inventory()
	local list = inv and inv:get_list("main") or {}
	local total = 0
	for _, st in ipairs(list) do
		if not st:is_empty() and st:get_name() == item_name and XE.is_fungible_commodity(st) then
			total = total + st:get_count()
		end
	end
	return total
end

function XE.remove_fungible_from_inventory(player, item_name, qty)
	if not player or qty < 1 then
		return false
	end
	local avail = XE.count_fungible_in_inventory(player, item_name)
	if avail < qty then
		return false
	end
	local inv = player:get_inventory()
	local list = inv:get_list("main")
	if not list then
		return false
	end
	local rem = qty
	for i, st in ipairs(list) do
		if rem <= 0 then
			break
		end
		if not st:is_empty() and st:get_name() == item_name and XE.is_fungible_commodity(st) then
			local take = math.min(rem, st:get_count())
			st:take_item(take)
			list[i] = st
			rem = rem - take
		end
	end
	if rem ~= 0 then
		return false
	end
	inv:set_list("main", list)
	return true
end

function XE.grant_commodity_items(player_name, item_name, qty, send_to_escrow_only, log_msg)
	local def = core.registered_items[item_name]
	local max_stack = math.max(1, (def and def.stack_max) or 99)
	local rem = qty
	local logged = false
	while rem > 0 do
		local chunk = math.min(rem, max_stack)
		local st = ItemStack(item_name)
		st:set_count(chunk)
		if send_to_escrow_only then
			XE.add_escrow_item(player_name, st:to_string(), (not logged) and log_msg or nil)
			logged = true
		else
			XE.deliver_stack(player_name, st)
		end
		rem = rem - chunk
	end
	if not send_to_escrow_only and log_msg then
		XE.notify_player(player_name, log_msg)
	end
end

local function compute_seller_payout(gross_credits)
	local tax = math.floor(gross_credits * XE.config.exchange_tax_rate)
	if gross_credits >= 20 and tax < 1 and XE.config.exchange_tax_rate > 0 then
		tax = 1
	end
	XE.record_burn(tax)
	return math.max(0, gross_credits - tax), tax
end

function XE.sweep_crossing_orders(item_name)
	local book = XE.state.books[item_name]
	if not book then return false end
	book.bids = prune_book_list(book.bids)
	book.asks = prune_book_list(book.asks)
	sort_bids(book.bids)
	sort_asks(book.asks)

	local matched_any = false
	local label = XE.get_item_label(item_name)

	local bi = 1
	while bi <= #book.bids do
		local bid = XE.state.orders_by_id[book.bids[bi]]
		if not bid or bid.qty <= 0 then
			table.remove(book.bids, bi)
		else
			local progressed = false
			local ai = 1
			while ai <= #book.asks and bid.qty > 0 do
				local ask = XE.state.orders_by_id[book.asks[ai]]
				if not ask or ask.qty <= 0 then
					table.remove(book.asks, ai)
				elseif bid.price < ask.price then
					break
				elseif XE.is_same_ip_alt(bid.owner, ask.owner, ask.owner_ip) then
					ai = ai + 1
				else
					local take = math.min(bid.qty, ask.qty)
					local exec_price = (bid.id < ask.id) and bid.price or ask.price
					local gross = take * exec_price
					local net, tax = compute_seller_payout(gross)

					bid.qty = bid.qty - take
					ask.qty = ask.qty - take
					matched_any = true
					progressed = true

					local refund = (bid.price - exec_price) * take
					if refund > 0 then
						XE.add_escrow_credits(bid.owner, refund)
					end

					XE.grant_commodity_items(bid.owner, item_name, take, true,
						string.format("Order matched: %dx %s @ %s sent to Escrow.", take, label, XE.format_money(exec_price)))
					XE.add_escrow_credits(ask.owner, net,
						string.format("Sell Order matched: %dx %s @ %s (+%s to Escrow, %s tax).",
							take, label, XE.format_money(exec_price), XE.format_money(net), XE.format_money(tax)))

					XE.record_transaction(bid.owner, "BUY", label, take, gross)
					XE.record_transaction(ask.owner, "SELL", label, take, net)

					XE.record_volume(bid.owner, gross)
					if ask.owner ~= bid.owner then
						XE.record_volume(ask.owner, gross)
					end
					update_reference_price(item_name, book, exec_price, take)

					if ask.qty <= 0 then
						XE.state.orders_by_id[ask.id] = nil
						table.remove(book.asks, ai)
					else
						ai = ai + 1
					end
				end
			end

			if bid.qty <= 0 then
				XE.state.orders_by_id[bid.id] = nil
				table.remove(book.bids, bi)
			elseif not progressed then
				local top_ask = book.asks[1] and XE.state.orders_by_id[book.asks[1]]
				if not top_ask or bid.price < top_ask.price then
					break
				end
				bi = bi + 1
			end
		end
	end

	if matched_any then
		XE.storage_mark_dirty()
	end
	return matched_any
end

function XE.sweep_all_books()
	XE.settle_expired_orders()
	for item_name, _ in pairs(XE.state.books) do
		XE.sweep_crossing_orders(item_name)
	end
end

function XE.get_aggregated_book(item_name, max_levels)
	max_levels = max_levels or 6
	local book = XE.state.books[item_name]
	if not book then
		return {
			bids = {},
			asks = {},
			best_bid = nil,
			best_ask = nil,
			ref_price = nil,
			last_price = nil,
			trade_count = 0,
			volume_items = 0,
		}
	end
	XE.sweep_crossing_orders(item_name)
	book.bids = prune_book_list(book.bids)
	book.asks = prune_book_list(book.asks)
	sort_bids(book.bids)
	sort_asks(book.asks)

	local function aggregate(id_list)
		local levels = {}
		local index_by_price = {}
		for _, id in ipairs(id_list) do
			local ord = XE.state.orders_by_id[id]
			if ord and ord.qty > 0 then
				local idx = index_by_price[ord.price]
				if not idx then
					if #levels >= max_levels then
						break
					end
					table.insert(levels, { price = ord.price, qty = ord.qty, orders = 1 })
					index_by_price[ord.price] = #levels
				else
					levels[idx].qty = levels[idx].qty + ord.qty
					levels[idx].orders = levels[idx].orders + 1
				end
			end
		end
		return levels
	end

	local agg_bids = aggregate(book.bids)
	local agg_asks = aggregate(book.asks)
	return {
		bids = agg_bids,
		asks = agg_asks,
		best_bid = agg_bids[1] and agg_bids[1].price or nil,
		best_ask = agg_asks[1] and agg_asks[1].price or nil,
		ref_price = book.ref_price,
		last_price = book.last_price,
		trade_count = book.trade_count or 0,
		volume_items = book.volume_items or 0,
	}
end

function XE.instant_buy(player_name, item_name, raw_qty)
	XE.settle_expired_orders()
	local max_q = XE.get_max_tx_qty(item_name)
	local qty = XE.parse_pos_int(raw_qty, max_q)
	if not qty then
		return false, "Max " .. max_q .. " Items (32 Stacks)"
	end
	local ok, err = XE.check_player_eligible(player_name)
	if not ok then return false, err end
	ok, err = XE.can_trade_on_order_book(item_name)
	if not ok then return false, err end

	local book = XE.state.books[item_name]
	if not book or #book.asks == 0 then
		return false, "No Sell Orders Available"
	end

	book.asks = prune_book_list(book.asks)
	sort_asks(book.asks)

	local needed = qty
	local total_cost = 0
	local fillable = 0
	local blocked_alt = false
	for _, id in ipairs(book.asks) do
		if needed <= 0 then break end
		local ask = XE.state.orders_by_id[id]
		if ask and ask.qty > 0 then
			if XE.is_same_ip_alt(player_name, ask.owner, ask.owner_ip) then
				blocked_alt = true
			else
				local take = math.min(needed, ask.qty)
				total_cost = total_cost + (take * ask.price)
				fillable = fillable + take
				needed = needed - take
			end
		end
	end

	if fillable == 0 then
		if blocked_alt then
			return false, "Same-IP Alt Account Trade Blocked"
		end
		return false, "No Sell Orders Available"
	end

	ok, err = XE.check_daily_volume(player_name, total_cost)
	if not ok then return false, err end

	local bal = XE.get_balance(player_name)
	if bal < total_cost then
		return false, string.format("Insufficient Funds (Need %s, Have %s)",
			XE.format_money(total_cost), XE.format_money(bal))
	end

	if not XE.try_spend(player_name, total_cost) then
		return false, "Insufficient Funds"
	end

	local rem = fillable
	local label = XE.get_item_label(item_name)
	for _, id in ipairs(book.asks) do
		if rem <= 0 then break end
		local ask = XE.state.orders_by_id[id]
		if ask and ask.qty > 0 and not XE.is_same_ip_alt(player_name, ask.owner, ask.owner_ip) then
			local take = math.min(rem, ask.qty)
			local gross = take * ask.price
			local net, tax = compute_seller_payout(gross)
			ask.qty = ask.qty - take
			rem = rem - take

			XE.add_escrow_credits(ask.owner, net,
				string.format("Sell Order filled: %dx %s @ %s (+%s to Escrow, %s tax).",
					take, label, XE.format_money(ask.price), XE.format_money(net), XE.format_money(tax)))
			XE.record_transaction(ask.owner, "SELL", label, take, net)
			if ask.owner ~= player_name then
				XE.record_volume(ask.owner, gross)
			end
			update_reference_price(item_name, book, ask.price, take)
		end
	end

	book.asks = prune_book_list(book.asks)
	XE.record_volume(player_name, total_cost)
	XE.record_transaction(player_name, "INSTA-BUY", label, fillable, total_cost)
	XE.grant_commodity_items(player_name, item_name, fillable, false)
	XE.storage_mark_dirty()

	return true, string.format("Bought %dx %s for %s", fillable, label, XE.format_money(total_cost))
end

function XE.instant_sell(player_name, item_name, raw_qty)
	XE.settle_expired_orders()
	local max_q = XE.get_max_tx_qty(item_name)
	local qty = XE.parse_pos_int(raw_qty, max_q)
	if not qty then
		return false, "Max " .. max_q .. " Items (32 Stacks)"
	end
	local player = core.get_player_by_name(player_name)
	if not player then
		return false, "Player Offline"
	end
	local ok, err = XE.check_player_eligible(player_name)
	if not ok then return false, err end
	ok, err = XE.can_trade_on_order_book(item_name)
	if not ok then return false, err end

	local held_qty = XE.count_fungible_in_inventory(player, item_name)
	if held_qty <= 0 then
		return false, "No Clean Stacks in Inventory"
	end
	qty = math.min(qty, held_qty)

	local book = XE.state.books[item_name]
	if not book or #book.bids == 0 then
		return false, "No Buy Orders Available"
	end

	book.bids = prune_book_list(book.bids)
	sort_bids(book.bids)

	local needed = qty
	local fillable = 0
	local gross_total = 0
	local blocked_alt = false
	for _, id in ipairs(book.bids) do
		if needed <= 0 then break end
		local bid = XE.state.orders_by_id[id]
		if bid and bid.qty > 0 then
			if XE.is_same_ip_alt(player_name, bid.owner, bid.owner_ip) then
				blocked_alt = true
			else
				local take = math.min(needed, bid.qty)
				gross_total = gross_total + (take * bid.price)
				fillable = fillable + take
				needed = needed - take
			end
		end
	end

	if fillable == 0 then
		if blocked_alt then
			return false, "Same-IP Alt Account Trade Blocked"
		end
		return false, "No Buy Orders Available"
	end

	ok, err = XE.check_daily_volume(player_name, gross_total)
	if not ok then return false, err end

	if not XE.remove_fungible_from_inventory(player, item_name, fillable) then
		return false, "Not Enough Items in Inventory"
	end

	local rem = fillable
	local net_total = 0
	local label = XE.get_item_label(item_name)

	for _, id in ipairs(book.bids) do
		if rem <= 0 then break end
		local bid = XE.state.orders_by_id[id]
		if bid and bid.qty > 0 and not XE.is_same_ip_alt(player_name, bid.owner, bid.owner_ip) then
			local take = math.min(rem, bid.qty)
			local gross = take * bid.price
			local net, _ = compute_seller_payout(gross)
			net_total = net_total + net
			bid.qty = bid.qty - take
			rem = rem - take

			XE.grant_commodity_items(bid.owner, item_name, take, true,
				string.format("Buy Order filled: %dx %s @ %s sent to Escrow.", take, label, XE.format_money(bid.price)))
			XE.record_transaction(bid.owner, "BUY", label, take, gross)
			if bid.owner ~= player_name then
				XE.record_volume(bid.owner, gross)
			end
			update_reference_price(item_name, book, bid.price, take)
		end
	end

	book.bids = prune_book_list(book.bids)
	XE.add_balance(player_name, net_total)
	XE.record_volume(player_name, gross_total)
	XE.record_transaction(player_name, "INSTA-SELL", label, fillable, net_total)
	XE.storage_mark_dirty()

	return true, string.format("Sold %dx %s for +%s", fillable, label, XE.format_money(net_total))
end

function XE.place_buy_order(player_name, item_name, raw_qty, raw_price)
	XE.settle_expired_orders()
	local max_q = XE.get_max_tx_qty(item_name)
	local qty = XE.parse_pos_int(raw_qty, max_q)
	if not qty then
		return false, "Max " .. max_q .. " Items (32 Stacks)"
	end
	local unit_price = XE.parse_pos_int(raw_price, 100000000)
	if not unit_price then
		return false, "Invalid Unit Price"
	end

	local ok, err = XE.check_player_eligible(player_name)
	if not ok then return false, err end
	ok, err = XE.can_trade_on_order_book(item_name)
	if not ok then return false, err end
	ok, err = XE.validate_order_price(item_name, "buy", unit_price)
	if not ok then return false, err end

	if XE.count_player_orders(player_name) >= XE.config.max_orders_per_player then
		return false, "Max Active Orders Reached (" .. XE.config.max_orders_per_player .. ")"
	end

	local max_escrow = qty * unit_price
	ok, err = XE.check_daily_volume(player_name, max_escrow)
	if not ok then return false, err end

	local bal = XE.get_balance(player_name)
	if bal < max_escrow then
		return false, string.format("Insufficient Funds (Need %s, Have %s)",
			XE.format_money(max_escrow), XE.format_money(bal))
	end

	if not XE.try_spend(player_name, max_escrow) then
		return false, "Insufficient Funds"
	end

	XE.ensure_item_indexed(item_name)
	local book = ensure_book(item_name)
	book.asks = prune_book_list(book.asks)
	sort_asks(book.asks)

	local rem = qty
	local spent = 0
	local filled = 0
	local label = XE.get_item_label(item_name)

	for _, id in ipairs(book.asks) do
		if rem <= 0 then break end
		local ask = XE.state.orders_by_id[id]
		if ask and ask.qty > 0 then
			if ask.price > unit_price then
				break
			end
			if not XE.is_same_ip_alt(player_name, ask.owner, ask.owner_ip) then
				local take = math.min(rem, ask.qty)
				local gross = take * ask.price
				local net, tax = compute_seller_payout(gross)
				ask.qty = ask.qty - take
				rem = rem - take
				filled = filled + take
				spent = spent + gross

				XE.add_escrow_credits(ask.owner, net,
					string.format("Sell Order matched: %dx %s @ %s (+%s to Escrow, %s tax).",
						take, label, XE.format_money(ask.price), XE.format_money(net), XE.format_money(tax)))
				XE.record_transaction(ask.owner, "SELL", label, take, net)
				if ask.owner ~= player_name then
					XE.record_volume(ask.owner, gross)
				end
				update_reference_price(item_name, book, ask.price, take)
			end
		end
	end

	book.asks = prune_book_list(book.asks)

	local expected_for_filled = filled * unit_price
	local improvement_refund = expected_for_filled - spent
	if improvement_refund > 0 then
		XE.add_balance(player_name, improvement_refund)
	end
	if filled > 0 then
		XE.record_volume(player_name, spent)
		XE.record_transaction(player_name, "BUY", label, filled, spent)
		XE.grant_commodity_items(player_name, item_name, filled, false)
	end

	if rem > 0 then
		local now = os.time()
		local id = XE.state.next_order_id
		XE.state.next_order_id = id + 1
		XE.state.orders_by_id[id] = {
			id = id,
			side = "bid",
			owner = player_name,
			owner_ip = XE.get_known_ip(player_name),
			item_name = item_name,
			price = unit_price,
			qty = rem,
			initial_qty = qty,
			created_at = now,
			expires_at = now + (XE.config.market_order_lifetime_seconds or 86400),
		}
		table.insert(book.bids, id)
		sort_bids(book.bids)
	end

	XE.storage_mark_dirty()
	return true, "Buy Order Submitted"
end

function XE.place_sell_offer(player_name, item_name, raw_qty, raw_price)
	XE.settle_expired_orders()
	local max_q = XE.get_max_tx_qty(item_name)
	local qty = XE.parse_pos_int(raw_qty, max_q)
	if not qty then
		return false, "Max " .. max_q .. " Items (32 Stacks)"
	end
	local unit_price = XE.parse_pos_int(raw_price, 100000000)
	if not unit_price then
		return false, "Invalid Unit Price"
	end

	local player = core.get_player_by_name(player_name)
	if not player then
		return false, "Player Offline"
	end
	local ok, err = XE.check_player_eligible(player_name)
	if not ok then return false, err end
	ok, err = XE.can_trade_on_order_book(item_name)
	if not ok then return false, err end
	ok, err = XE.validate_order_price(item_name, "sell", unit_price)
	if not ok then return false, err end

	if XE.count_player_orders(player_name) >= XE.config.max_orders_per_player then
		return false, "Max Active Orders Reached (" .. XE.config.max_orders_per_player .. ")"
	end

	ok, err = XE.check_daily_volume(player_name, qty * unit_price)
	if not ok then return false, err end

	local avail = XE.count_fungible_in_inventory(player, item_name)
	if avail < qty then
		return false, string.format("Not Enough Items (Have %dx, Need %dx)", avail, qty)
	end

	if not XE.remove_fungible_from_inventory(player, item_name, qty) then
		return false, "Not Enough Items in Inventory"
	end

	XE.ensure_item_indexed(item_name)
	local book = ensure_book(item_name)
	book.bids = prune_book_list(book.bids)
	sort_bids(book.bids)

	local rem = qty
	local filled = 0
	local net_earned = 0
	local gross_earned = 0
	local label = XE.get_item_label(item_name)

	for _, id in ipairs(book.bids) do
		if rem <= 0 then break end
		local bid = XE.state.orders_by_id[id]
		if bid and bid.qty > 0 then
			if bid.price < unit_price then
				break
			end
			if not XE.is_same_ip_alt(player_name, bid.owner, bid.owner_ip) then
				local take = math.min(rem, bid.qty)
				local gross = take * bid.price
				local net, _ = compute_seller_payout(gross)
				bid.qty = bid.qty - take
				rem = rem - take
				filled = filled + take
				gross_earned = gross_earned + gross
				net_earned = net_earned + net

				XE.grant_commodity_items(bid.owner, item_name, take, true,
					string.format("Buy Order matched: %dx %s @ %s sent to Escrow.", take, label, XE.format_money(bid.price)))
				XE.record_transaction(bid.owner, "BUY", label, take, gross)
				if bid.owner ~= player_name then
					XE.record_volume(bid.owner, gross)
				end
				update_reference_price(item_name, book, bid.price, take)
			end
		end
	end

	book.bids = prune_book_list(book.bids)
	if filled > 0 then
		XE.add_balance(player_name, net_earned)
		XE.record_volume(player_name, gross_earned)
		XE.record_transaction(player_name, "SELL", label, filled, net_earned)
	end

	if rem > 0 then
		local now = os.time()
		local id = XE.state.next_order_id
		XE.state.next_order_id = id + 1
		XE.state.orders_by_id[id] = {
			id = id,
			side = "ask",
			owner = player_name,
			owner_ip = XE.get_known_ip(player_name),
			item_name = item_name,
			price = unit_price,
			qty = rem,
			initial_qty = qty,
			created_at = now,
			expires_at = now + (XE.config.market_order_lifetime_seconds or 86400),
		}
		table.insert(book.asks, id)
		sort_asks(book.asks)
	end

	XE.storage_mark_dirty()
	return true, "Sell Order Submitted"
end

function XE.build_spread_plan(player_name, item_name, side, raw_qty)
	local max_q = XE.get_max_tx_qty(item_name)
	local qty = XE.parse_pos_int(raw_qty, max_q)
	if not qty then
		return nil, "Max " .. max_q .. " Items (32 Stacks)"
	end

	local free_slots = math.max(0, XE.config.max_orders_per_player - XE.count_player_orders(player_name))
	local num_tiers = math.min(4, qty, math.max(1, free_slots))

	local agg = XE.get_aggregated_book(item_name, 1)
	local hard_floor = XE.get_hard_price_floor(item_name)
	local _, _, ref = XE.get_price_bounds(item_name)
	local ref_round = ref and math.max(hard_floor, math.floor(ref + 0.5)) or nil
	local default_open = math.max(hard_floor, 5)

	local anchor
	if side == "bid" then
		anchor = agg.best_bid or ref_round or agg.best_ask or default_open
	else
		anchor = agg.best_ask or ref_round or agg.best_bid or default_open
	end
	anchor = math.max(hard_floor, anchor)

	local step = math.max(1, math.floor(anchor * 0.05))
	local offsets = (side == "bid") and { 1, 0, -1, -2 } or { -1, 0, 1, 2 }
	if num_tiers == 1 then
		offsets = { 0 }
	elseif num_tiers == 2 then
		offsets = (side == "bid") and { 1, 0 } or { -1, 0 }
	elseif num_tiers == 3 then
		offsets = (side == "bid") and { 1, 0, -1 } or { -1, 0, 1 }
	end

	local base_q = math.floor(qty / num_tiers)
	local rem_q = qty % num_tiers

	local tiers = {}
	local merged_idx = {}
	local total_value = 0

	for i = 1, num_tiers do
		local q_i = base_q + ((i <= rem_q) and 1 or 0)
		if q_i > 0 then
			local raw_p = math.max(hard_floor, anchor + (offsets[i] * step))
			local p_i = XE.clamp_to_price_bounds(item_name, raw_p)
			local existing = merged_idx[p_i]
			if existing then
				tiers[existing].qty = tiers[existing].qty + q_i
			else
				table.insert(tiers, { qty = q_i, price = p_i })
				merged_idx[p_i] = #tiers
			end
			total_value = total_value + (q_i * p_i)
		end
	end

	return {
		tiers = tiers,
		total_qty = qty,
		total_value = total_value,
		free_slots = free_slots,
	}
end

function XE.execute_spread_orders(player_name, item_name, side, raw_qty)
	local ok, err = XE.check_player_eligible(player_name)
	if not ok then return false, err end
	ok, err = XE.can_trade_on_order_book(item_name)
	if not ok then return false, err end

	local plan, perr = XE.build_spread_plan(player_name, item_name, side, raw_qty)
	if not plan then
		return false, perr
	end

	if plan.free_slots < #plan.tiers then
		return false, string.format("Need %d Free Order Slots (Have %d)", #plan.tiers, plan.free_slots)
	end

	ok, err = XE.check_daily_volume(player_name, plan.total_value)
	if not ok then return false, err end

	if side == "bid" then
		local bal = XE.get_balance(player_name)
		if bal < plan.total_value then
			return false, string.format("Insufficient Funds (Need %s, Have %s)",
				XE.format_money(plan.total_value), XE.format_money(bal))
		end
		for _, t in ipairs(plan.tiers) do
			local tok, terr = XE.place_buy_order(player_name, item_name, t.qty, t.price)
			if not tok then
				return false, terr
			end
		end
		return true, "Spread Buy Orders Placed (" .. #plan.tiers .. " Orders)"
	else
		local player = core.get_player_by_name(player_name)
		local held = XE.count_fungible_in_inventory(player, item_name)
		if held < plan.total_qty then
			return false, string.format("Not Enough Items (Have %dx, Need %dx)", held, plan.total_qty)
		end
		for _, t in ipairs(plan.tiers) do
			local tok, terr = XE.place_sell_offer(player_name, item_name, t.qty, t.price)
			if not tok then
				return false, terr
			end
		end
		return true, "Spread Sell Orders Placed (" .. #plan.tiers .. " Orders)"
	end
end

function XE.cancel_order(player_name, order_id)
	local oid = tonumber(order_id)
	local ord = oid and XE.state.orders_by_id[oid]
	if not ord or ord.qty <= 0 then
		return false, "Order No Longer Active"
	end
	if ord.owner ~= player_name and not XE.is_admin(player_name) then
		return false, "Not Your Order"
	end

	local qty = ord.qty
	local price = ord.price
	local side = ord.side
	local owner = ord.owner
	local item_name = ord.item_name

	ord.qty = 0
	XE.state.orders_by_id[oid] = nil

	local book = XE.state.books[item_name]
	if book then
		book.bids = prune_book_list(book.bids)
		book.asks = prune_book_list(book.asks)
	end

	if side == "bid" then
		XE.add_balance(owner, qty * price)
	else
		XE.grant_commodity_items(owner, item_name, qty, false)
	end

	XE.storage_mark_dirty()
	return true, "Order Cancelled"
end

function XE.preview_instant_buy(player_name, item_name, raw_qty)
	XE.settle_expired_orders()
	local max_q = XE.get_max_tx_qty(item_name)
	local qty = XE.parse_pos_int(raw_qty, max_q)
	if not qty then
		return { fillable = 0, total_cost = 0, reason = "Max " .. max_q .. " Items (32 Stacks)" }
	end
	local book = XE.state.books[item_name]
	if not book or #(book.asks or {}) == 0 then
		return { fillable = 0, total_cost = 0, reason = "No Sell Orders Available" }
	end
	book.asks = prune_book_list(book.asks)
	sort_asks(book.asks)

	local needed = qty
	local total_cost = 0
	local fillable = 0
	local blocked_alt = false
	for _, id in ipairs(book.asks) do
		if needed <= 0 then break end
		local ask = XE.state.orders_by_id[id]
		if ask and ask.qty > 0 then
			if XE.is_same_ip_alt(player_name, ask.owner, ask.owner_ip) then
				blocked_alt = true
			else
				local take = math.min(needed, ask.qty)
				total_cost = total_cost + (take * ask.price)
				fillable = fillable + take
				needed = needed - take
			end
		end
	end
	if fillable == 0 then
		if blocked_alt then
			return { fillable = 0, total_cost = 0, reason = "Same-IP Alt Account Trade Blocked" }
		end
		return { fillable = 0, total_cost = 0, reason = "No Sell Orders Available" }
	end
	return { fillable = fillable, total_cost = total_cost }
end

function XE.preview_instant_sell(player_name, item_name, raw_qty)
	XE.settle_expired_orders()
	local max_q = XE.get_max_tx_qty(item_name)
	local qty = XE.parse_pos_int(raw_qty, max_q)
	if not qty then
		return { fillable = 0, gross = 0, net = 0, tax = 0, reason = "Max " .. max_q .. " Items (32 Stacks)" }
	end
	local player = core.get_player_by_name(player_name)
	local held_qty = XE.count_fungible_in_inventory(player, item_name)
	if held_qty <= 0 then
		return { fillable = 0, gross = 0, net = 0, tax = 0, reason = "No Clean Stacks in Inventory" }
	end
	local book = XE.state.books[item_name]
	if not book or #(book.bids or {}) == 0 then
		return { fillable = 0, gross = 0, net = 0, tax = 0, reason = "No Buy Orders Available" }
	end
	book.bids = prune_book_list(book.bids)
	sort_bids(book.bids)

	local needed = math.min(qty, held_qty)
	local fillable = 0
	local gross = 0
	local blocked_alt = false
	for _, id in ipairs(book.bids) do
		if needed <= 0 then break end
		local bid = XE.state.orders_by_id[id]
		if bid and bid.qty > 0 then
			if XE.is_same_ip_alt(player_name, bid.owner, bid.owner_ip) then
				blocked_alt = true
			else
				local take = math.min(needed, bid.qty)
				gross = gross + (take * bid.price)
				fillable = fillable + take
				needed = needed - take
			end
		end
	end
	if fillable == 0 then
		if blocked_alt then
			return { fillable = 0, gross = 0, net = 0, tax = 0, reason = "Same-IP Alt Account Trade Blocked" }
		end
		return { fillable = 0, gross = 0, net = 0, tax = 0, reason = "No Buy Orders Available" }
	end
	local tax = math.floor(gross * XE.config.exchange_tax_rate)
	if gross >= 20 and tax < 1 and XE.config.exchange_tax_rate > 0 then
		tax = 1
	end
	return { fillable = fillable, gross = gross, net = math.max(0, gross - tax), tax = tax }
end
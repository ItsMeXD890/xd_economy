local core = core or minetest
local XE = rawget(_G, "xd_economy")

XE.DURATION_PRESETS = {
	{ label = "1 Hour",   seconds = 3600 },
	{ label = "6 Hours",  seconds = 21600 },
	{ label = "24 Hours", seconds = 86400 },
	{ label = "48 Hours", seconds = 172800 },
}

local ANTI_SNIPE_WINDOW = 120

function XE.describe_unique_stack(stack)
	if not stack or stack:is_empty() then
		return "Empty", ""
	end
	local meta = stack:get_meta()
	local custom_desc = meta:get_string("description")
	local base_label = XE.get_item_label(stack:get_name())
	local title = base_label
	local details = {}

	if custom_desc ~= "" then
		local clean = XE.clean_display_text(custom_desc)
		local lines = {}
		for line in clean:gmatch("[^\n]+") do
			table.insert(lines, line)
		end
		if lines[1] then
			title = lines[1]
		end
		for i = 2, math.min(#lines, 6) do
			table.insert(details, lines[i])
		end
	end

	local wear = stack:get_wear()
	if wear > 0 then
		local durability_pct = math.max(0, math.floor((1 - (wear / 65535)) * 100 + 0.5))
		table.insert(details, "Durability: " .. durability_pct .. "%")
	elseif (stack:get_stack_max() or 1) <= 1 then
		table.insert(details, "Mint (100%)")
	end

	local meta_tbl = meta:to_table()
	if meta_tbl and meta_tbl.fields then
		for k, v in pairs(meta_tbl.fields) do
			if k ~= "description" and tostring(v) ~= "" and #tostring(v) <= 48 then
				table.insert(details, k .. ": " .. tostring(v))
			end
		end
	end

	if stack:get_count() > 1 then
		title = stack:get_count() .. "x " .. title
	end

	return title, table.concat(details, " | ")
end

local function compute_auction_tax(sale_price)
	local rate = XE.config.auction_base_tax_rate
	if sale_price >= XE.config.luxury_tax_threshold then
		rate = XE.config.auction_luxury_tax_rate
	end
	local tax = math.floor(sale_price * rate)
	if sale_price >= 25 and tax < 1 and rate > 0 then
		tax = 1
	end
	return tax
end

function XE.compute_listing_fee(price)
	local p = tonumber(price) or 0
	if XE.config.listing_fee_rate <= 0 then
		return 0
	end
	return math.max(1, math.floor(p * XE.config.listing_fee_rate))
end

function XE.get_auction_stack_floor(stack)
	if not stack or stack:is_empty() then
		return 5
	end
	local unit_floor = XE.get_hard_price_floor(stack:get_name())
	return math.max(5, unit_floor * math.max(1, stack:get_count()))
end

function XE.create_auction_listing(player_name, mode, raw_price, duration_index, expected_itemstring)
	local price = XE.parse_pos_int(raw_price, 500000000)
	if not price or price < 5 then
		return false, "Min Price is 5"
	end
	if mode ~= "buyout" and mode ~= "bid" then
		return false, "Invalid Mode"
	end

	local player = core.get_player_by_name(player_name)
	if not player then
		return false, "Player Offline"
	end
	local ok, err = XE.check_player_eligible(player_name)
	if not ok then return false, err end

	if XE.count_player_auctions(player_name) >= XE.config.max_auctions_per_player then
		return false, "Max Active Auctions Reached"
	end

	local wielded = player:get_wielded_item()
	if wielded:is_empty() then
		return false, "Hold Item in Active Hand"
	end
	local actual_itemstr = wielded:to_string()
	if expected_itemstring and expected_itemstring ~= "" and actual_itemstr ~= expected_itemstring then
		return false, "Held Item Changed — Reopen Wizard"
	end

	ok, err = XE.can_list_on_showcase(wielded)
	if not ok then
		return false, err
	end

	local min_floor = XE.get_auction_stack_floor(wielded)
	if price < min_floor then
		return false, "Price Floor: Min " .. XE.format_money(min_floor)
	end

	ok, err = XE.check_daily_volume(player_name, price)
	if not ok then return false, err end

	local fee = XE.compute_listing_fee(price)
	local bal = XE.get_balance(player_name)
	if fee > 0 and bal < fee then
		return false, string.format("Insufficient Funds for Fee (Need %s, Have %s)",
			XE.format_money(fee), XE.format_money(bal))
	end
	if fee > 0 and not XE.try_spend(player_name, fee) then
		return false, "Insufficient Funds for Fee"
	end

	local title, details = XE.describe_unique_stack(wielded)
	local item_name = wielded:get_name()
	local cat = XE.classify_unique_stack(wielded)

	player:set_wielded_item(ItemStack(""))
	if not player:get_wielded_item():is_empty() then
		if fee > 0 then
			XE.add_balance(player_name, fee)
		end
		return false, "Could Not Remove Held Item"
	end

	if fee > 0 then
		XE.record_burn(fee)
	end

	local preset = XE.DURATION_PRESETS[tonumber(duration_index) or 3] or XE.DURATION_PRESETS[3]
	local id = XE.state.next_auction_id
	XE.state.next_auction_id = id + 1
	local now = os.time()

	XE.state.auctions[id] = {
		id = id,
		seller = player_name,
		seller_ip = XE.get_known_ip(player_name),
		itemstring = actual_itemstr,
		item_name = item_name,
		category = cat,
		title = title,
		details = details,
		mode = mode,
		price = price,
		current_bid = nil,
		high_bidder = nil,
		bid_count = 0,
		created_at = now,
		expires_at = now + preset.seconds,
	}

	XE.storage_mark_dirty()
	return true, "Auction Listed"
end

function XE.buyout_listing(player_name, auction_id)
	local aid = tonumber(auction_id)
	local auc = aid and XE.state.auctions[aid]
	if not auc then
		return false, "Listing No Longer Available"
	end
	if auc.expires_at <= os.time() then
		XE.settle_expired_auctions()
		return false, "Listing Expired"
	end
	if auc.mode ~= "buyout" then
		return false, "Place a Bid Instead"
	end
	if XE.is_same_ip_alt(player_name, auc.seller, auc.seller_ip) then
		return false, "Same-IP Alt Account Trade Blocked"
	end

	local ok, err = XE.check_player_eligible(player_name)
	if not ok then return false, err end
	ok, err = XE.check_daily_volume(player_name, auc.price)
	if not ok then return false, err end

	local bal = XE.get_balance(player_name)
	if bal < auc.price then
		return false, string.format("Insufficient Funds (Need %s, Have %s)",
			XE.format_money(auc.price), XE.format_money(bal))
	end
	if not XE.try_spend(player_name, auc.price) then
		return false, "Insufficient Funds"
	end

	XE.state.auctions[aid] = nil

	local tax = compute_auction_tax(auc.price)
	XE.record_burn(tax)
	local net = math.max(0, auc.price - tax)

	XE.add_escrow_credits(auc.seller, net,
		string.format("Auction SOLD: '%s' bought by %s for %s (+%s to Escrow).",
			auc.title, player_name, XE.format_money(auc.price), XE.format_money(net)))

	XE.deliver_stack(player_name, ItemStack(auc.itemstring))
	XE.record_transaction(player_name, "AUC-BUY", auc.title, 1, auc.price)
	XE.record_transaction(auc.seller, "AUC-SELL", auc.title, 1, net)
	XE.record_volume(player_name, auc.price)
	if auc.seller ~= player_name then
		XE.record_volume(auc.seller, auc.price)
	end
	XE.storage_mark_dirty()

	return true, "Purchased " .. auc.title
end

function XE.get_min_next_bid(auc)
	if not auc.current_bid then
		return auc.price
	end
	local inc = math.max(XE.config.min_bid_increment_flat,
		math.ceil(auc.current_bid * XE.config.min_bid_increment_rate))
	return auc.current_bid + inc
end

function XE.place_bid(player_name, auction_id, raw_bid)
	local aid = tonumber(auction_id)
	local auc = aid and XE.state.auctions[aid]
	if not auc then
		return false, "Auction No Longer Exists"
	end
	local now = os.time()
	if auc.expires_at <= now then
		XE.settle_expired_auctions()
		return false, "Auction Ended"
	end
	if auc.mode ~= "bid" then
		return false, "Fixed Buyout Only"
	end
	if auc.seller == player_name then
		return false, "Cannot Bid on Your Own Auction"
	end
	if XE.is_same_ip_alt(player_name, auc.seller, auc.seller_ip)
		or (auc.high_bidder and XE.is_same_ip_alt(player_name, auc.high_bidder)) then
		return false, "Same-IP Alt Account Bid Blocked"
	end

	local bid_amount = XE.parse_pos_int(raw_bid, 500000000)
	local min_bid = XE.get_min_next_bid(auc)
	if not bid_amount or bid_amount < min_bid then
		return false, "Min Bid: " .. XE.format_money(min_bid)
	end

	local ok, err = XE.check_player_eligible(player_name)
	if not ok then return false, err end

	local prev_bidder = auc.high_bidder
	local prev_bid = auc.current_bid or 0
	local charge = (prev_bidder == player_name) and (bid_amount - prev_bid) or bid_amount

	ok, err = XE.check_daily_volume(player_name, charge)
	if not ok then return false, err end

	local bal = XE.get_balance(player_name)
	if bal < charge then
		return false, string.format("Insufficient Funds (Need %s, Have %s)",
			XE.format_money(charge), XE.format_money(bal))
	end
	if not XE.try_spend(player_name, charge) then
		return false, "Insufficient Funds"
	end

	if prev_bidder and prev_bidder ~= player_name and prev_bid > 0 then
		XE.add_escrow_credits(prev_bidder, prev_bid,
			string.format("Outbid on '%s'! %s refunded to Escrow.", auc.title, XE.format_money(prev_bid)))
	end

	auc.current_bid = bid_amount
	auc.high_bidder = player_name
	auc.bid_count = (auc.bid_count or 0) + 1

	if (auc.expires_at - now) < ANTI_SNIPE_WINDOW then
		auc.expires_at = now + ANTI_SNIPE_WINDOW
	end

	XE.storage_mark_dirty()
	return true, "High Bid Placed"
end

function XE.cancel_auction(player_name, auction_id)
	local aid = tonumber(auction_id)
	local auc = aid and XE.state.auctions[aid]
	if not auc then
		return false, "Listing Not Found"
	end
	if auc.seller ~= player_name and not XE.is_admin(player_name) then
		return false, "Not Your Listing"
	end
	if auc.high_bidder ~= nil and not XE.is_admin(player_name) then
		return false, "Bids Already Placed"
	end

	XE.state.auctions[aid] = nil

	if auc.high_bidder and (auc.current_bid or 0) > 0 then
		XE.add_escrow_credits(auc.high_bidder, auc.current_bid,
			string.format("Auction cancelled: %s refunded to Escrow.", XE.format_money(auc.current_bid)))
	end

	XE.deliver_stack(auc.seller, ItemStack(auc.itemstring))
	XE.storage_mark_dirty()
	return true, "Listing Cancelled"
end

function XE.settle_expired_auctions()
	local now = os.time()
	local to_settle = {}
	for id, auc in pairs(XE.state.auctions) do
		if auc.expires_at <= now then
			table.insert(to_settle, id)
		end
	end
	if #to_settle == 0 then
		return
	end

	for _, id in ipairs(to_settle) do
		local auc = XE.state.auctions[id]
		if auc then
			XE.state.auctions[id] = nil
			if auc.mode == "bid" and auc.high_bidder and (auc.current_bid or 0) > 0 then
				local sale = auc.current_bid
				local tax = compute_auction_tax(sale)
				XE.record_burn(tax)
				local net = math.max(0, sale - tax)

				XE.add_escrow_credits(auc.seller, net,
					string.format("Auction won by %s for %s (+%s to Escrow).",
						auc.high_bidder, XE.format_money(sale), XE.format_money(net)))
				XE.add_escrow_item(auc.high_bidder, auc.itemstring,
					string.format("Won Auction '%s' for %s — claim in Escrow!", auc.title, XE.format_money(sale)))

				XE.record_transaction(auc.high_bidder, "AUC-WIN", auc.title, 1, sale)
				XE.record_transaction(auc.seller, "AUC-SELL", auc.title, 1, net)
				XE.record_volume(auc.seller, sale)
				if auc.high_bidder ~= auc.seller then
					XE.record_volume(auc.high_bidder, sale)
				end
			else
				XE.add_escrow_item(auc.seller, auc.itemstring,
					string.format("Auction expired unsold: '%s' returned to Escrow.", auc.title))
			end
		end
	end

	XE.storage_mark_dirty()
end

function XE.format_time_left(expires_at)
	local diff = math.max(0, expires_at - os.time())
	if diff <= 0 then
		return "Ended"
	elseif diff < 60 then
		return diff .. "s"
	elseif diff < 3600 then
		return string.format("%dm %ds", math.floor(diff / 60), diff % 60)
	else
		return string.format("%dh %dm", math.floor(diff / 3600), math.floor((diff % 3600) / 60))
	end
end

function XE.query_auctions(search_query, category_id, filter_mode, sort_mode, viewer_name)
	XE.settle_expired_auctions()
	category_id = category_id or "all"
	filter_mode = filter_mode or "all"
	sort_mode = tonumber(sort_mode) or 1
	local q = (search_query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	local list = {}

	for _, auc in pairs(XE.state.auctions) do
		local cat = auc.category or XE.classify_unique_stack(ItemStack(auc.itemstring))
		auc.category = cat
		local keep = true

		if category_id == "mine" then
			keep = (auc.seller == viewer_name) or (auc.high_bidder == viewer_name)
		elseif category_id ~= "all" and cat ~= category_id then
			keep = false
		end

		if keep then
			if filter_mode == "buyout" and auc.mode ~= "buyout" then
				keep = false
			elseif filter_mode == "bid" and auc.mode ~= "bid" then
				keep = false
			end
		end

		if keep and q ~= "" then
			local hay = (auc.title .. " " .. auc.details .. " " .. auc.item_name .. " " .. auc.seller):lower()
			if not hay:find(q, 1, true) then
				keep = false
			end
		end

		if keep then
			table.insert(list, auc)
		end
	end

	local function effective_price(a)
		return (a.mode == "buyout") and a.price or (a.current_bid or a.price)
	end

	table.sort(list, function(a, b)
		if sort_mode == 2 then
			local pa, pb = effective_price(a), effective_price(b)
			if pa ~= pb then return pa < pb end
		elseif sort_mode == 3 then
			local pa, pb = effective_price(a), effective_price(b)
			if pa ~= pb then return pa > pb end
		elseif sort_mode == 4 then
			if a.created_at ~= b.created_at then return a.created_at > b.created_at end
		end
		if a.expires_at ~= b.expires_at then
			return a.expires_at < b.expires_at
		end
		return a.id < b.id
	end)
	return list
end

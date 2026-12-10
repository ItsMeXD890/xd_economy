local core = core or minetest
local XE = rawget(_G, "xd_economy")
local mod_storage = core.get_mod_storage()

XE.state = {
	stats = {},
	ip_stats = {},
	player_ips = {},
	escrow = {},
	transactions = {},
	books = {},
	orders_by_id = {},
	auctions = {},
	next_order_id = 1,
	next_auction_id = 1,
	total_burned = 0,
	total_volume = 0,
}

local dirty = false
local cached_symbol = "$"
local symbol_expire_at = 0

local function load_table(key, fallback)
	local raw = mod_storage:get_string(key)
	if raw and raw ~= "" then
		local parsed = core.deserialize(raw)
		if type(parsed) == "table" then
			return parsed
		end
	end
	return fallback
end

function XE.storage_load()
	XE.state.stats = load_table("stats", {})
	XE.state.ip_stats = load_table("ip_stats", {})
	XE.state.player_ips = load_table("player_ips", {})
	XE.state.escrow = load_table("escrow", {})
	XE.state.transactions = load_table("transactions", {})
	XE.state.books = load_table("books", {})
	XE.state.orders_by_id = load_table("orders_by_id", {})
	XE.state.auctions = load_table("auctions", {})
	if mod_storage:get_string("next_order_id") ~= "" then
		XE.state.next_order_id = math.max(1, mod_storage:get_int("next_order_id"))
	else
		XE.state.next_order_id = 1
	end
	if mod_storage:get_string("next_auction_id") ~= "" then
		XE.state.next_auction_id = math.max(1, mod_storage:get_int("next_auction_id"))
	else
		XE.state.next_auction_id = 1
	end
	XE.state.total_burned = tonumber(mod_storage:get_string("total_burned")) or 0
	XE.state.total_volume = tonumber(mod_storage:get_string("total_volume")) or 0
	dirty = false
end

function XE.storage_mark_dirty()
	dirty = true
end

function XE.storage_save(force)
	if not dirty and not force then
		return
	end
	mod_storage:set_string("stats", core.serialize(XE.state.stats))
	mod_storage:set_string("ip_stats", core.serialize(XE.state.ip_stats))
	mod_storage:set_string("player_ips", core.serialize(XE.state.player_ips))
	mod_storage:set_string("escrow", core.serialize(XE.state.escrow))
	mod_storage:set_string("transactions", core.serialize(XE.state.transactions))
	mod_storage:set_string("books", core.serialize(XE.state.books))
	mod_storage:set_string("orders_by_id", core.serialize(XE.state.orders_by_id))
	mod_storage:set_string("auctions", core.serialize(XE.state.auctions))
	mod_storage:set_int("next_order_id", XE.state.next_order_id)
	mod_storage:set_int("next_auction_id", XE.state.next_auction_id)
	mod_storage:set_string("total_burned", tostring(XE.state.total_burned))
	mod_storage:set_string("total_volume", tostring(XE.state.total_volume))
	dirty = false
end

function XE.record_player_ip(player_name)
	if type(player_name) ~= "string" or player_name == "" then
		return nil
	end
	local live_ip = core.get_player_ip and core.get_player_ip(player_name) or nil
	if type(live_ip) == "string" and live_ip ~= "" then
		if XE.state.player_ips[player_name] ~= live_ip then
			XE.state.player_ips[player_name] = live_ip
			dirty = true
		end
		return live_ip
	end
	return XE.state.player_ips[player_name]
end

function XE.get_known_ip(player_name)
	if type(player_name) ~= "string" or player_name == "" then
		return nil
	end
	local live_ip = core.get_player_ip and core.get_player_ip(player_name) or nil
	if type(live_ip) == "string" and live_ip ~= "" then
		if XE.state.player_ips[player_name] ~= live_ip then
			XE.state.player_ips[player_name] = live_ip
			dirty = true
		end
		return live_ip
	end
	return XE.state.player_ips[player_name]
end

function XE.get_currency_symbol()
	local now = os.time()
	if now >= symbol_expire_at then
		symbol_expire_at = now + 30
		if type(load_money_settings) == "function" then
			local st = load_money_settings()
			if type(st) == "table" and type(st["money_name"]) == "string" and st["money_name"] ~= "" then
				cached_symbol = st["money_name"]
			else
				cached_symbol = "$"
			end
		end
	end
	return cached_symbol
end

function XE.format_money(amount)
	local val = math.floor(tonumber(amount) or 0)
	return tostring(val) .. XE.get_currency_symbol()
end

function XE.ensure_player(name)
	if type(name) ~= "string" or name == "" then
		return
	end
	if not XE.state.stats[name] then
		XE.state.stats[name] = {
			playtime = 0,
			day_index = math.floor(os.time() / 86400),
			daily_volume = 0,
		}
		dirty = true
	end
	if not XE.state.escrow[name] then
		XE.state.escrow[name] = {
			credits = 0,
			items = {},
		}
		dirty = true
	end
	if not XE.state.transactions[name] then
		XE.state.transactions[name] = {}
		dirty = true
	end
	XE.get_known_ip(name)
end

function XE.get_balance(name)
	if type(name) ~= "string" or name == "" or type(load_player_money) ~= "function" then
		return 0
	end
	local data = load_player_money()
	if type(data) ~= "table" then
		return 0
	end
	local raw = tonumber(data[name])
	if not raw or raw ~= raw or raw == math.huge or raw == -math.huge then
		return 0
	end
	return math.max(0, math.floor(raw))
end

function XE.add_balance(name, amount)
	if type(name) ~= "string" or name == "" then
		return 0
	end
	local add = tonumber(amount)
	if not add or add ~= add or add == math.huge or add == -math.huge then
		return XE.get_balance(name)
	end
	add = math.floor(add)
	if add <= 0 then
		return XE.get_balance(name)
	end
	local data = load_player_money()
	if type(data) ~= "table" then
		data = {}
	end
	local cur = tonumber(data[name])
	if not cur or cur ~= cur or cur < 0 then
		cur = 0
	end
	cur = math.floor(cur)
	data[name] = cur + add
	save_player_money(data)
	return data[name]
end

function XE.try_spend(name, amount)
	if type(name) ~= "string" or name == "" then
		return false
	end
	local cost = tonumber(amount)
	if not cost or cost ~= cost or cost == math.huge or cost == -math.huge then
		return false
	end
	cost = math.floor(cost)
	if cost < 0 or cost > 100000000000 then
		return false
	end
	if cost == 0 then
		return true
	end
	local data = load_player_money()
	if type(data) ~= "table" then
		return false
	end
	local cur = tonumber(data[name])
	if not cur or cur ~= cur or cur < 0 then
		cur = 0
	end
	cur = math.floor(cur)
	if cur < cost then
		return false
	end
	data[name] = cur - cost
	save_player_money(data)
	return true
end

function XE.record_burn(amount)
	local a = math.floor(tonumber(amount) or 0)
	if a > 0 then
		XE.state.total_burned = XE.state.total_burned + a
		dirty = true
	end
end

function XE.record_volume(player_name, amount)
	local a = math.floor(tonumber(amount) or 0)
	if a <= 0 then
		return
	end
	XE.state.total_volume = XE.state.total_volume + a
	local today = math.floor(os.time() / 86400)
	if player_name then
		XE.ensure_player(player_name)
		local st = XE.state.stats[player_name]
		if st.day_index ~= today then
			st.day_index = today
			st.daily_volume = 0
		end
		st.daily_volume = st.daily_volume + a

		local ip = XE.get_known_ip(player_name)
		if ip and ip ~= "" then
			local ipst = XE.state.ip_stats[ip]
			if not ipst or ipst.day_index ~= today then
				ipst = { day_index = today, daily_volume = 0 }
				XE.state.ip_stats[ip] = ipst
			end
			ipst.daily_volume = (ipst.daily_volume or 0) + a
		end
	end
	dirty = true
end

function XE.record_transaction(player_name, kind, item_label, qty, amount)
	if type(player_name) ~= "string" or player_name == "" then
		return
	end
	XE.ensure_player(player_name)
	local list = XE.state.transactions[player_name]
	table.insert(list, 1, {
		time = os.date("%m-%d %H:%M"),
		kind = tostring(kind or "TRADE"),
		item = tostring(item_label or "Item"),
		qty = math.max(1, math.floor(tonumber(qty) or 1)),
		amount = math.floor(tonumber(amount) or 0),
	})
	while #list > XE.config.max_transactions_history do
		table.remove(list)
	end
	dirty = true
end

function XE.notify_player(player_name, message)
	if not player_name or not message then
		return
	end
	local player = core.get_player_by_name(player_name)
	if player then
		core.chat_send_player(player_name, core.colorize("#6EE7B7", "[XD Economy] ") .. message)
	end
end

function XE.add_escrow_credits(player_name, amount, log_msg)
	XE.ensure_player(player_name)
	local a = math.floor(tonumber(amount) or 0)
	if a > 0 then
		XE.state.escrow[player_name].credits = XE.state.escrow[player_name].credits + a
		dirty = true
	end
	if log_msg then
		XE.notify_player(player_name, log_msg)
	end
end

function XE.add_escrow_item(player_name, itemstring, log_msg)
	XE.ensure_player(player_name)
	if type(itemstring) == "string" and itemstring ~= "" then
		table.insert(XE.state.escrow[player_name].items, itemstring)
		dirty = true
	end
	if log_msg then
		XE.notify_player(player_name, log_msg)
	end
end

function XE.deliver_stack(player_name, stack)
	if not stack or stack:is_empty() then
		return
	end
	local player = core.get_player_by_name(player_name)
	if player then
		local inv = player:get_inventory()
		local leftover = inv:add_item("main", stack)
		if not leftover:is_empty() then
			XE.add_escrow_item(player_name, leftover:to_string(),
				"Inventory full: " .. leftover:get_count() .. "x " .. XE.get_item_label(leftover:get_name()) .. " sent to Escrow.")
		end
	else
		XE.add_escrow_item(player_name, stack:to_string())
	end
end

function XE.claim_escrow(player_name)
	XE.ensure_player(player_name)
	local esc = XE.state.escrow[player_name]

	local claimed_credits = math.max(0, math.floor(tonumber(esc.credits) or 0))
	local pending_items = esc.items
	esc.credits = 0
	esc.items = {}
	dirty = true

	if claimed_credits > 0 then
		XE.add_balance(player_name, claimed_credits)
	end

	local claimed_stacks = 0
	local remaining = {}
	local player = core.get_player_by_name(player_name)
	local inv = player and player:get_inventory()

	for _, itemstr in ipairs(pending_items) do
		if inv then
			local stack = ItemStack(itemstr)
			if not stack:is_empty() then
				local leftover = inv:add_item("main", stack)
				if leftover:is_empty() then
					claimed_stacks = claimed_stacks + 1
				else
					if leftover:get_count() < stack:get_count() then
						claimed_stacks = claimed_stacks + 1
					end
					table.insert(remaining, leftover:to_string())
				end
			end
		else
			table.insert(remaining, itemstr)
		end
	end

	esc.items = remaining
	dirty = true
	return claimed_credits, claimed_stacks, #remaining
end

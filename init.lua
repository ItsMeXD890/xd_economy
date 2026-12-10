local core = core or minetest

xd_economy = {}
local XE = xd_economy
local modpath = core.get_modpath(core.get_current_modname())

core.register_privilege("exchange_admin", {
	description = "Administer XD Economy NPCs, price collars, and listings.",
	give_to_singleplayer = true,
})

dofile(modpath .. "/config.lua")
dofile(modpath .. "/storage.lua")
dofile(modpath .. "/restrictions.lua")
dofile(modpath .. "/categories.lua")
dofile(modpath .. "/order_book.lua")
dofile(modpath .. "/auction_house.lua")
dofile(modpath .. "/ui.lua")
dofile(modpath .. "/nodes_items.lua")

XE.storage_load()

core.register_on_mods_loaded(function()
	XE.build_catalog_index()
	XE.sweep_all_books()
	XE.settle_expired_auctions()
end)

core.register_on_joinplayer(function(player)
	if not player then return end
	local name = player:get_player_name()
	XE.ensure_player(name)
	XE.record_player_ip(name)
	local esc = XE.state.escrow[name]
	if (esc.credits > 0) or (#esc.items > 0) then
		core.chat_send_player(name, core.colorize("#FCD34D", "[XD Economy] ") ..
			string.format("You have %s and %d item stack(s) waiting in Escrow! Open /market or /auction to claim.",
				XE.format_money(esc.credits), #esc.items))
	end
end)

local tick_accum = 0
local save_accum = 0
local TICK_SECONDS = 15

core.register_globalstep(function(dtime)
	tick_accum = tick_accum + dtime
	save_accum = save_accum + dtime

	if tick_accum >= TICK_SECONDS then
		local elapsed = math.floor(tick_accum)
		tick_accum = tick_accum - elapsed
		for _, player in ipairs(core.get_connected_players()) do
			local name = player:get_player_name()
			XE.ensure_player(name)
			XE.record_player_ip(name)
			local st = XE.state.stats[name]
			st.playtime = (st.playtime or 0) + elapsed
		end
		XE.settle_expired_orders()
		XE.apply_order_book_pressure()
		XE.settle_expired_auctions()
	end

	if save_accum >= XE.config.autosave_interval_seconds then
		save_accum = 0
		XE.storage_save(false)
	end
end)

core.register_on_shutdown(function()
	XE.storage_save(true)
end)

local function check_remote_access(name)
	local player = core.get_player_by_name(name)
	if not player then
		return false, "You must be in-game."
	end
	local inv = player:get_inventory()
	local has_link = inv and inv:contains_item("main", "xd_economy:portable_link")
	if not XE.config.allow_remote_command and not XE.is_admin(name) and not has_link then
		return false, "Visit the Market Clerk / Auctioneer NPC or hold a Portable Market Link!"
	end
	return true
end

core.register_chatcommand("market", {
	params = "",
	description = "Open the XD Economy Market.",
	func = function(name)
		local ok, err = check_remote_access(name)
		if not ok then return false, err end
		XE.show_market_ui(name, nil)
		return true
	end,
})

core.register_chatcommand("auction", {
	params = "",
	description = "Open the XD Economy Unique Item Auction.",
	func = function(name)
		local ok, err = check_remote_access(name)
		if not ok then return false, err end
		XE.show_auction_ui(name, nil)
		return true
	end,
})

core.register_chatcommand("xe_patch", {
	params = "on | off | status | mult N",
	description = "Toggle or inspect XD Economy Patch Override Mode (live VWAP cap override).",
	func = function(name, param)
		if not XE.is_admin(name) then
			return false, "Insufficient privileges (requires exchange_admin or server)."
		end

		local args = {}
		for token in tostring(param or ""):gmatch("%S+") do
			table.insert(args, token:lower())
		end

		local sub = args[1] or "status"
		local cfg = XE.config

		if sub == "status" then
			local active_mult = cfg.patch_override_active
				and cfg.patch_override_multiplier
				or cfg.price_band_multiplier
			return true, string.format(
				"Patch Override: %s | Active VWAP Mult: %.2fx (Normal: %.2fx, Patch: %.2fx) | Min Trades: %d | Book Spread: %.2fx",
				cfg.patch_override_active and "ON" or "OFF",
				active_mult,
				cfg.price_band_multiplier,
				cfg.patch_override_multiplier,
				cfg.vwap_min_trades,
				cfg.orderbook_spread_multiplier
			)
		elseif sub == "on" then
			cfg.patch_override_active = true
			core.settings:set_bool("xd_economy.patch_override_active", true)
			return true, string.format(
				"Patch Override Mode ENABLED (VWAP cap widened to %.2fx).",
				cfg.patch_override_multiplier
			)
		elseif sub == "off" then
			cfg.patch_override_active = false
			core.settings:set_bool("xd_economy.patch_override_active", false)
			return true, string.format(
				"Patch Override Mode DISABLED (VWAP cap restored to %.2fx).",
				cfg.price_band_multiplier
			)
		elseif sub == "mult" then
			local val = tonumber(args[2])
			if not val or val ~= val or val == math.huge or val < 1.1 or val > 1000.0 then
				return false, "Usage: /xe_patch mult 15.0 (range: 1.1 to 1000.0)"
			end
			cfg.patch_override_multiplier = val
			core.settings:set("xd_economy.patch_override_multiplier", tostring(val))
			return true, string.format(
				"Patch Override multiplier set to %.2fx (Mode is currently %s).",
				val,
				cfg.patch_override_active and "ON" or "OFF"
			)
		end

		return false, "Usage: /xe_patch on | off | status | mult N"
	end,
})
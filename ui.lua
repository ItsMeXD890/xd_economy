local core = core or minetest
local XE = rawget(_G, "xd_economy")
local F = core.formspec_escape

local FORM_MARKET  = "xd_economy:market"
local FORM_AUCTION = "xd_economy:auction"

XE.sessions = {}

local SUBCATS_PER_PAGE = 20
local ITEMS_PER_PAGE = 12
local AUCTIONS_PER_PAGE = 8

local ACTION_TITLES = {
	insta_buy  = "Insta Buy",
	insta_sell = "Insta Sell",
	buy_order  = "Create Buy Order",
	sell_offer = "Create Sell Order",
}

local function format_mult(n)
	if n >= 1 and n == math.floor(n) then
		return tostring(math.floor(n))
	end
	return (string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", ""))
end

local function char_em(b)
	if b == 32 or b == 46 or b == 44 or b == 58 or b == 59 or b == 33
		or b == 39 or b == 124 or b == 105 or b == 108 or b == 73
		or b == 40 or b == 41 or b == 91 or b == 93 then
		return 0.52
	end
	if b == 77 or b == 87 or b == 109 or b == 119 or b == 37 or b == 38 or b == 64 then
		return 1.28
	end
	if (b >= 65 and b <= 90) or b == 36 or b == 43 or b == 61 or b == 35 then
		return 1.04
	end
	if b > 127 then
		return 0.65
	end
	return 0.84
end

local function fit_em(text, max_em)
	local s = tostring(text or "")
	if s == "" then
		return ""
	end
	local total = 0
	for i = 1, #s do
		total = total + char_em(s:byte(i))
	end
	if total <= max_em then
		return s
	end
	local budget = math.max(1.0, max_em - 1.1)
	local acc = 0
	local cut = 0
	local i = 1
	while i <= #s do
		local b = s:byte(i)
		local seq_len = 1
		if b >= 240 then seq_len = 4
		elseif b >= 224 then seq_len = 3
		elseif b >= 192 then seq_len = 2 end
		local w = (seq_len > 1) and 1.0 or char_em(b)
		if acc + w > budget then
			break
		end
		acc = acc + w
		cut = i + seq_len - 1
		i = i + seq_len
	end
	if cut <= 0 then
		return s:sub(1, 1)
	end
	return s:sub(1, cut) .. ".."
end

local function find_cat_accent(cat_list, cat_id)
	for _, c in ipairs(cat_list) do
		if c.id == cat_id then
			return c.accent or "#38BDF8", c.active_bg or "#16324F"
		end
	end
	return "#38BDF8", "#16324F"
end

local function draw_horiz_card(parts, opts)
	local x, y, w, h = opts.x, opts.y, opts.w, opts.h
	local border = opts.border or "#2B3D59"
	local face   = opts.face or "#182438"
	local accent = opts.accent or "#38BDF8"

	table.insert(parts, string.format("box[%.2f,%.2f;%.2f,%.2f;%s]", x, y, w, h, border))
	table.insert(parts, string.format("box[%.2f,%.2f;%.2f,%.2f;%s]", x + 0.04, y + 0.04, w - 0.08, h - 0.08, face))
	table.insert(parts, string.format("box[%.2f,%.2f;0.08,%.2f;%s]", x, y, h, accent))

	local isz = math.min(0.74, math.max(0.38, h - 0.30))
	local ix = x + 0.16
	local iy = y + (h - isz) / 2
	local has_icon = false
	if opts.item_icon then
		has_icon = true
		table.insert(parts, string.format("item_image[%.2f,%.2f;%.2f,%.2f;%s]", ix, iy, isz, isz, F(opts.item_icon)))
	elseif opts.tex_icon then
		has_icon = true
		table.insert(parts, string.format("image[%.2f,%.2f;%.2f,%.2f;%s]", ix, iy, isz, isz, F(opts.tex_icon)))
	end

	local tx = has_icon and (x + isz + 0.28) or (x + 0.20)
	local avail_w = math.max(0.6, (x + w - 0.16) - tx)
	local em_budget = avail_w * 5.5

	if opts.sub and opts.sub ~= "" then
		local tcol = opts.title_color or "#F8FAFC"
		local scol = opts.sub_color or "#93C5FD"
		table.insert(parts, string.format("label[%.2f,%.2f;%s]",
			tx, y + h * 0.32, F(core.colorize(tcol, fit_em(opts.title, em_budget)))))
		table.insert(parts, string.format("label[%.2f,%.2f;%s]",
			tx, y + h * 0.63, F(core.colorize(scol, fit_em(opts.sub, em_budget)))))
	else
		local tcol = opts.title_color or "#F8FAFC"
		table.insert(parts, string.format("label[%.2f,%.2f;%s]",
			tx, y + h * 0.48, F(core.colorize(tcol, fit_em(opts.title, em_budget)))))
	end

	if opts.btn_name then
		table.insert(parts, string.format(
			"image_button[%.2f,%.2f;%.2f,%.2f;xd_economy_blank.png;%s;;false;false;xd_economy_hover.png]",
			x, y, w, h, opts.btn_name
		))
		if opts.tooltip then
			table.insert(parts, string.format("tooltip[%s;%s]", opts.btn_name, F(opts.tooltip)))
		end
	end
end

local function draw_square_card(parts, opts)
	local x, y, w, h = opts.x, opts.y, opts.w, opts.h
	local border = opts.border or "#2A3C58"
	local face   = opts.face or "#182438"
	local accent = opts.accent or "#38BDF8"

	table.insert(parts, string.format("box[%.2f,%.2f;%.2f,%.2f;%s]", x, y, w, h, border))
	table.insert(parts, string.format("box[%.2f,%.2f;%.2f,%.2f;%s]", x + 0.04, y + 0.04, w - 0.08, h - 0.08, face))
	table.insert(parts, string.format("box[%.2f,%.2f;%.2f,0.07;%s]", x, y, w, accent))

	local has_sub = (opts.sub and opts.sub ~= "")
	local reserve_text_h = has_sub and 1.12 or 0.78
	local isz = math.min(opts.icon_size or 0.72, math.max(0.44, h - reserve_text_h))
	local ix = x + (w - isz) / 2
	local iy = y + 0.13
	if opts.item_icon then
		table.insert(parts, string.format("item_image[%.2f,%.2f;%.2f,%.2f;%s]", ix, iy, isz, isz, F(opts.item_icon)))
	elseif opts.tex_icon then
		table.insert(parts, string.format("image[%.2f,%.2f;%.2f,%.2f;%s]", ix, iy, isz, isz, F(opts.tex_icon)))
	end

	local avail_w = math.max(0.6, w - 0.28)
	local em_budget = avail_w * 5.5
	local tcol = opts.title_color or "#F8FAFC"
	local scol = opts.sub_color or "#93C5FD"

	if has_sub then
		local line1_y = iy + isz + 0.20
		local line2_y = line1_y + 0.31
		table.insert(parts, string.format("label[%.2f,%.2f;%s]",
			x + 0.14, line1_y, F(core.colorize(tcol, fit_em(opts.title or "", em_budget)))))
		table.insert(parts, string.format("label[%.2f,%.2f;%s]",
			x + 0.14, line2_y, F(core.colorize(scol, fit_em(opts.sub, em_budget)))))
	else
		local line1_y = iy + isz + math.max(0.24, (h - (0.13 + isz)) * 0.44)
		table.insert(parts, string.format("label[%.2f,%.2f;%s]",
			x + 0.14, line1_y, F(core.colorize(tcol, fit_em(opts.title or "", em_budget)))))
	end

	if opts.btn_name then
		table.insert(parts, string.format(
			"image_button[%.2f,%.2f;%.2f,%.2f;xd_economy_blank.png;%s;;false;false;xd_economy_hover.png]",
			x, y, w, h, opts.btn_name
		))
		if opts.tooltip then
			table.insert(parts, string.format("tooltip[%s;%s]", opts.btn_name, F(opts.tooltip)))
		end
	end
end

local function get_session(player_name)
	if not XE.sessions[player_name] then
		XE.sessions[player_name] = {
			active_form = nil,
			access_pos = nil,

			mkt_tab = 1,
			mkt_cat = "mining",
			mkt_sub = nil,
			mkt_sub_label = "",
			mkt_step = "subcats",
			mkt_search = "",
			mkt_page = 1,
			selected_item = nil,
			wiz_action = "buy_order",
			wiz_qty = 1,
			wiz_price = 1,
			wiz_is_spread = false,
			wiz_custom_qty = "16",
			wiz_custom_price = "5",
			review_override_err = nil,
			subcat_cache = {},
			item_page_cache = {},
			qty_cards_cache = {},
			price_cards_cache = {},
			selected_my_order_id = nil,
			my_orders_cache = {},

			auc_tab = 1,
			auc_cat = "all",
			auc_step = "browse",
			auc_search = "",
			auc_filter_idx = 1,
			auc_sort_idx = 1,
			auc_page = 1,
			selected_auc_id = nil,
			bid_presets_cache = {},
			bid_custom = "",
			list_mode = "buyout",
			list_price = 100,
			list_custom_price = "250",
			list_dur_idx = 3,
			expected_list_itemstr = nil,
			list_override_err = nil,
			inspect_override_err = nil,
			auction_page_cache = {},
		}
	end
	return XE.sessions[player_name]
end

local function refresh_live_stock()
	XE.sweep_all_books()
	XE.settle_expired_auctions()
end

local function build_top_chrome(player_name, title_text, title_accent, tab_labels, tab_idx, held_btn_name, held_btn_label, held_icon)
	XE.ensure_player(player_name)
	local bal = XE.get_balance(player_name)
	local esc = XE.state.escrow[player_name]
	local esc_tag = ""
	if (esc.credits > 0) or (#esc.items > 0) then
		esc_tag = string.format("  •  Escrow: %s / %d", XE.format_money(esc.credits), #esc.items)
	end

	local parts = {
		"formspec_version[4]",
		"size[14.8,10.9]",
		"padding[0.04,0.04]",
		"bgcolor[#0E1626F5;false]",
		"style_type[label;textcolor=#F1F5F9]",
		"style_type[button;bgcolor=#1E2F48;textcolor=#F8FAFC;border=false]",
		string.format("tabheader[0,0;14.8,0.65;xe_tab;%s;%d;false;true]", tab_labels, tab_idx),
		"box[0.0,0.0;14.8,0.98;#152033]",
		string.format("box[0.0,0.93;14.8,0.05;%s]", title_accent),
		string.format("label[0.38,0.47;%s]", F(core.colorize(title_accent, title_text))),
		string.format("label[2.45,0.47;%s]",
			F(core.colorize("#FBBF24", "Balance: " .. XE.format_money(bal)) .. core.colorize("#6EE7B7", fit_em(esc_tag, 26)))),
	}

	if held_btn_name and held_btn_label then
		draw_horiz_card(parts, {
			x = 9.45, y = 0.14, w = 2.72, h = 0.68,
			border = "#059669", face = "#11352C", accent = "#34D399",
			tex_icon = held_icon or "xd_economy_icon_sell.png",
			title = held_btn_label,
			btn_name = held_btn_name,
		})
	end

	draw_horiz_card(parts, {
		x = 12.34, y = 0.14, w = 2.22, h = 0.68,
		border = "#2563EB", face = "#172C4C", accent = "#60A5FA",
		tex_icon = "xd_economy_icon_clock.png",
		title = "Refresh",
		btn_name = "btn_refresh",
	})

	return table.concat(parts)
end

local function build_left_sidebar(categories, icon_map, active_id, prefix, include_search, search_active)
	if not XE.catalog_index.built then
		XE.build_catalog_index()
	end
	local parts = {
		"box[0.0,0.98;3.68,9.92;#141F33]",
		"box[3.64,0.98;0.04,9.92;#263854]",
	}
	for idx, cat in ipairs(categories) do
		local y = 1.24 + (idx - 1) * 1.54
		local bname = prefix .. cat.id
		local is_active = (active_id == cat.id and not search_active)
		local accent = cat.accent or "#38BDF8"
		local face = is_active and (cat.active_bg or "#1A365D") or "#1B2940"
		local border = is_active and accent or "#283A57"
		local icon = (icon_map and icon_map[cat.id]) or XE.resolve_icon_list(cat.icons)

		draw_horiz_card(parts, {
			x = 0.20, y = y, w = 3.26, h = 1.22,
			border = border, face = face, accent = accent,
			item_icon = icon,
			title = cat.label,
			title_color = is_active and "#FFFFFF" or "#E2E8F0",
			btn_name = bname,
			tooltip = cat.label,
		})
	end

	if include_search then
		local s_border = search_active and "#FBBF24" or "#473B1E"
		local s_face   = search_active and "#3D2E12" or "#222533"
		draw_horiz_card(parts, {
			x = 0.20, y = 9.32, w = 3.26, h = 1.22,
			border = s_border, face = s_face, accent = "#FBBF24",
			tex_icon = "xd_economy_icon_search.png",
			title = "Search Items",
			title_color = "#FDE68A",
			btn_name = "btn_side_search",
			tooltip = "Search across all items",
		})
	end
	return table.concat(parts)
end

local function build_mkt_frame1_subcats(_, sess)
	local subcats = XE.get_subcategories(sess.mkt_cat)
	sess.subcat_cache = subcats
	local cat_accent, _ = find_cat_accent(XE.MARKET_CATEGORIES, sess.mkt_cat)

	local parts = {
		build_left_sidebar(XE.MARKET_CATEGORIES, XE.catalog_index.cat_icons, sess.mkt_cat, "mcat_", true, false),
	}

	if #subcats == 0 then
		table.insert(parts, "box[6.4,4.8;5.4,1.3;#1B2940]")
		table.insert(parts, "label[7.1,5.45;No Sub-Categories Found]")
		return table.concat(parts)
	end

	local limit = math.min(#subcats, SUBCATS_PER_PAGE)
	for i = 1, limit do
		local sc = subcats[i]
		local col = (i - 1) % 4
		local row = math.floor((i - 1) / 4)
		local cx = 3.96 + col * 2.66
		local cy = 1.20 + row * 1.90

		draw_square_card(parts, {
			x = cx, y = cy, w = 2.48, h = 1.74,
			border = "#283B59", face = "#19263C", accent = cat_accent,
			item_icon = sc.icon or "xd_economy:portable_link",
			icon_size = 0.62,
			title = sc.label,
			sub = sc.count .. " items",
			sub_color = "#93C5FD",
			btn_name = "msub_" .. i,
			tooltip = sc.label .. " (" .. sc.count .. " items)",
		})
	end

	return table.concat(parts)
end

local function build_mkt_frame2_items(player_name, sess, is_search)
	local items
	if is_search then
		items = XE.search_commodities(sess.mkt_search)
	else
		items = XE.get_subcategory_items(sess.mkt_cat, sess.mkt_sub)
	end

	local total_pages = math.max(1, math.ceil(#items / ITEMS_PER_PAGE))
	if sess.mkt_page > total_pages then sess.mkt_page = total_pages end
	if sess.mkt_page < 1 then sess.mkt_page = 1 end

	local player = core.get_player_by_name(player_name)
	local held_map = XE.get_player_held_map(player)
	local cat_accent, _ = find_cat_accent(XE.MARKET_CATEGORIES, sess.mkt_cat)

	local parts = {
		build_left_sidebar(XE.MARKET_CATEGORIES, XE.catalog_index.cat_icons, sess.mkt_cat, "mcat_", true, is_search),
	}

	if is_search then
		table.insert(parts, "box[4.60,1.22;9.10,1.18;#2B3D59]")
		table.insert(parts, "box[4.64,1.26;9.02,1.10;#182438]")
		table.insert(parts, "box[4.60,1.22;9.10,0.07;#FBBF24]")
		table.insert(parts, "image[4.82,1.46;0.68,0.68;xd_economy_icon_search.png]")
		table.insert(parts, string.format("field[5.68,1.48;5.55,0.68;mkt_search;;%s]", F(sess.mkt_search)))
		table.insert(parts, "field_close_on_enter[mkt_search;false]")
		table.insert(parts, "style[btn_do_search;bgcolor=#D97706;textcolor=#FFFFFF;border=false]")
		table.insert(parts, "button[11.42,1.48;2.05,0.68;btn_do_search;Search]")
	else
		local sub_icon = XE.catalog_index.subcat_icons[sess.mkt_sub] or (items[1] and items[1].name) or "xd_economy:portable_link"
		table.insert(parts, "style[btn_back_subcats;bgcolor=#1E314D;textcolor=#93C5FD;border=false]")
		table.insert(parts, "button[3.96,1.34;1.85,0.92;btn_back_subcats;< Back]")

		draw_horiz_card(parts, {
			x = 6.75, y = 1.20, w = 5.05, h = 1.24,
			border = cat_accent, face = "#18263C", accent = cat_accent,
			item_icon = sub_icon,
			title = sess.mkt_sub_label,
			sub = #items .. " items in category",
		})
	end

	sess.item_page_cache = {}
	local start_i = (sess.mkt_page - 1) * ITEMS_PER_PAGE + 1
	local end_i = math.min(#items, start_i + ITEMS_PER_PAGE - 1)

	if #items == 0 then
		table.insert(parts, "box[6.40,4.90;5.40,1.35;#18263C]")
		table.insert(parts, "label[7.45,5.58;No Matching Items]")
	else
		local base_y = (#items <= 4) and 4.35 or 2.66
		local slot = 0
		for i = start_i, end_i do
			slot = slot + 1
			local entry = items[i]
			sess.item_page_cache[slot] = entry

			local col = (slot - 1) % 4
			local row = math.floor((slot - 1) / 4)
			local cx = 3.96 + col * 2.66
			local cy = base_y + row * 2.22

			local held = held_map[entry.name] or 0
			local agg = XE.get_aggregated_book(entry.name, 1)
			local b_str = agg.best_ask and XE.format_money(agg.best_ask) or "-"
			local s_str = agg.best_bid and XE.format_money(agg.best_bid) or "-"

			local border = (held > 0) and "#10B981" or "#2A3D5C"
			local face   = (held > 0) and "#12322B" or "#19263C"
			local accent = (held > 0) and "#34D399" or cat_accent
			local tip = string.format("%s\nBuy: %s  |  Sell: %s\nIn Inventory: %dx",
				entry.label, b_str, s_str, held)

			draw_square_card(parts, {
				x = cx, y = cy, w = 2.48, h = 2.04,
				border = border, face = face, accent = accent,
				item_icon = entry.name,
				icon_size = 0.80,
				title = entry.label,
				sub = "B:" .. b_str .. " S:" .. s_str,
				sub_color = (held > 0) and "#6EE7B7" or "#93C5FD",
				btn_name = "icard_" .. slot,
				tooltip = tip,
			})
		end
	end

	if total_pages > 1 then
		table.insert(parts, "style[btn_mpage_prev;bgcolor=#1E314D;textcolor=#F8FAFC;border=false]")
		table.insert(parts, "button[3.96,9.56;2.20,0.82;btn_mpage_prev;< Prev]")
		table.insert(parts, string.format("label[8.30,9.96;%s]",
			F(string.format("Page %d / %d", sess.mkt_page, total_pages))))
		table.insert(parts, "style[btn_mpage_next;bgcolor=#1E314D;textcolor=#F8FAFC;border=false]")
		table.insert(parts, "button[12.24,9.56;2.20,0.82;btn_mpage_next;Next >]")
	end

	return table.concat(parts)
end

local function build_mkt_frame3_item(player_name, sess)
	local item_name = sess.selected_item
	if not item_name or not core.registered_items[item_name] then
		sess.mkt_step = "subcats"
		return build_mkt_frame1_subcats(player_name, sess)
	end

	local player = core.get_player_by_name(player_name)
	local held = XE.count_fungible_in_inventory(player, item_name)
	local label = XE.get_item_label(item_name)
	local agg = XE.get_aggregated_book(item_name, 6)
	local cfg = XE.config
	local min_trades = cfg.vwap_min_trades or 50
	local trade_count = agg.trade_count or 0
	local ref = agg.ref_price

	local bid_rows = {}
	for _, lv in ipairs(agg.bids) do
		table.insert(bid_rows, string.format("#6EE7B7,%s,%dx (%d)", F(XE.format_money(lv.price)), lv.qty, lv.orders))
	end
	if #bid_rows == 0 then
		table.insert(bid_rows, "#94A3B8,No buy orders,-")
	end

	local ask_rows = {}
	for _, lv in ipairs(agg.asks) do
		table.insert(ask_rows, string.format("#FCA5A5,%s,%dx (%d)", F(XE.format_money(lv.price)), lv.qty, lv.orders))
	end
	if #ask_rows == 0 then
		table.insert(ask_rows, "#94A3B8,No sell orders,-")
	end

	local hard_floor = XE.get_hard_price_floor(item_name)
	local avg_info
	if trade_count >= min_trades and ref and ref > 0 then
		local active_mult = cfg.patch_override_active and (cfg.patch_override_multiplier or 15.0) or (cfg.price_band_multiplier or 2.0)
		local vwap_floor = math.max(hard_floor, math.floor(ref / active_mult))
		local vwap_cap = math.max(hard_floor, math.ceil(ref * active_mult))
		avg_info = string.format("Held: %dx  |  VWAP: %s (%s-%s)", held,
			XE.format_money(math.floor(ref + 0.5)), XE.format_money(vwap_floor), XE.format_money(vwap_cap))
	elseif hard_floor > 1 then
		avg_info = string.format("Held: %dx  |  Discovery (%d/%d)  |  Floor: %s",
			held, trade_count, min_trades, XE.format_money(hard_floor))
	else
		avg_info = string.format("Held: %dx  |  Price Discovery (%d/%d trades)", held, trade_count, min_trades)
	end

	local ib_sub = agg.best_ask and ("Best Ask: " .. XE.format_money(agg.best_ask) .. "/ea") or "No stock listed yet"
	local is_sub = agg.best_bid and ("Top Bid: " .. XE.format_money(agg.best_bid) .. "/ea") or "No bids waiting yet"
	local bo_sub = agg.best_bid and ("Top Bid: " .. XE.format_money(agg.best_bid)) or "Place opening bid"
	local so_sub = agg.best_ask and ("Best Sell: " .. XE.format_money(agg.best_ask)) or "Set opening price"

	local parts = {
		"style[btn_back_from_item;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
		"button[0.45,1.28;2.00,0.86;btn_back_from_item;< Back]",
	}

	draw_horiz_card(parts, {
		x = 4.30, y = 1.18, w = 6.20, h = 1.40,
		border = "#FBBF24", face = "#1A273D", accent = "#FBBF24",
		item_icon = item_name,
		title = label,
		sub = avg_info,
		sub_color = "#FDE68A",
	})

	table.insert(parts, "label[1.45,2.92;" .. F(core.colorize("#6EE7B7", "Buy Orders")) .. "]")
	table.insert(parts, "box[1.45,3.14;5.45,3.80;#10B981]")
	table.insert(parts, "box[1.49,3.18;5.37,3.72;#152236]")
	table.insert(parts, "tableoptions[background=#152236;border=false;highlight=#1E3A5F]")
	table.insert(parts, "tablecolumns[color;text;text,align=right]")
	table.insert(parts, string.format("table[1.58,3.28;5.19,3.52;tbl_f3_bids;#93C5FD,Bid Price,Qty,%s;0]", table.concat(bid_rows, ",")))

	draw_horiz_card(parts, {
		x = 1.45, y = 7.22, w = 5.45, h = 1.28,
		border = "#0284C7", face = "#132E4A", accent = "#38BDF8",
		tex_icon = "xd_economy_icon_buy.png",
		title = "Insta Buy",
		sub = ib_sub,
		sub_color = "#BAE6FD",
		btn_name = "act_insta_buy",
	})

	draw_horiz_card(parts, {
		x = 1.45, y = 8.74, w = 5.45, h = 1.28,
		border = "#059669", face = "#12342B", accent = "#34D399",
		tex_icon = "xd_economy_icon_order.png",
		title = "Create Buy Orders",
		sub = bo_sub,
		sub_color = "#A7F3D0",
		btn_name = "act_buy_order",
	})

	table.insert(parts, "label[7.90,2.92;" .. F(core.colorize("#FCA5A5", "Sell Orders")) .. "]")
	table.insert(parts, "box[7.90,3.14;5.45,3.80;#F43F5E]")
	table.insert(parts, "box[7.94,3.18;5.37,3.72;#152236]")
	table.insert(parts, "tableoptions[background=#152236;border=false;highlight=#1E3A5F]")
	table.insert(parts, "tablecolumns[color;text;text,align=right]")
	table.insert(parts, string.format("table[8.03,3.28;5.19,3.52;tbl_f3_asks;#93C5FD,Ask Price,Qty,%s;0]", table.concat(ask_rows, ",")))

	draw_horiz_card(parts, {
		x = 7.90, y = 7.22, w = 5.45, h = 1.28,
		border = "#D97706", face = "#382812", accent = "#FBBF24",
		tex_icon = "xd_economy_icon_sell.png",
		title = "Insta Sell",
		sub = is_sub,
		sub_color = "#FDE68A",
		btn_name = "act_insta_sell",
	})

	draw_horiz_card(parts, {
		x = 7.90, y = 8.74, w = 5.45, h = 1.28,
		border = "#E11D48", face = "#3B1726", accent = "#FB7185",
		tex_icon = "xd_economy_icon_order.png",
		title = "Create Sell Order",
		sub = so_sub,
		sub_color = "#FECDD3",
		btn_name = "act_sell_offer",
	})

	return table.concat(parts)
end

local function build_mkt_frame4_qty(player_name, sess)
	local item_name = sess.selected_item
	local def = core.registered_items[item_name]
	local stack_max = math.max(2, (def and def.stack_max) or 99)
	local half_stack = math.max(1, math.floor(stack_max / 2))
	local max_tx = XE.get_max_tx_qty(item_name)
	local label = XE.get_item_label(item_name)
	local player = core.get_player_by_name(player_name)
	local held = XE.count_fungible_in_inventory(player, item_name)
	local is_selling = (sess.wiz_action == "insta_sell" or sess.wiz_action == "sell_offer")

	sess.qty_cards_cache = { 1, half_stack, stack_max }

	local parts = {
		"style[btn_back_to_item;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
		"button[0.45,1.28;2.00,0.86;btn_back_to_item;< Back]",
	}

	draw_horiz_card(parts, {
		x = 4.30, y = 1.22, w = 6.20, h = 1.40,
		border = "#38BDF8", face = "#18263C", accent = "#38BDF8",
		item_icon = item_name,
		title = label,
		sub = ACTION_TITLES[sess.wiz_action] .. " — Select Quantity",
	})

	draw_square_card(parts, {
		x = 1.45, y = 3.40, w = 3.65, h = 2.72,
		border = "#0284C7", face = "#142D47", accent = "#38BDF8",
		item_icon = item_name, icon_size = 1.00,
		title = "1 Item",
		sub = "Quantity: 1x",
		sub_color = "#BAE6FD",
		btn_name = "qcard_1",
	})

	draw_square_card(parts, {
		x = 5.58, y = 3.40, w = 3.65, h = 2.72,
		border = "#059669", face = "#12342B", accent = "#34D399",
		item_icon = item_name, icon_size = 1.00,
		title = "Half a Stack",
		sub = "Quantity: " .. half_stack .. "x",
		sub_color = "#A7F3D0",
		btn_name = "qcard_2",
	})

	draw_square_card(parts, {
		x = 9.70, y = 3.40, w = 3.65, h = 2.72,
		border = "#D97706", face = "#382812", accent = "#FBBF24",
		item_icon = item_name, icon_size = 1.00,
		title = "Whole Stack",
		sub = "Quantity: " .. stack_max .. "x",
		sub_color = "#FDE68A",
		btn_name = "qcard_3",
	})

	table.insert(parts, "box[1.45,6.75;11.90,2.30;#2B3D59]")
	table.insert(parts, "box[1.49,6.79;11.82,2.22;#172438]")
	table.insert(parts, "box[1.45,6.75;11.90,0.08;#A78BFA]")
	table.insert(parts, string.format("label[1.82,7.38;%s]",
		F(string.format("Custom Amount (1 - %d  |  You Hold: %dx):", max_tx, held))))
	table.insert(parts, string.format("field[1.82,7.84;4.00,0.80;wiz_custom_qty;;%s]", F(sess.wiz_custom_qty)))
	table.insert(parts, "field_close_on_enter[wiz_custom_qty;false]")

	if is_selling then
		local sell_all = math.max(1, math.min(max_tx, held))
		draw_horiz_card(parts, {
			x = 6.08, y = 7.80, w = 3.45, h = 0.88,
			border = "#D97706", face = "#382812", accent = "#FBBF24",
			tex_icon = "xd_economy_icon_sell.png",
			title = "All (" .. sell_all .. "x)",
			btn_name = "btn_qty_all_held",
		})
	else
		draw_horiz_card(parts, {
			x = 6.08, y = 7.80, w = 3.45, h = 0.88,
			border = "#7C3AED", face = "#2C1E4A", accent = "#A78BFA",
			tex_icon = "xd_economy_icon_buy.png",
			title = "Max (" .. max_tx .. "x)",
			btn_name = "btn_qty_max",
		})
	end

	draw_horiz_card(parts, {
		x = 9.75, y = 7.80, w = 3.25, h = 0.88,
		border = "#059669", face = "#12352C", accent = "#34D399",
		tex_icon = "xd_economy_icon_order.png",
		title = "Continue >",
		btn_name = "btn_qty_custom",
	})

	return table.concat(parts)
end

local function build_mkt_frame4_price(player_name, sess)
	local item_name = sess.selected_item
	local label = XE.get_item_label(item_name)
	local qty = sess.wiz_qty
	local agg = XE.get_aggregated_book(item_name, 1)
	local cfg = XE.config
	local ref = agg.ref_price
	local ref_round = (ref and ref > 0) and math.max(1, math.floor(ref + 0.5)) or nil
	local top_bid = agg.best_bid
	local low_ask = agg.best_ask
	local trade_count = agg.trade_count or 0
	local min_trades = cfg.vwap_min_trades or 50
	local spread_mult = cfg.orderbook_spread_multiplier or 1.25

	local side = (sess.wiz_action == "buy_order") and "bid" or "ask"
	local spread_plan = XE.build_spread_plan(player_name, item_name, side, qty)
	local spread_cnt = spread_plan and #spread_plan.tiers or 1
	local spread_sub = spread_plan
		and string.format("%d orders (%s total)", spread_cnt, XE.format_money(spread_plan.total_value))
		or "Split across orders"

	local hard_floor = XE.get_hard_price_floor(item_name)
	local default_open = math.max(hard_floor, 5)
	local cards = {}
	if sess.wiz_action == "buy_order" then
		local base_bid = math.max(hard_floor, top_bid or ref_round or low_ask or default_open)
		local same_p = base_bid
		local plus_p = base_bid + 1

		cards[1] = {
			is_spread = false,
			price = same_p,
			title = top_bid and "Same as Top Bid" or "Standard Bid",
			sub = XE.format_money(same_p) .. " each",
			icon = "xd_economy_icon_buy.png",
		}
		cards[2] = {
			is_spread = false,
			price = plus_p,
			title = top_bid and "Top Bid + 1" or "Priority Bid",
			sub = XE.format_money(plus_p) .. " each",
			icon = "xd_economy_icon_sell.png",
		}
		cards[3] = {
			is_spread = true,
			price = same_p,
			title = "Spread Orders",
			sub = spread_sub,
			icon = "xd_economy_icon_order.png",
		}
	else
		local base_ask = math.max(hard_floor, low_ask or ref_round or top_bid or default_open)
		local same_p  = base_ask
		local under_p = math.max(hard_floor, base_ask - 1)

		cards[1] = {
			is_spread = false,
			price = same_p,
			title = low_ask and "Same as Best Sell" or "Standard Ask",
			sub = XE.format_money(same_p) .. " each",
			icon = "xd_economy_icon_sell.png",
		}
		cards[2] = {
			is_spread = false,
			price = under_p,
			title = low_ask and "Best Sell - 1" or "Quick-Sale Ask",
			sub = XE.format_money(under_p) .. " each",
			icon = "xd_economy_icon_buy.png",
		}
		cards[3] = {
			is_spread = true,
			price = same_p,
			title = "Spread Orders",
			sub = spread_sub,
			icon = "xd_economy_icon_order.png",
		}
	end
	sess.price_cards_cache = cards

	local card_styles = {
		{ border = "#0284C7", face = "#142D47", accent = "#38BDF8", sub_col = "#BAE6FD" },
		{ border = "#059669", face = "#12342B", accent = "#34D399", sub_col = "#A7F3D0" },
		{ border = "#7C3AED", face = "#271D47", accent = "#A78BFA", sub_col = "#DDD6FE" },
	}

	local band_hint
	if trade_count >= min_trades and ref and ref > 0 then
		local patch_active = cfg.patch_override_active == true
		local active_mult = patch_active and (cfg.patch_override_multiplier or 15.0) or (cfg.price_band_multiplier or 2.0)
		local vwap_floor = math.max(hard_floor, math.floor(ref / active_mult))
		local vwap_cap = math.max(hard_floor, math.ceil(ref * active_mult))
		local patch_tag = patch_active and " [PATCH]" or ""
		band_hint = string.format("Custom Unit Price (VWAP %s: %s - %s%s  |  Book Limit: %sx):",
			XE.format_money(ref_round), XE.format_money(vwap_floor), XE.format_money(vwap_cap),
			patch_tag, format_mult(spread_mult))
	elseif hard_floor > 1 then
		band_hint = string.format("Custom Unit Price (Price Discovery %d/%d  |  Floor: %s  |  Book: %sx):",
			trade_count, min_trades, XE.format_money(hard_floor), format_mult(spread_mult))
	else
		band_hint = string.format("Custom Unit Price (Price Discovery %d/%d trades  |  Book Limit: %sx):",
			trade_count, min_trades, format_mult(spread_mult))
	end

	local parts = {
		"style[btn_back_to_qty;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
		"button[0.45,1.28;2.00,0.86;btn_back_to_qty;< Back]",
	}

	draw_horiz_card(parts, {
		x = 4.30, y = 1.22, w = 6.20, h = 1.40,
		border = "#FBBF24", face = "#18263C", accent = "#FBBF24",
		item_icon = item_name,
		title = qty .. "x " .. label,
		sub = "Choose Price Strategy",
		sub_color = "#FDE68A",
	})

	local xs = { 1.45, 5.58, 9.70 }
	for i = 1, 3 do
		local st = card_styles[i]
		draw_square_card(parts, {
			x = xs[i], y = 3.40, w = 3.65, h = 2.72,
			border = st.border, face = st.face, accent = st.accent,
			tex_icon = cards[i].icon, icon_size = 0.96,
			title = cards[i].title,
			sub = cards[i].sub,
			sub_color = st.sub_col,
			btn_name = "pcard_" .. i,
			tooltip = cards[i].title .. " — " .. cards[i].sub,
		})
	end

	table.insert(parts, "box[1.45,6.75;11.90,2.30;#2B3D59]")
	table.insert(parts, "box[1.49,6.79;11.82,2.22;#172438]")
	table.insert(parts, "box[1.45,6.75;11.90,0.08;#34D399]")
	table.insert(parts, string.format("label[1.82,7.38;%s]", F(band_hint)))
	table.insert(parts, string.format("field[1.82,7.84;6.10,0.80;wiz_custom_price;;%s]", F(sess.wiz_custom_price)))
	table.insert(parts, "field_close_on_enter[wiz_custom_price;false]")

	draw_horiz_card(parts, {
		x = 8.20, y = 7.80, w = 4.80, h = 0.88,
		border = "#059669", face = "#12352C", accent = "#34D399",
		tex_icon = "xd_economy_icon_order.png",
		title = "Review Order >",
		btn_name = "btn_price_custom",
	})

	return table.concat(parts)
end

local function evaluate_market_review(player_name, sess)
	local item_name = sess.selected_item
	local label = XE.get_item_label(item_name)
	local act = sess.wiz_action
	local qty = sess.wiz_qty
	local price = sess.wiz_price
	local bal = XE.get_balance(player_name)
	local player = core.get_player_by_name(player_name)
	local held = XE.count_fungible_in_inventory(player, item_name)
	local max_q = XE.get_max_tx_qty(item_name)

	local lines = {}
	local block_reason = sess.review_override_err
	sess.review_override_err = nil

	local ok, err = XE.check_player_eligible(player_name)
	if not ok and not block_reason then block_reason = err end

	if qty < 1 or qty > max_q then
		block_reason = block_reason or ("Max " .. max_q .. " Items (32 Stacks)")
	end

	if sess.wiz_is_spread and (act == "buy_order" or act == "sell_offer") then
		local side = (act == "buy_order") and "bid" or "ask"
		local plan, perr = XE.build_spread_plan(player_name, item_name, side, qty)
		if not plan then
			block_reason = block_reason or (perr or "Invalid Spread Plan")
			table.insert(lines, "Spread Plan Error: " .. tostring(perr))
		else
			local split_parts = {}
			for _, t in ipairs(plan.tiers) do
				table.insert(split_parts, string.format("%dx @ %s", t.qty, XE.format_money(t.price)))
				if not block_reason then
					local pok, perr_p = XE.validate_order_price(item_name, side, t.price)
					if not pok then
						block_reason = perr_p
					end
				end
			end
			local mode_lbl = (side == "bid") and "Spread Buy Orders" or "Spread Sell Orders"
			table.insert(lines, string.format("Strategy:      %s (%d Orders, %dx Total, 24h Expiry)", mode_lbl, #plan.tiers, plan.total_qty))
			table.insert(lines, "Order Ladder:  " .. table.concat(split_parts, "   |   "))

			if plan.free_slots < #plan.tiers and not block_reason then
				block_reason = string.format("Need %d Free Order Slots (Have %d)", #plan.tiers, plan.free_slots)
			end
			local vok, verr = XE.check_daily_volume(player_name, plan.total_value)
			if not vok and not block_reason then block_reason = verr end

			if side == "bid" then
				table.insert(lines, string.format("Total Escrow:  %s", XE.format_money(plan.total_value)))
				table.insert(lines, string.format("Your Balance:  %s", XE.format_money(bal)))
				if bal < plan.total_value and not block_reason then
					block_reason = string.format("Insufficient Funds (Need %s, Have %s)",
						XE.format_money(plan.total_value), XE.format_money(bal))
				end
			else
				local est_tax = math.floor(plan.total_value * XE.config.exchange_tax_rate)
				table.insert(lines, string.format("Est. Payout:   +%s (after %.1f%% tax)",
					XE.format_money(math.max(0, plan.total_value - est_tax)), XE.config.exchange_tax_rate * 100))
				table.insert(lines, string.format("In Inventory:  %dx clean  (Expires in 24h if unfilled)", held))
				if held < plan.total_qty and not block_reason then
					block_reason = string.format("Not Enough Items (Have %dx, Need %dx)", held, plan.total_qty)
				end
			end
		end
		return lines, block_reason
	end

	if act == "insta_buy" then
		local prev = XE.preview_instant_buy(player_name, item_name, qty)
		if prev.fillable <= 0 then
			block_reason = block_reason or (prev.reason or "No Sell Orders Available")
			table.insert(lines, "Action:  Insta Buy")
			table.insert(lines, "Item:    " .. label)
			table.insert(lines, "Status:  " .. (prev.reason or "No Sell Orders currently available."))
		else
			table.insert(lines, string.format("Action:        Insta Buy (%dx %s)", prev.fillable, label))
			table.insert(lines, string.format("Avg Price:     %s each", XE.format_money(math.floor(prev.total_cost / prev.fillable + 0.5))))
			table.insert(lines, string.format("Total Cost:    %s", XE.format_money(prev.total_cost)))
			table.insert(lines, string.format("Your Balance:  %s", XE.format_money(bal)))
			local vok, verr = XE.check_daily_volume(player_name, prev.total_cost)
			if not vok and not block_reason then block_reason = verr end
			if bal < prev.total_cost and not block_reason then
				block_reason = string.format("Insufficient Funds (Need %s, Have %s)",
					XE.format_money(prev.total_cost), XE.format_money(bal))
			end
		end

	elseif act == "insta_sell" then
		local prev = XE.preview_instant_sell(player_name, item_name, qty)
		if prev.fillable <= 0 then
			block_reason = block_reason or (prev.reason or "No Buy Orders Available")
			table.insert(lines, "Action:  Insta Sell")
			table.insert(lines, "Item:    " .. label)
			table.insert(lines, "Status:  " .. (prev.reason or "No Buy Orders available."))
		else
			table.insert(lines, string.format("Action:        Insta Sell (%dx %s)", prev.fillable, label))
			table.insert(lines, string.format("Gross Value:   %s", XE.format_money(prev.gross)))
			table.insert(lines, string.format("Market Tax:    -%s", XE.format_money(prev.tax)))
			table.insert(lines, string.format("Net Payout:    +%s", XE.format_money(prev.net)))
			local vok, verr = XE.check_daily_volume(player_name, prev.gross)
			if not vok and not block_reason then block_reason = verr end
		end

	elseif act == "buy_order" then
		local total = qty * price
		local agg = XE.get_aggregated_book(item_name, 1)
		table.insert(lines, string.format("Action:        Create Buy Order (%dx %s)", qty, label))
		table.insert(lines, string.format("Unit Bid:      %s each", XE.format_money(price)))
		table.insert(lines, string.format("Total Escrow:  %s  (Expires in 24h if unfilled)", XE.format_money(total)))
		table.insert(lines, string.format("Your Balance:  %s", XE.format_money(bal)))
		if agg.best_ask and price >= agg.best_ask then
			table.insert(lines, "Auto-Match:    Matches existing Sell Order — fulfills immediately!")
		end
		local cok, cerr = XE.validate_order_price(item_name, "buy", price)
		if not cok and not block_reason then block_reason = cerr end
		if XE.count_player_orders(player_name) >= XE.config.max_orders_per_player and not block_reason then
			block_reason = "Max Active Orders Reached (" .. XE.config.max_orders_per_player .. ")"
		end
		local vok, verr = XE.check_daily_volume(player_name, total)
		if not vok and not block_reason then block_reason = verr end
		if bal < total and not block_reason then
			block_reason = string.format("Insufficient Funds (Need %s, Have %s)",
				XE.format_money(total), XE.format_money(bal))
		end

	elseif act == "sell_offer" then
		local gross = qty * price
		local est_tax = math.floor(gross * XE.config.exchange_tax_rate)
		local agg = XE.get_aggregated_book(item_name, 1)
		table.insert(lines, string.format("Action:        Create Sell Order (%dx %s)", qty, label))
		table.insert(lines, string.format("Asking Price:  %s each", XE.format_money(price)))
		table.insert(lines, string.format("Est. Payout:   +%s (after %.1f%% tax)",
			XE.format_money(math.max(0, gross - est_tax)), XE.config.exchange_tax_rate * 100))
		table.insert(lines, string.format("In Inventory:  %dx clean  (Expires in 24h if unfilled)", held))
		if agg.best_bid and price <= agg.best_bid then
			table.insert(lines, "Auto-Match:    Matches existing Buy Order — fulfills immediately!")
		end
		local cok, cerr = XE.validate_order_price(item_name, "sell", price)
		if not cok and not block_reason then block_reason = cerr end
		if XE.count_player_orders(player_name) >= XE.config.max_orders_per_player and not block_reason then
			block_reason = "Max Active Orders Reached (" .. XE.config.max_orders_per_player .. ")"
		end
		local vok, verr = XE.check_daily_volume(player_name, gross)
		if not vok and not block_reason then block_reason = verr end
		if held < qty and not block_reason then
			block_reason = string.format("Not Enough Items (Have %dx, Need %dx)", held, qty)
		end
	end

	return lines, block_reason
end

local function build_mkt_review_step(player_name, sess)
	local item_name = sess.selected_item
	local label = XE.get_item_label(item_name)
	local act_title = sess.wiz_is_spread
		and ((sess.wiz_action == "buy_order") and "Spread Buy Orders" or "Spread Sell Orders")
		or (ACTION_TITLES[sess.wiz_action] or "Order")
	local lines, block_reason = evaluate_market_review(player_name, sess)

	local parts = {
		"style[btn_back_from_review;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
		"button[0.45,1.28;2.00,0.86;btn_back_from_review;< Back]",
		"style[btn_back_to_item;bgcolor=#2A1E2E;textcolor=#FCA5A5;border=false]",
		"button[2.60,1.28;1.50,0.86;btn_back_to_item;Cancel]",
	}

	draw_horiz_card(parts, {
		x = 4.30, y = 1.18, w = 6.20, h = 1.40,
		border = "#38BDF8", face = "#18263C", accent = "#38BDF8",
		item_icon = item_name,
		title = label,
		sub = "Review: " .. act_title,
	})

	table.insert(parts, "box[2.20,2.92;10.40,4.95;#2B3D59]")
	table.insert(parts, "box[2.24,2.96;10.32,4.87;#162235]")
	table.insert(parts, "box[2.20,2.92;10.40,0.08;#38BDF8]")
	table.insert(parts, string.format("textarea[2.58,3.26;9.64,4.28;;%s;]", F(table.concat(lines, "\n\n"))))

	if block_reason then
		table.insert(parts, "style[btn_review_blocked;bgcolor=#991B1B;textcolor=#FFFFFF;border=false]")
		table.insert(parts, string.format("button[2.20,8.25;10.40,1.50;btn_review_blocked;%s]", F(fit_em(block_reason, 52))))
	else
		draw_horiz_card(parts, {
			x = 2.20, y = 8.25, w = 10.40, h = 1.50,
			border = "#10B981", face = "#065F46", accent = "#34D399",
			item_icon = item_name,
			title = "Confirm " .. act_title,
			sub = "Click anywhere on this card to submit",
			sub_color = "#A7F3D0",
			btn_name = "btn_wiz_execute",
		})
	end

	return table.concat(parts)
end

local function build_orders_escrow_tab(player_name, sess, is_auction_view)
	XE.ensure_player(player_name)
	local esc = XE.state.escrow[player_name]
	local item_lines = {}
	for i, istr in ipairs(esc.items) do
		local st = ItemStack(istr)
		local t, _ = XE.describe_unique_stack(st)
		table.insert(item_lines, i .. ". " .. t)
	end
	if #item_lines == 0 then
		table.insert(item_lines, "(No unclaimed items in Escrow)")
	end

	local parts = {}

	if is_auction_view then
		local my_aucs = XE.query_auctions("", "mine", "all", 1, player_name)
		sess.my_orders_cache = my_aucs
		local rows = {}
		local sel_idx = 0
		for i, auc in ipairs(my_aucs) do
			local role = (auc.seller == player_name) and "SELLER" or "BIDDER"
			local pval = (auc.mode == "buyout") and auc.price or (auc.current_bid or auc.price)
			table.insert(rows, string.format("%s,%s,%s,%s",
				role, F(fit_em(auc.title, 18)), F(XE.format_money(pval)), F(XE.format_time_left(auc.expires_at))))
			if auc.id == sess.selected_auc_id then
				sel_idx = i
			end
		end
		if sel_idx == 0 and my_aucs[1] then
			sel_idx = 1
			sess.selected_auc_id = my_aucs[1].id
		end

		table.insert(parts, "box[0.35,1.25;7.65,9.20;#2B3D59]")
		table.insert(parts, "box[0.39,1.29;7.57,9.12;#162235]")
		table.insert(parts, "box[0.35,1.25;7.65,0.08;#FBBF24]")
		table.insert(parts, string.format("label[0.60,1.68;%s]",
			F(string.format("My Active Auctions & Bids (%d)", #my_aucs))))
		table.insert(parts, "tableoptions[background=#111B2B;border=false;highlight=#1E3A5F]")
		table.insert(parts, "tablecolumns[text;text;text,align=right;text,align=right]")
		table.insert(parts, string.format("table[0.60,2.04;7.15,7.00;tbl_my_aucs;Role,Item,Price,Left%s;%d]",
			(#rows > 0 and ("," .. table.concat(rows, ",")) or ""),
			sel_idx > 0 and (sel_idx + 1) or 1
		))
		table.insert(parts, "style[btn_cancel_sel_auc;bgcolor=#991B1B;textcolor=#FFFFFF;border=false]")
		table.insert(parts, "button[0.60,9.32;7.15,0.90;btn_cancel_sel_auc;Cancel Selected Unbid Listing]")
	else
		local my_orders = {}
		for _, ord in pairs(XE.state.orders_by_id) do
			if ord.owner == player_name and ord.qty > 0 then
				table.insert(my_orders, ord)
			end
		end
		table.sort(my_orders, function(a, b) return a.id > b.id end)
		sess.my_orders_cache = my_orders

		local ord_rows = {}
		local sel_idx = 0
		local lifetime = XE.config.market_order_lifetime_seconds or 86400
		for i, ord in ipairs(my_orders) do
			local side_str = (ord.side == "bid") and "#6EE7B7,BUY" or "#FCA5A5,SELL"
			local exp = ord.expires_at or ((ord.created_at or os.time()) + lifetime)
			table.insert(ord_rows, string.format("%s,#%d,%s,%dx,%s,%s",
				side_str, ord.id, F(fit_em(XE.get_item_label(ord.item_name), 13)),
				ord.qty, F(XE.format_money(ord.price)), F(XE.format_time_left(exp))))
			if ord.id == sess.selected_my_order_id then
				sel_idx = i
			end
		end
		if sel_idx == 0 and my_orders[1] then
			sel_idx = 1
			sess.selected_my_order_id = my_orders[1].id
		end

		table.insert(parts, "box[0.35,1.25;7.65,9.20;#2B3D59]")
		table.insert(parts, "box[0.39,1.29;7.57,9.12;#162235]")
		table.insert(parts, "box[0.35,1.25;7.65,0.08;#38BDF8]")
		table.insert(parts, string.format("label[0.60,1.68;%s]",
			F(string.format("My Active Orders (%d / %d  •  24h Max)", #my_orders, XE.config.max_orders_per_player))))
		table.insert(parts, "tableoptions[background=#111B2B;border=false;highlight=#1E3A5F]")
		table.insert(parts, "tablecolumns[color;text;text;text;text,align=right;text,align=right;text,align=right]")
		table.insert(parts, string.format("table[0.60,2.04;7.15,7.00;tbl_my_orders;#93C5FD,Type,ID,Item,Qty,Unit,Left%s;%d]",
			(#ord_rows > 0 and ("," .. table.concat(ord_rows, ",")) or ""),
			sel_idx > 0 and (sel_idx + 1) or 1
		))
		table.insert(parts, "style[btn_cancel_my_order;bgcolor=#991B1B;textcolor=#FFFFFF;border=false]")
		table.insert(parts, "button[0.60,9.32;7.15,0.90;btn_cancel_my_order;Cancel Selected Order & Refund]")
	end

	local has_esc = (esc.credits > 0) or (#esc.items > 0)
	table.insert(parts, "box[8.25,1.25;6.20,9.20;#2B3D59]")
	table.insert(parts, "box[8.29,1.29;6.12,9.12;#162235]")
	table.insert(parts, "box[8.25,1.25;6.20,0.08;#34D399]")
	table.insert(parts, "label[8.52,1.68;Escrow Vault]")
	table.insert(parts, string.format("label[8.52,2.14;%s]",
		F(string.format("Money: %s   |   Items: %d", XE.format_money(esc.credits), #esc.items))))
	table.insert(parts, string.format("textarea[8.52,2.56;5.66,6.35;;%s;]", F(table.concat(item_lines, "\n"))))

	draw_horiz_card(parts, {
		x = 8.52, y = 9.18, w = 5.66, h = 1.04,
		border = has_esc and "#10B981" or "#283A57",
		face   = has_esc and "#065F46" or "#1B2940",
		accent = has_esc and "#34D399" or "#64748B",
		tex_icon = "xd_economy_icon_sell.png",
		title = has_esc
			and string.format("Claim Escrow (%s + %d)", XE.format_money(esc.credits), #esc.items)
			or "Escrow Vault Empty",
		btn_name = "btn_claim_escrow",
	})

	return table.concat(parts)
end

local function build_transactions_tab(player_name)
	XE.ensure_player(player_name)
	local txs = XE.state.transactions[player_name] or {}
	local rows = {}
	for i, tx in ipairs(txs) do
		if i > XE.config.max_transactions_history then
			break
		end
		table.insert(rows, string.format("#%d,%s,%s,%s,%dx,%s",
			i, F(tx.time or "-"), F(tx.kind or "TRADE"),
			F(fit_em(tx.item or "Item", 26)), tx.qty or 1, F(XE.format_money(tx.amount or 0))))
	end
	if #rows == 0 then
		table.insert(rows, "-,-,NONE,No transactions recorded yet,0,0")
	end

	return table.concat({
		"box[0.35,1.25;14.10,9.20;#2B3D59]",
		"box[0.39,1.29;14.02,9.12;#162235]",
		"box[0.35,1.25;14.10,0.08;#A78BFA]",
		string.format("label[0.65,1.68;%s]",
			F(string.format("Recent Transactions (Showing %d / %d Max)", #txs, XE.config.max_transactions_history))),
		"tableoptions[background=#111B2B;border=false;highlight=#1E3A5F]",
		"tablecolumns[text;text;text;text;text,align=right;text,align=right]",
		string.format("table[0.65,2.06;13.50,8.10;tbl_txs;#,Time,Type,Item,Qty,Total,%s;0]",
			table.concat(rows, ",")),
	})
end

function XE.show_market_ui(player_name, origin_pos)
	local player = core.get_player_by_name(player_name)
	if not player then return end
	refresh_live_stock()

	local sess = get_session(player_name)
	sess.active_form = FORM_MARKET
	if origin_pos then
		sess.access_pos = vector.new(origin_pos)
	end

	local chrome = build_top_chrome(
		player_name,
		"Market",
		"#38BDF8",
		"Market,Orders & Escrow,Transactions",
		sess.mkt_tab,
		"btn_trade_held",
		"Trade Held",
		"xd_economy_icon_sell.png"
	)

	local body
	if sess.mkt_tab == 2 then
		body = build_orders_escrow_tab(player_name, sess, false)
	elseif sess.mkt_tab == 3 then
		body = build_transactions_tab(player_name)
	else
		if sess.mkt_step == "items" then
			body = build_mkt_frame2_items(player_name, sess, false)
		elseif sess.mkt_step == "search" then
			body = build_mkt_frame2_items(player_name, sess, true)
		elseif sess.mkt_step == "item" then
			body = build_mkt_frame3_item(player_name, sess)
		elseif sess.mkt_step == "qty" then
			body = build_mkt_frame4_qty(player_name, sess)
		elseif sess.mkt_step == "price" then
			body = build_mkt_frame4_price(player_name, sess)
		elseif sess.mkt_step == "review" then
			body = build_mkt_review_step(player_name, sess)
		else
			sess.mkt_step = "subcats"
			body = build_mkt_frame1_subcats(player_name, sess)
		end
	end

	core.show_formspec(player_name, FORM_MARKET, chrome .. body)
end

local FILTER_KEYS = { "all", "buyout", "bid" }

local function build_auc_browse(player_name, sess, is_search)
	local filter_key = FILTER_KEYS[sess.auc_filter_idx] or "all"
	local query = is_search and sess.auc_search or ""
	local cat_id = is_search and "all" or sess.auc_cat
	local auctions = XE.query_auctions(query, cat_id, filter_key, sess.auc_sort_idx, player_name)
	local cat_accent, _ = find_cat_accent(XE.AUCTION_CATEGORIES, sess.auc_cat)

	local total_pages = math.max(1, math.ceil(#auctions / AUCTIONS_PER_PAGE))
	if sess.auc_page > total_pages then sess.auc_page = total_pages end
	if sess.auc_page < 1 then sess.auc_page = 1 end

	local parts = {
		build_left_sidebar(XE.AUCTION_CATEGORIES, XE.catalog_index.auc_cat_icons, sess.auc_cat, "acat_", true, is_search),
	}

	if is_search then
		table.insert(parts, "box[3.96,1.20;10.50,1.08;#2B3D59]")
		table.insert(parts, "box[4.00,1.24;10.42,1.00;#182438]")
		table.insert(parts, "image[4.16,1.40;0.66,0.66;xd_economy_icon_search.png]")
		table.insert(parts, string.format("field[4.98,1.40;4.60,0.68;auc_search;;%s]", F(sess.auc_search)))
		table.insert(parts, "field_close_on_enter[auc_search;false]")
		table.insert(parts, "style[btn_auc_search;bgcolor=#D97706;textcolor=#FFFFFF;border=false]")
		table.insert(parts, "button[9.72,1.40;1.75,0.68;btn_auc_search;Search]")
		table.insert(parts, string.format("dropdown[11.62,1.40;2.70,0.68;auc_sort;Ending Soon,Low Price,High Price,Newest;%d;true]",
			sess.auc_sort_idx))
	else
		table.insert(parts, string.format("dropdown[3.96,1.26;3.40,0.74;auc_filter;All Modes,Buyout Only,Bids Only;%d;true]",
			sess.auc_filter_idx))
		table.insert(parts, string.format("dropdown[11.06,1.26;3.40,0.74;auc_sort;Ending Soon,Low Price,High Price,Newest;%d;true]",
			sess.auc_sort_idx))
	end

	sess.auction_page_cache = {}
	local start_i = (sess.auc_page - 1) * AUCTIONS_PER_PAGE + 1
	local end_i = math.min(#auctions, start_i + AUCTIONS_PER_PAGE - 1)

	if #auctions == 0 then
		table.insert(parts, "box[6.20,4.85;6.00,1.45;#18263C]")
		table.insert(parts, "label[6.95,5.58;No Active Auctions in Category]")
	else
		local slot = 0
		for i = start_i, end_i do
			slot = slot + 1
			local auc = auctions[i]
			sess.auction_page_cache[slot] = auc
			local col = (slot - 1) % 2
			local row = math.floor((slot - 1) / 2)
			local cx = 3.96 + col * 5.34
			local cy = 2.40 + row * 1.80

			local pval = (auc.mode == "buyout") and auc.price or (auc.current_bid or auc.price)
			local tag = (auc.mode == "buyout") and "[BIN] " or "[BID] "
			local acc = (auc.mode == "buyout") and "#34D399" or cat_accent
			local tip = string.format("%s\nSeller: %s\nPrice: %s\nEnds: %s",
				auc.title, auc.seller, XE.format_money(pval), XE.format_time_left(auc.expires_at))

			draw_horiz_card(parts, {
				x = cx, y = cy, w = 5.16, h = 1.64,
				border = "#2B3D59", face = "#19263C", accent = acc,
				item_icon = auc.item_name,
				title = tag .. auc.title,
				sub = XE.format_money(pval) .. "  •  " .. XE.format_time_left(auc.expires_at),
				sub_color = (auc.mode == "buyout") and "#6EE7B7" or "#FDE68A",
				btn_name = "acard_" .. slot,
				tooltip = tip,
			})
		end
	end

	if total_pages > 1 then
		table.insert(parts, "style[btn_apage_prev;bgcolor=#1E314D;textcolor=#F8FAFC;border=false]")
		table.insert(parts, "button[3.96,9.74;2.20,0.80;btn_apage_prev;< Prev]")
		table.insert(parts, string.format("label[8.30,10.14;%s]",
			F(string.format("Page %d / %d", sess.auc_page, total_pages))))
		table.insert(parts, "style[btn_apage_next;bgcolor=#1E314D;textcolor=#F8FAFC;border=false]")
		table.insert(parts, "button[12.24,9.74;2.20,0.80;btn_apage_next;Next >]")
	end

	return table.concat(parts)
end

local function build_auc_inspect(player_name, sess)
	local auc = sess.selected_auc_id and XE.state.auctions[sess.selected_auc_id]
	if not auc then
		sess.auc_step = "browse"
		return build_auc_browse(player_name, sess, false)
	end

	local bal = XE.get_balance(player_name)
	local override_err = sess.inspect_override_err
	sess.inspect_override_err = nil

	local parts = {
		"style[btn_auc_back;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
		"button[0.45,1.28;2.00,0.86;btn_auc_back;< Back]",
	}

	draw_horiz_card(parts, {
		x = 4.20, y = 1.18, w = 6.40, h = 1.40,
		border = "#FBBF24", face = "#18263C", accent = "#FBBF24",
		item_icon = auc.item_name,
		title = auc.title,
		sub = "Seller: " .. auc.seller .. " | " .. XE.format_time_left(auc.expires_at),
		sub_color = "#FDE68A",
	})

	table.insert(parts, "box[2.20,2.88;10.40,2.45;#2B3D59]")
	table.insert(parts, "box[2.24,2.92;10.32,2.37;#162235]")
	table.insert(parts, string.format("textarea[2.54,3.14;9.72,1.95;;%s;]",
		F("Details:\n" .. ((auc.details ~= "") and auc.details or "Mint Condition"))))

	if auc.mode == "buyout" then
		local block_msg = override_err
		if not block_msg and bal < auc.price then
			block_msg = string.format("Insufficient Funds (Need %s, Have %s)",
				XE.format_money(auc.price), XE.format_money(bal))
		end

		if block_msg then
			table.insert(parts, "style[btn_auc_blocked;bgcolor=#991B1B;textcolor=#FFFFFF;border=false]")
			table.insert(parts, string.format("button[2.20,5.78;10.40,1.42;btn_auc_blocked;%s]", F(fit_em(block_msg, 52))))
		else
			draw_horiz_card(parts, {
				x = 2.20, y = 5.78, w = 10.40, h = 1.42,
				border = "#10B981", face = "#065F46", accent = "#34D399",
				item_icon = auc.item_name,
				title = "Confirm Buyout (" .. XE.format_money(auc.price) .. ")",
				sub = "Click to purchase immediately",
				sub_color = "#A7F3D0",
				btn_name = "btn_buyout",
			})
		end

		if auc.seller == player_name then
			table.insert(parts, "style[btn_cancel_auc;bgcolor=#991B1B;textcolor=#FFFFFF;border=false]")
			table.insert(parts, "button[2.20,7.55;10.40,1.08;btn_cancel_auc;Cancel My Listing]")
		end
	else
		if auc.seller == player_name then
			local block_msg = override_err or "Cannot Bid on Your Own Auction"
			table.insert(parts, "style[btn_auc_blocked;bgcolor=#991B1B;textcolor=#FFFFFF;border=false]")
			table.insert(parts, string.format("button[2.20,5.78;10.40,1.42;btn_auc_blocked;%s]", F(fit_em(block_msg, 52))))
			if auc.high_bidder == nil then
				table.insert(parts, "style[btn_cancel_auc;bgcolor=#991B1B;textcolor=#FFFFFF;border=false]")
				table.insert(parts, "button[2.20,7.55;10.40,1.08;btn_cancel_auc;Cancel My Listing]")
			else
				draw_horiz_card(parts, {
					x = 2.20, y = 7.55, w = 10.40, h = 1.25,
					border = "#2B3D59", face = "#18263C", accent = "#FBBF24",
					tex_icon = "xd_economy_icon_order.png",
					title = "Current High Bid: " .. XE.format_money(auc.current_bid or auc.price),
					sub = "High Bidder: " .. tostring(auc.high_bidder) .. " (Bids Placed — Cannot Cancel)",
					sub_color = "#FDE68A",
				})
			end
		else
			local min_bid = XE.get_min_next_bid(auc)
			local bid10 = math.max(min_bid + 5, math.ceil(min_bid * 1.10))
			local bid25 = math.max(bid10 + 10, math.ceil(min_bid * 1.25))
			sess.bid_presets_cache = { min_bid, bid10, bid25 }

			local titles = { "Min Bid", "Bid +10%", "Bid +25%" }
			for idx, bval in ipairs(sess.bid_presets_cache) do
				local bx = 2.20 + (idx - 1) * 3.55
				local charge = (auc.high_bidder == player_name) and (bval - (auc.current_bid or 0)) or bval
				local bname = "bcard_" .. idx
				if bal < charge then
					draw_square_card(parts, {
						x = bx, y = 5.56, w = 3.30, h = 2.02,
						border = "#991B1B", face = "#45151C", accent = "#FB7185",
						tex_icon = "xd_economy_icon_sell.png", icon_size = 0.68,
						title = "No Funds",
						sub = XE.format_money(bval),
						sub_color = "#FCA5A5",
						btn_name = bname,
						tooltip = "Insufficient Funds — Need " .. XE.format_money(charge),
					})
				else
					draw_square_card(parts, {
						x = bx, y = 5.56, w = 3.30, h = 2.02,
						border = (idx == 1) and "#10B981" or "#0284C7",
						face   = (idx == 1) and "#12342B" or "#142D47",
						accent = (idx == 1) and "#34D399" or "#38BDF8",
						tex_icon = "xd_economy_icon_sell.png", icon_size = 0.68,
						title = titles[idx],
						sub = XE.format_money(bval),
						btn_name = bname,
					})
				end
			end

			table.insert(parts, "box[2.20,7.88;10.40,1.82;#2B3D59]")
			table.insert(parts, "box[2.24,7.92;10.32,1.74;#172438]")
			table.insert(parts, "label[2.54,8.76;Custom Bid:]")
			table.insert(parts, string.format("field[4.40,8.38;3.60,0.76;bid_custom;;%s]",
				F(sess.bid_custom ~= "" and sess.bid_custom or tostring(min_bid))))
			table.insert(parts, "field_close_on_enter[bid_custom;false]")

			local custom_lbl = override_err and fit_em(override_err, 20) or "Place Bid >"
			local custom_bg = override_err and "#991B1B" or "#2563EB"
			table.insert(parts, string.format("style[btn_bid_custom;bgcolor=%s;textcolor=#FFFFFF;border=false]", custom_bg))
			table.insert(parts, string.format("button[8.25,8.38;4.00,0.76;btn_bid_custom;%s]", F(custom_lbl)))
		end
	end

	return table.concat(parts)
end

local function build_auc_list_wizard(player_name, sess)
	local player = core.get_player_by_name(player_name)
	local wielded = player and player:get_wielded_item()
	local ok, err = XE.can_list_on_showcase(wielded)

	if not ok then
		return table.concat({
			"style[btn_auc_back;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
			"button[0.45,1.28;2.00,0.86;btn_auc_back;< Back]",
			"box[3.40,4.00;8.00,2.50;#2B3D59]",
			"box[3.44,4.04;7.92,2.42;#172438]",
			string.format("label[3.90,4.90;%s]", F(fit_em("Cannot List Held Item: " .. (err or "Hold Unique Gear"), 42))),
			"style[btn_auc_back2;bgcolor=#2563EB;textcolor=#FFFFFF;border=false]",
			"button[5.00,5.50;4.80,0.76;btn_auc_back;Return to Auctions]",
		})
	end

	local title, details = XE.describe_unique_stack(wielded)

	if sess.auc_step == "list_mode" then
		sess.expected_list_itemstr = wielded:to_string()
		local parts = {
			"style[btn_auc_back;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
			"button[0.45,1.28;2.00,0.86;btn_auc_back;< Back]",
		}
		draw_horiz_card(parts, {
			x = 4.20, y = 1.22, w = 6.40, h = 1.40,
			border = "#FBBF24", face = "#18263C", accent = "#FBBF24",
			item_icon = wielded:get_name(),
			title = title,
			sub = "Choose Listing Format",
		})
		draw_square_card(parts, {
			x = 2.00, y = 3.60, w = 5.10, h = 2.90,
			border = "#059669", face = "#12342B", accent = "#34D399",
			tex_icon = "xd_economy_icon_buy.png", icon_size = 1.05,
			title = "Fixed Buyout",
			sub = "Instant one-price sale",
			sub_color = "#A7F3D0",
			btn_name = "lmode_buyout",
		})
		draw_square_card(parts, {
			x = 7.70, y = 3.60, w = 5.10, h = 2.90,
			border = "#D97706", face = "#382812", accent = "#FBBF24",
			tex_icon = "xd_economy_icon_clock.png", icon_size = 1.05,
			title = "Timed Auction",
			sub = "Competing player bids",
			sub_color = "#FDE68A",
			btn_name = "lmode_bid",
		})
		return table.concat(parts)

	elseif sess.auc_step == "list_price" then
		local min_floor = XE.get_auction_stack_floor(wielded)
		local p1 = math.max(100, min_floor)
		local p2 = math.max(500, p1 * 2)
		local p3 = math.max(2500, p1 * 5)
		sess.list_price_presets_cache = { p1, p2, p3 }

		local parts = {
			"style[btn_list_back_mode;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
			"button[0.45,1.28;2.00,0.86;btn_list_back_mode;< Back]",
		}
		draw_horiz_card(parts, {
			x = 4.20, y = 1.22, w = 6.40, h = 1.40,
			border = "#FBBF24", face = "#18263C", accent = "#FBBF24",
			item_icon = wielded:get_name(),
			title = title,
			sub = "Select Price / Start Bid",
		})
		local p_presets = {
			{ val = p1, title = XE.format_money(p1), sub = "Fee: " .. XE.format_money(XE.compute_listing_fee(p1)), border = "#0284C7", face = "#142D47", acc = "#38BDF8" },
			{ val = p2, title = XE.format_money(p2), sub = "Fee: " .. XE.format_money(XE.compute_listing_fee(p2)), border = "#059669", face = "#12342B", acc = "#34D399" },
			{ val = p3, title = XE.format_money(p3), sub = "Fee: " .. XE.format_money(XE.compute_listing_fee(p3)), border = "#D97706", face = "#382812", acc = "#FBBF24" },
		}
		local xs = { 1.45, 5.58, 9.70 }
		for i, pp in ipairs(p_presets) do
			draw_square_card(parts, {
				x = xs[i], y = 3.40, w = 3.65, h = 2.72,
				border = pp.border, face = pp.face, accent = pp.acc,
				tex_icon = "xd_economy_icon_sell.png", icon_size = 0.96,
				title = pp.title,
				sub = pp.sub,
				btn_name = "lprice_idx_" .. i,
			})
		end
		table.insert(parts, "box[1.45,6.75;11.90,2.30;#2B3D59]")
		table.insert(parts, "box[1.49,6.79;11.82,2.22;#172438]")
		table.insert(parts, string.format("label[1.82,7.38;%s]",
			F(string.format("Custom Price (Min %s):", XE.format_money(min_floor)))))
		table.insert(parts, string.format("field[1.82,7.84;6.10,0.80;list_custom_price;;%s]", F(sess.list_custom_price)))
		table.insert(parts, "field_close_on_enter[list_custom_price;false]")
		draw_horiz_card(parts, {
			x = 8.20, y = 7.80, w = 4.80, h = 0.88,
			border = "#059669", face = "#12352C", accent = "#34D399",
			tex_icon = "xd_economy_icon_order.png",
			title = "Continue >",
			btn_name = "btn_list_custom_price",
		})
		return table.concat(parts)

	elseif sess.auc_step == "list_dur" then
		local parts = {
			"style[btn_list_back_price;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
			"button[0.45,1.28;2.00,0.86;btn_list_back_price;< Back]",
		}
		draw_horiz_card(parts, {
			x = 4.20, y = 1.22, w = 6.40, h = 1.40,
			border = "#A78BFA", face = "#18263C", accent = "#A78BFA",
			item_icon = wielded:get_name(),
			title = title,
			sub = "Select Listing Duration",
		})
		for i, d in ipairs(XE.DURATION_PRESETS) do
			local col = (i - 1) % 2
			local row = math.floor((i - 1) / 2)
			local bx = 2.20 + col * 5.45
			local by = 3.25 + row * 2.85
			draw_square_card(parts, {
				x = bx, y = by, w = 4.95, h = 2.48,
				border = "#7C3AED", face = "#241C42", accent = "#A78BFA",
				tex_icon = "xd_economy_icon_clock.png", icon_size = 0.88,
				title = d.label,
				sub = "Click to choose duration",
				sub_color = "#DDD6FE",
				btn_name = "ldur_" .. i,
			})
		end
		return table.concat(parts)

	else
		local preset = XE.DURATION_PRESETS[sess.list_dur_idx] or XE.DURATION_PRESETS[3]
		local fee = XE.compute_listing_fee(sess.list_price)
		local bal = XE.get_balance(player_name)
		local mode_str = (sess.list_mode == "buyout") and "Fixed Buyout" or "Timed Auction"
		local block_msg = sess.list_override_err
		sess.list_override_err = nil

		local min_floor = XE.get_auction_stack_floor(wielded)
		if not block_msg and wielded:to_string() ~= sess.expected_list_itemstr then
			block_msg = "Held Item Changed — Go Back & Re-select"
		end
		if not block_msg and sess.list_price < min_floor then
			block_msg = "Price Floor: Min " .. XE.format_money(min_floor)
		end
		if not block_msg and fee > 0 and bal < fee then
			block_msg = string.format("Insufficient Funds for Fee (Need %s, Have %s)",
				XE.format_money(fee), XE.format_money(bal))
		end

		local summary = table.concat({
			"Item:          " .. title,
			"Traits:        " .. ((details ~= "") and details or "Mint Condition"),
			"Format:        " .. mode_str,
			"Price:         " .. XE.format_money(sess.list_price),
			"Duration:      " .. preset.label,
			"Listing Fee:   " .. XE.format_money(fee),
			"Your Balance:  " .. XE.format_money(bal),
		}, "\n\n")

		local parts = {
			"style[btn_list_back_dur;bgcolor=#1E314D;textcolor=#93C5FD;border=false]",
			"button[0.45,1.28;2.00,0.86;btn_list_back_dur;< Back]",
			"style[btn_auc_back;bgcolor=#2A1E2E;textcolor=#FCA5A5;border=false]",
			"button[2.60,1.28;1.50,0.86;btn_auc_back;Cancel]",
			"box[2.20,2.52;10.40,5.35;#2B3D59]",
			"box[2.24,2.56;10.32,5.27;#162235]",
			"box[2.20,2.52;10.40,0.08;#FBBF24]",
			string.format("textarea[2.58,2.86;9.64,4.68;;%s;]", F(summary)),
		}
		if block_msg then
			table.insert(parts, "style[btn_list_blocked;bgcolor=#991B1B;textcolor=#FFFFFF;border=false]")
			table.insert(parts, string.format("button[2.20,8.25;10.40,1.50;btn_list_blocked;%s]", F(fit_em(block_msg, 52))))
		else
			draw_horiz_card(parts, {
				x = 2.20, y = 8.25, w = 10.40, h = 1.50,
				border = "#10B981", face = "#065F46", accent = "#34D399",
				item_icon = wielded:get_name(),
				title = "Confirm Listing (Fee: " .. XE.format_money(fee) .. ")",
				sub = "Click to publish on Auction",
				sub_color = "#A7F3D0",
				btn_name = "btn_list_execute",
			})
		end
		return table.concat(parts)
	end
end

function XE.show_auction_ui(player_name, origin_pos)
	local player = core.get_player_by_name(player_name)
	if not player then return end
	refresh_live_stock()

	local sess = get_session(player_name)
	sess.active_form = FORM_AUCTION
	if origin_pos then
		sess.access_pos = vector.new(origin_pos)
	end

	local chrome = build_top_chrome(
		player_name,
		"Auction",
		"#FBBF24",
		"Auction,My Listings & Escrow,Transactions",
		sess.auc_tab,
		"btn_list_held",
		"+ List Held",
		"xd_economy_icon_order.png"
	)

	local body
	if sess.auc_tab == 2 then
		body = build_orders_escrow_tab(player_name, sess, true)
	elseif sess.auc_tab == 3 then
		body = build_transactions_tab(player_name)
	else
		if sess.auc_step == "search" then
			body = build_auc_browse(player_name, sess, true)
		elseif sess.auc_step == "inspect" then
			body = build_auc_inspect(player_name, sess)
		elseif sess.auc_step:sub(1, 5) == "list_" then
			body = build_auc_list_wizard(player_name, sess)
		else
			sess.auc_step = "browse"
			body = build_auc_browse(player_name, sess, false)
		end
	end

	core.show_formspec(player_name, FORM_AUCTION, chrome .. body)
end

local function verify_form_access(player, formname, sess)
	if sess.active_form ~= formname then
		return false
	end
	if sess.access_pos and not XE.config.allow_remote_command and not XE.is_admin(player:get_player_name()) then
		local ppos = player:get_pos()
		if not ppos or vector.distance(ppos, sess.access_pos) > XE.config.npc_interact_range then
			return false
		end
	end
	return true
end

local function advance_after_qty(sess, item_name, raw_qty)
	local max_q = XE.get_max_tx_qty(item_name)
	local qty = XE.parse_pos_int(raw_qty, max_q)
	if not qty then
		return false
	end
	sess.wiz_qty = qty
	sess.wiz_is_spread = false
	if sess.wiz_action == "insta_buy" or sess.wiz_action == "insta_sell" then
		sess.mkt_step = "review"
	else
		sess.mkt_step = "price"
	end
	return true
end

core.register_on_player_receive_fields(function(player, formname, fields)
	if not player then return end
	if formname ~= FORM_MARKET and formname ~= FORM_AUCTION then
		return
	end

	local name = player:get_player_name()
	local sess = get_session(name)

	if fields.quit then
		sess.active_form = nil
		sess.access_pos = nil
		return
	end

	if not verify_form_access(player, formname, sess) then
		return
	end

	if formname == FORM_MARKET then
		if fields.mkt_search then sess.mkt_search = fields.mkt_search end
		if fields.wiz_custom_qty then sess.wiz_custom_qty = fields.wiz_custom_qty end
		if fields.wiz_custom_price then sess.wiz_custom_price = fields.wiz_custom_price end

		if fields.xe_tab then
			local t = tonumber(fields.xe_tab) or 1
			if t >= 1 and t <= 3 then
				sess.mkt_tab = t
			end
			XE.show_market_ui(name)
			return
		end

		if fields.btn_refresh then
			XE.show_market_ui(name)
			return
		end

		if fields.btn_trade_held then
			local wielded = player:get_wielded_item()
			if not wielded:is_empty() and XE.is_fungible_commodity(wielded)
				and XE.can_trade_on_order_book(wielded:get_name()) then
				sess.mkt_tab = 1
				sess.selected_item = wielded:get_name()
				sess.mkt_step = "item"
			else
				XE.notify_player(name, "Hold a clean stackable item for /market (or use /auction for unique gear).")
			end
			XE.show_market_ui(name)
			return
		end

		if sess.mkt_tab == 2 then
			if fields.tbl_my_orders then
				local ev = core.explode_table_event(fields.tbl_my_orders)
				if (ev.type == "CHG" or ev.type == "DCL") and ev.row and ev.row > 1 then
					local ord = sess.my_orders_cache[ev.row - 1]
					if ord then
						sess.selected_my_order_id = ord.id
						XE.show_market_ui(name)
						return
					end
				end
			end
			if fields.btn_cancel_my_order and sess.selected_my_order_id then
				if XE.check_action_rate(name) then
					XE.cancel_order(name, sess.selected_my_order_id)
					sess.selected_my_order_id = nil
				end
				XE.show_market_ui(name)
				return
			elseif fields.btn_claim_escrow then
				if XE.check_action_rate(name) then
					XE.claim_escrow(name)
				end
				XE.show_market_ui(name)
				return
			end
			return
		end

		for _, cat in ipairs(XE.MARKET_CATEGORIES) do
			if fields["mcat_" .. cat.id] then
				sess.mkt_cat = cat.id
				sess.mkt_page = 1
				sess.mkt_step = "subcats"
				XE.show_market_ui(name)
				return
			end
		end

		if fields.btn_side_search then
			sess.mkt_step = "search"
			sess.mkt_page = 1
			XE.show_market_ui(name)
			return
		elseif fields.btn_do_search or fields.key_enter_field == "mkt_search" then
			sess.mkt_step = "search"
			sess.mkt_page = 1
			XE.show_market_ui(name)
			return
		elseif fields.btn_back_subcats then
			sess.mkt_step = "subcats"
			XE.show_market_ui(name)
			return
		end

		for i = 1, SUBCATS_PER_PAGE do
			if fields["msub_" .. i] then
				local sc = sess.subcat_cache[i]
				if sc then
					sess.mkt_sub = sc.id
					sess.mkt_sub_label = sc.label
					sess.mkt_page = 1
					sess.mkt_step = "items"
					XE.show_market_ui(name)
					return
				end
			end
		end

		if fields.btn_mpage_prev then
			sess.mkt_page = math.max(1, sess.mkt_page - 1)
			XE.show_market_ui(name)
			return
		elseif fields.btn_mpage_next then
			sess.mkt_page = sess.mkt_page + 1
			XE.show_market_ui(name)
			return
		end

		for slot = 1, ITEMS_PER_PAGE do
			if fields["icard_" .. slot] then
				local entry = sess.item_page_cache[slot]
				if entry then
					sess.selected_item = entry.name
					sess.prev_browse_step = sess.mkt_step
					sess.mkt_step = "item"
					XE.show_market_ui(name)
					return
				end
			end
		end

		if fields.btn_back_from_item then
			sess.mkt_step = (sess.prev_browse_step == "search") and "search" or (sess.mkt_sub and "items" or "subcats")
			XE.show_market_ui(name)
			return
		elseif fields.btn_back_to_item then
			sess.mkt_step = "item"
			XE.show_market_ui(name)
			return
		elseif fields.btn_back_to_qty then
			sess.mkt_step = "qty"
			XE.show_market_ui(name)
			return
		elseif fields.btn_back_from_review then
			if sess.wiz_action == "insta_buy" or sess.wiz_action == "insta_sell" then
				sess.mkt_step = "qty"
			else
				sess.mkt_step = "price"
			end
			XE.show_market_ui(name)
			return
		end

		local action_map = {
			act_insta_buy  = "insta_buy",
			act_insta_sell = "insta_sell",
			act_buy_order  = "buy_order",
			act_sell_offer = "sell_offer",
		}
		for bfield, act_key in pairs(action_map) do
			if fields[bfield] and sess.selected_item then
				sess.wiz_action = act_key
				sess.wiz_is_spread = false
				sess.mkt_step = "qty"
				XE.show_market_ui(name)
				return
			end
		end

		for i = 1, 3 do
			if fields["qcard_" .. i] and sess.selected_item then
				local q = sess.qty_cards_cache[i]
				if q then
					advance_after_qty(sess, sess.selected_item, q)
					XE.show_market_ui(name)
					return
				end
			end
		end

		if fields.btn_qty_all_held and sess.selected_item then
			local held = XE.count_fungible_in_inventory(player, sess.selected_item)
			local max_q = XE.get_max_tx_qty(sess.selected_item)
			advance_after_qty(sess, sess.selected_item, math.max(1, math.min(max_q, held)))
			XE.show_market_ui(name)
			return
		elseif fields.btn_qty_max and sess.selected_item then
			advance_after_qty(sess, sess.selected_item, XE.get_max_tx_qty(sess.selected_item))
			XE.show_market_ui(name)
			return
		elseif (fields.btn_qty_custom or fields.key_enter_field == "wiz_custom_qty") and sess.selected_item then
			if not advance_after_qty(sess, sess.selected_item, sess.wiz_custom_qty) then
				sess.wiz_qty = XE.get_max_tx_qty(sess.selected_item) + 1
				sess.mkt_step = "review"
			end
			XE.show_market_ui(name)
			return
		end

		for i = 1, 3 do
			if fields["pcard_" .. i] then
				local pc = sess.price_cards_cache[i]
				if pc then
					sess.wiz_is_spread = (pc.is_spread == true)
					sess.wiz_price = pc.price
					sess.mkt_step = "review"
					XE.show_market_ui(name)
					return
				end
			end
		end
		if fields.btn_price_custom or fields.key_enter_field == "wiz_custom_price" then
			sess.wiz_is_spread = false
			local p = XE.parse_pos_int(sess.wiz_custom_price, 100000000)
			if p then
				sess.wiz_price = p
				sess.mkt_step = "review"
			else
				sess.wiz_price = 1
				sess.review_override_err = "Price Must Be Int >= 1"
				sess.mkt_step = "review"
			end
			XE.show_market_ui(name)
			return
		end

		if fields.btn_review_blocked then
			XE.show_market_ui(name)
			return
		end

		if fields.btn_wiz_execute and sess.selected_item then
			local rok, rerr = XE.check_action_rate(name)
			if not rok then
				sess.review_override_err = rerr
				XE.show_market_ui(name)
				return
			end
			local ok, msg
			if sess.wiz_is_spread and (sess.wiz_action == "buy_order" or sess.wiz_action == "sell_offer") then
				local side = (sess.wiz_action == "buy_order") and "bid" or "ask"
				ok, msg = XE.execute_spread_orders(name, sess.selected_item, side, sess.wiz_qty)
			elseif sess.wiz_action == "insta_buy" then
				ok, msg = XE.instant_buy(name, sess.selected_item, sess.wiz_qty)
			elseif sess.wiz_action == "insta_sell" then
				ok, msg = XE.instant_sell(name, sess.selected_item, sess.wiz_qty)
			elseif sess.wiz_action == "buy_order" then
				ok, msg = XE.place_buy_order(name, sess.selected_item, sess.wiz_qty, sess.wiz_price)
			elseif sess.wiz_action == "sell_offer" then
				ok, msg = XE.place_sell_offer(name, sess.selected_item, sess.wiz_qty, sess.wiz_price)
			end
			if ok then
				sess.wiz_is_spread = false
				sess.mkt_step = "item"
			else
				sess.review_override_err = msg
			end
			XE.show_market_ui(name)
			return
		end
		return
	end

	if fields.auc_search then sess.auc_search = fields.auc_search end
	if fields.bid_custom then sess.bid_custom = fields.bid_custom end
	if fields.list_custom_price then sess.list_custom_price = fields.list_custom_price end

	if fields.xe_tab then
		local t = tonumber(fields.xe_tab) or 1
		if t >= 1 and t <= 3 then
			sess.auc_tab = t
		end
		XE.show_auction_ui(name)
		return
	end

	if fields.btn_refresh then
		XE.show_auction_ui(name)
		return
	end

	if fields.btn_list_held then
		sess.auc_tab = 1
		sess.auc_step = "list_mode"
		XE.show_auction_ui(name)
		return
	end

	if sess.auc_tab == 2 then
		if fields.tbl_my_aucs then
			local ev = core.explode_table_event(fields.tbl_my_aucs)
			if (ev.type == "CHG" or ev.type == "DCL") and ev.row and ev.row > 1 then
				local auc = sess.my_orders_cache[ev.row - 1]
				if auc then
					sess.selected_auc_id = auc.id
					XE.show_auction_ui(name)
					return
				end
			end
		end
		if fields.btn_cancel_sel_auc and sess.selected_auc_id then
			if XE.check_action_rate(name) then
				XE.cancel_auction(name, sess.selected_auc_id)
			end
			XE.show_auction_ui(name)
			return
		elseif fields.btn_claim_escrow then
			if XE.check_action_rate(name) then
				XE.claim_escrow(name)
			end
			XE.show_auction_ui(name)
			return
		end
		return
	end

	for _, cat in ipairs(XE.AUCTION_CATEGORIES) do
		if fields["acat_" .. cat.id] then
			sess.auc_cat = cat.id
			sess.auc_page = 1
			sess.auc_step = "browse"
			XE.show_auction_ui(name)
			return
		end
	end

	if fields.btn_side_search or fields.btn_auc_search or fields.key_enter_field == "auc_search" then
		sess.auc_step = "search"
		sess.auc_page = 1
		XE.show_auction_ui(name)
		return
	end

	if fields.auc_filter then
		local idx = tonumber(fields.auc_filter) or 1
		if idx ~= sess.auc_filter_idx then
			sess.auc_filter_idx = idx
			sess.auc_page = 1
			XE.show_auction_ui(name)
			return
		end
	end
	if fields.auc_sort then
		local idx = tonumber(fields.auc_sort) or 1
		if idx ~= sess.auc_sort_idx then
			sess.auc_sort_idx = idx
			sess.auc_page = 1
			XE.show_auction_ui(name)
			return
		end
	end
	if fields.btn_apage_prev then
		sess.auc_page = math.max(1, sess.auc_page - 1)
		XE.show_auction_ui(name)
		return
	elseif fields.btn_apage_next then
		sess.auc_page = sess.auc_page + 1
		XE.show_auction_ui(name)
		return
	end

	for slot = 1, AUCTIONS_PER_PAGE do
		if fields["acard_" .. slot] then
			local auc = sess.auction_page_cache[slot]
			if auc then
				sess.selected_auc_id = auc.id
				sess.bid_custom = ""
				sess.auc_step = "inspect"
				XE.show_auction_ui(name)
				return
			end
		end
	end

	if fields.btn_auc_back then
		sess.auc_step = "browse"
		XE.show_auction_ui(name)
		return
	end

	if fields.btn_buyout and sess.selected_auc_id then
		if XE.check_action_rate(name) then
			local ok, msg = XE.buyout_listing(name, sess.selected_auc_id)
			if ok then
				sess.auc_step = "browse"
			else
				sess.inspect_override_err = msg
			end
		end
		XE.show_auction_ui(name)
		return
	elseif fields.btn_cancel_auc and sess.selected_auc_id then
		if XE.check_action_rate(name) then
			local ok, msg = XE.cancel_auction(name, sess.selected_auc_id)
			if ok then
				sess.auc_step = "browse"
			else
				sess.inspect_override_err = msg
			end
		end
		XE.show_auction_ui(name)
		return
	end

	for i = 1, 3 do
		if fields["bcard_" .. i] and sess.selected_auc_id then
			local amt = sess.bid_presets_cache[i]
			if amt and XE.check_action_rate(name) then
				local ok, msg = XE.place_bid(name, sess.selected_auc_id, amt)
				if not ok then
					sess.inspect_override_err = msg
				end
			end
			XE.show_auction_ui(name)
			return
		end
	end
	if (fields.btn_bid_custom or fields.key_enter_field == "bid_custom") and sess.selected_auc_id then
		if XE.check_action_rate(name) then
			local ok, msg = XE.place_bid(name, sess.selected_auc_id, sess.bid_custom)
			if not ok then
				sess.inspect_override_err = msg
			end
		end
		XE.show_auction_ui(name)
		return
	end

	if fields.btn_list_back_mode then
		sess.auc_step = "list_mode"
		XE.show_auction_ui(name)
		return
	elseif fields.lmode_buyout then
		sess.list_mode = "buyout"
		sess.auc_step = "list_price"
		XE.show_auction_ui(name)
		return
	elseif fields.lmode_bid then
		sess.list_mode = "bid"
		sess.auc_step = "list_price"
		XE.show_auction_ui(name)
		return
	elseif fields.btn_list_back_price then
		sess.auc_step = "list_price"
		XE.show_auction_ui(name)
		return
	elseif fields.btn_list_back_dur then
		sess.auc_step = "list_dur"
		XE.show_auction_ui(name)
		return
	end

	for i = 1, 3 do
		if fields["lprice_idx_" .. i] then
			local presets = sess.list_price_presets_cache or { 100, 500, 2500 }
			sess.list_price = presets[i] or 100
			sess.auc_step = "list_dur"
			XE.show_auction_ui(name)
			return
		end
	end
	if fields.btn_list_custom_price or fields.key_enter_field == "list_custom_price" then
		local wielded = player:get_wielded_item()
		local min_floor = XE.get_auction_stack_floor(wielded)
		local cp = XE.parse_pos_int(sess.list_custom_price, 500000000)
		if cp and cp >= min_floor then
			sess.list_price = cp
			sess.auc_step = "list_dur"
		else
			sess.list_price = cp or 1
			sess.list_override_err = "Price Floor: Min " .. XE.format_money(min_floor)
			sess.auc_step = "list_confirm"
		end
		XE.show_auction_ui(name)
		return
	end

	for i = 1, #XE.DURATION_PRESETS do
		if fields["ldur_" .. i] then
			sess.list_dur_idx = i
			sess.auc_step = "list_confirm"
			XE.show_auction_ui(name)
			return
		end
	end

	if fields.btn_list_execute then
		if XE.check_action_rate(name) then
			local ok, msg = XE.create_auction_listing(
				name, sess.list_mode, sess.list_price, sess.list_dur_idx, sess.expected_list_itemstr
			)
			if ok then
				sess.auc_step = "browse"
			else
				sess.list_override_err = msg
			end
		end
		XE.show_auction_ui(name)
		return
	end
end)

core.register_on_leaveplayer(function(player)
	if player then
		local name = player:get_player_name()
		XE.sessions[name] = nil
		XE.clear_player_rate(name)
	end
end)
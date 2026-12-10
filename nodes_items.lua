local core = core or minetest
local XE = rawget(_G, "xd_economy")

local has_character_mesh = (core.get_modpath("player_api") ~= nil) or (core.get_modpath("default") ~= nil)

local function register_economy_npc(entity_name, spawner_name, display_title, nametag_color, skin_tex, spawner_tex, open_fn)
	local visual_type = has_character_mesh and "mesh" or "upright_sprite"
	local tex_list = has_character_mesh and { skin_tex } or { spawner_tex, spawner_tex }

	core.register_entity(entity_name, {
		initial_properties = {
			physical = true,
			collide_with_objects = true,
			collisionbox = { -0.3, 0.0, -0.3, 0.3, 1.75, 0.3 },
			selectionbox = { -0.35, 0.0, -0.35, 0.35, 1.8, 0.35 },
			visual = visual_type,
			mesh = has_character_mesh and "character.b3d" or nil,
			textures = tex_list,
			visual_size = { x = 1, y = 1 },
			nametag = display_title .. "\n[Right-Click]",
			nametag_color = nametag_color,
			static_save = true,
		},
		_look_timer = 0,

		on_activate = function(self)
			self.object:set_armor_groups({ immortal = 1 })
			self.object:set_velocity({ x = 0, y = 0, z = 0 })
			self.object:set_acceleration({ x = 0, y = -9.81, z = 0 })
			if has_character_mesh then
				self.object:set_animation({ x = 0, y = 79 }, 30, 0)
			end
		end,

		on_step = function(self, dtime)
			self._look_timer = (self._look_timer or 0) + dtime
			if self._look_timer < 0.6 then
				return
			end
			self._look_timer = 0
			local pos = self.object:get_pos()
			if not pos then return end
			local best_d = 36
			local target_pos = nil
			for _, pl in ipairs(core.get_connected_players()) do
				local ppos = pl:get_pos()
				if ppos then
					local dx = ppos.x - pos.x
					local dy = ppos.y - pos.y
					local dz = ppos.z - pos.z
					local d2 = dx * dx + dy * dy + dz * dz
					if d2 < best_d then
						best_d = d2
						target_pos = ppos
					end
				end
			end
			if target_pos then
				local yaw = math.atan2(-(target_pos.x - pos.x), target_pos.z - pos.z)
				self.object:set_yaw(yaw)
			end
		end,

		on_rightclick = function(self, clicker)
			if clicker and clicker:is_player() then
				open_fn(clicker:get_player_name(), self.object:get_pos())
			end
		end,

		on_punch = function(self, puncher)
			if not puncher or not puncher:is_player() then
				return true
			end
			local pname = puncher:get_player_name()
			local ctrl = puncher:get_player_control()
			if ctrl and ctrl.sneak and XE.is_admin(pname) then
				local inv = puncher:get_inventory()
				if inv then
					inv:add_item("main", ItemStack(spawner_name))
				end
				self.object:remove()
				XE.notify_player(pname, "Removed " .. display_title .. " NPC.")
				return true
			end
			open_fn(pname, self.object:get_pos())
			return true
		end,
	})

	core.register_craftitem(spawner_name, {
		description = display_title .. " NPC Spawner\nPlace on ground to spawn (Admin Sneak+Punch to remove)",
		short_description = display_title .. " NPC Spawner",
		inventory_image = spawner_tex,
		groups = { untradable = 1 },
		on_place = function(itemstack, placer, pointed_thing)
			if not placer or not placer:is_player() then
				return itemstack
			end
			local pname = placer:get_player_name()
			if not XE.is_admin(pname) and not core.is_singleplayer() then
				XE.notify_player(pname, "Only server/economy admins can spawn Economy NPCs.")
				return itemstack
			end
			if pointed_thing.type ~= "node" then
				return itemstack
			end
			local spawn_pos = vector.add(pointed_thing.above, { x = 0, y = 0.05, z = 0 })
			local obj = core.add_entity(spawn_pos, entity_name)
			if obj then
				local ppos = placer:get_pos()
				if ppos then
					local yaw = math.atan2(-(ppos.x - spawn_pos.x), ppos.z - spawn_pos.z)
					obj:set_yaw(yaw)
				end
				if not core.is_creative_enabled(pname) then
					itemstack:take_item(1)
				end
			end
			return itemstack
		end,
	})
end

register_economy_npc(
	"xd_economy:market_npc",
	"xd_economy:market_npc_spawner",
	"Market Clerk",
	"#6EE7B7",
	"xd_economy_market_npc.png",
	"xd_economy_market_spawner.png",
	function(name, pos) XE.show_market_ui(name, pos) end
)

register_economy_npc(
	"xd_economy:auction_npc",
	"xd_economy:auction_npc_spawner",
	"Auctioneer",
	"#FCD34D",
	"xd_economy_auction_npc.png",
	"xd_economy_auction_spawner.png",
	function(name, pos) XE.show_auction_ui(name, pos) end
)

core.register_craftitem("xd_economy:portable_link", {
	description = "Portable Market Link\nUse to open Market remotely",
	short_description = "Portable Market Link",
	inventory_image = "xd_economy_link.png",
	stack_max = 1,
	on_use = function(itemstack, user)
		if user and user:is_player() then
			XE.show_market_ui(user:get_player_name())
		end
		return itemstack
	end,
	on_secondary_use = function(itemstack, user)
		if user and user:is_player() then
			XE.show_auction_ui(user:get_player_name())
		end
		return itemstack
	end,
})

core.register_node("xd_economy:market_terminal", {
	description = "Market Terminal\nRight-click to open Market",
	short_description = "Market Terminal",
	tiles = {
		"xd_economy_terminal_top.png",
		"xd_economy_terminal_top.png",
		"xd_economy_terminal_side.png",
		"xd_economy_terminal_side.png",
		"xd_economy_terminal_side.png",
		"xd_economy_terminal_front.png",
	},
	paramtype2 = "facedir",
	light_source = 7,
	groups = { cracky = 2, choppy = 2, oddly_breakable_by_hand = 2, pickaxey = 1, handy = 1 },
	on_construct = function(pos)
		core.get_meta(pos):set_string("infotext", "Market Terminal (Right-Click)")
	end,
	on_rightclick = function(pos, _, clicker)
		if clicker and clicker:is_player() then
			XE.show_market_ui(clicker:get_player_name(), pos)
		end
	end,
})

core.register_node("xd_economy:auction_terminal", {
	description = "Auction Terminal\nRight-click to open Auction",
	short_description = "Auction Terminal",
	tiles = {
		"xd_economy_terminal_top.png^[colorize:#f59e0b:70",
		"xd_economy_terminal_top.png^[colorize:#f59e0b:70",
		"xd_economy_terminal_side.png^[colorize:#f59e0b:70",
		"xd_economy_terminal_side.png^[colorize:#f59e0b:70",
		"xd_economy_terminal_side.png^[colorize:#f59e0b:70",
		"xd_economy_terminal_front.png^[colorize:#f59e0b:55",
	},
	paramtype2 = "facedir",
	light_source = 8,
	groups = { cracky = 2, choppy = 2, oddly_breakable_by_hand = 2, pickaxey = 1, handy = 1 },
	on_construct = function(pos)
		core.get_meta(pos):set_string("infotext", "Auction Terminal (Right-Click)")
	end,
	on_rightclick = function(pos, _, clicker)
		if clicker and clicker:is_player() then
			XE.show_auction_ui(clicker:get_player_name(), pos)
		end
	end,
})

core.register_alias("aether_exchange:terminal", "xd_economy:market_terminal")
core.register_alias("aether_exchange:showcase_terminal", "xd_economy:auction_terminal")
core.register_alias("aether_exchange:portable_link", "xd_economy:portable_link")

if core.get_modpath("default") then
	core.register_craft({
		output = "xd_economy:market_terminal",
		recipe = {
			{ "default:steel_ingot", "default:gold_ingot", "default:steel_ingot" },
			{ "default:glass", "default:mese_crystal", "default:glass" },
			{ "default:steel_ingot", "default:chest", "default:steel_ingot" },
		},
	})
	core.register_craft({
		output = "xd_economy:auction_terminal",
		recipe = {
			{ "default:gold_ingot", "default:diamond", "default:gold_ingot" },
			{ "default:glass", "default:mese_crystal", "default:glass" },
			{ "default:gold_ingot", "default:chest", "default:gold_ingot" },
		},
	})
	core.register_craft({
		output = "xd_economy:portable_link",
		recipe = {
			{ "", "default:gold_ingot", "" },
			{ "default:gold_ingot", "default:diamond", "default:gold_ingot" },
			{ "", "default:mese_crystal", "" },
		},
	})
elseif core.get_modpath("mcl_core") then
	core.register_craft({
		output = "xd_economy:market_terminal",
		recipe = {
			{ "mcl_core:iron_ingot", "mcl_core:gold_ingot", "mcl_core:iron_ingot" },
			{ "mcl_core:glass", "mcl_core:emerald", "mcl_core:glass" },
			{ "mcl_core:iron_ingot", "mcl_chests:chest", "mcl_core:iron_ingot" },
		},
	})
	core.register_craft({
		output = "xd_economy:auction_terminal",
		recipe = {
			{ "mcl_core:gold_ingot", "mcl_core:diamond", "mcl_core:gold_ingot" },
			{ "mcl_core:glass", "mcl_core:emerald", "mcl_core:glass" },
			{ "mcl_core:gold_ingot", "mcl_chests:chest", "mcl_core:gold_ingot" },
		},
	})
end

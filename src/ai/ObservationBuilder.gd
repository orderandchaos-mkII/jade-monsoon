class_name ObservationBuilder
extends RefCounted

## Builds Fog-of-War-compliant Actor observations (Canonical Hex Grid + Global Vector)
## and optional Privileged Critic features (training only, zeroed at inference).
## Shared by the desktop teacher and the embedded student.

# Version 2 encodes Operations, Attacks, passes and smoke in the former AP slots.
const PROTOCOL_VERSION := 2

const GRID_H := 11
const GRID_W := 16
const GRID_C := 42
const GRID_SIZE := GRID_C * GRID_H * GRID_W  # 7392 floats, CHW layout

const GLOBAL_DIM := 64
const CRITIC_DIM := 40

const RES_KEYS := ["manpower", "alloy", "juice", "resin"]
const TERRAIN_IDX := {
	"canopy": 0,
	"river": 1,
	"spore": 2,
	"ridge": 3,
	"clearing": 4,
	"ruins": 5,
}


static func canon_pos(pos: Vector2i, player_idx: int, map_w: int, map_h: int) -> Vector2i:
	## Exact 180-degree odd-r hex isomorphism for Player 1 (when map_h is odd: 7, 9, 11).
	## Preserves all 6 odd-r hex neighbor adjacencies while always placing own HQ on the left!
	if player_idx == 0:
		return pos
	if (map_h & 1) == 1:
		return Vector2i(map_w - pos.x - (pos.y & 1), map_h - 1 - pos.y)
	return Vector2i(map_w - 1 - pos.x, map_h - 1 - pos.y)


static func build_observation(engine: MatchEngine, player_idx: int, include_critic: bool = false, view: Dictionary = {}) -> Dictionary:
	## Returns {
	##   "view": Dictionary,
	##   "grid": PackedFloat32Array (len = GRID_SIZE, CHW),
	##   "global_vec": PackedFloat32Array (len = GLOBAL_DIM),
	##   "critic_vec": PackedFloat32Array (len = CRITIC_DIM),
	## }
	var v: Dictionary = view if not view.is_empty() else engine.get_view_for_player(player_idx, false)
	var grid := _build_grid(engine, v, player_idx)
	var gvec := _build_global(v, player_idx)
	var cvec := _build_critic(engine, player_idx) if include_critic else _zero_vec(CRITIC_DIM)
	return {
		"view": v,
		"grid": grid,
		"global_vec": gvec,
		"critic_vec": cvec,
	}


static func _zero_vec(n: int) -> PackedFloat32Array:
	var arr := PackedFloat32Array()
	arr.resize(n)
	arr.fill(0.0)
	return arr


static func _build_grid(engine: MatchEngine, view: Dictionary, player_idx: int) -> PackedFloat32Array:
	var grid := PackedFloat32Array()
	grid.resize(GRID_SIZE)
	grid.fill(0.0)

	var width := int(view["map"]["width"])
	var height := int(view["map"]["height"])
	var tiles: Dictionary = view["map"]["tiles"]
	var enemy_idx := 1 - player_idx
	var supplied := engine.compute_supplied_hexes(player_idx, view)
	var me: Dictionary = view["players"][player_idx]
	var my_hq_key := str(me.get("hq_key", ""))
	# Exactly one target, including on custom maps with a discovered HQ.
	var enemy_hq_key := HexMath.key(FogOfWar.estimated_enemy_hq(view, player_idx))
	var plane := GRID_H * GRID_W

	# Index visible armies by tile_key
	var armies_by_key: Dictionary = {}
	for aid in view.get("armies", {}).keys():
		var a: Dictionary = view["armies"][aid]
		var ak := HexMath.key(Vector2i(int(a["x"]), int(a["y"])))
		armies_by_key[ak] = a

	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		var pos := Vector2i(int(t["x"]), int(t["y"]))
		var cpos := canon_pos(pos, player_idx, width, height)
		if cpos.x < 0 or cpos.x >= GRID_W or cpos.y < 0 or cpos.y >= GRID_H:
			continue
		var cell := cpos.y * GRID_W + cpos.x

		grid[0 * plane + cell] = 1.0 # in_bounds

		var fog := str(t.get("fog", "unexplored"))
		var is_vis := (fog == "visible")
		var is_exp := (fog == "visible" or fog == "explored")
		if is_vis:
			grid[1 * plane + cell] = 1.0
		if is_exp:
			grid[2 * plane + cell] = 1.0

		if is_exp:
			var tidx: int = int(TERRAIN_IDX.get(str(t.get("terrain", "")), -1))
			if tidx >= 0:
				grid[(3 + tidx) * plane + cell] = 1.0
			var res_d: Dictionary = t.get("resource", {})
			if not res_d.is_empty():
				var ri := RES_KEYS.find(str(res_d.get("type", "")))
				if ri >= 0:
					grid[(9 + ri) * plane + cell] = float(int(res_d.get("yield", 0))) / 3.0

		if bool(t.get("is_grove", false)):
			grid[13 * plane + cell] = 1.0
			var g_own := int(t.get("grove_scoring_owner", -1))
			if g_own == player_idx:
				grid[14 * plane + cell] = 1.0
			elif g_own == enemy_idx:
				grid[15 * plane + cell] = 1.0
			if bool(t.get("grove_contested", false)):
				grid[16 * plane + cell] = 1.0

		if supplied.has(k):
			grid[17 * plane + cell] = 1.0
		if k == my_hq_key:
			grid[18 * plane + cell] = 1.0
		if k == enemy_hq_key:
			grid[19 * plane + cell] = 1.0

		var fac: Dictionary = t.get("facility", {})
		if not fac.is_empty():
			var fown := int(fac.get("owner", -1))
			if fown == player_idx:
				grid[20 * plane + cell] = 1.0
			elif fown == enemy_idx:
				grid[21 * plane + cell] = 1.0
			if MatchEngine._is_spawn_facility(fac):
				grid[22 * plane + cell] = 1.0
			var fkind := str(fac.get("facility_kind", ""))
			if fkind == "collector":
				grid[23 * plane + cell] = 1.0
			elif str(fac.get("card_type", "")) != "hq" and not MatchEngine.is_fob_kind(fkind):
				grid[24 * plane + cell] = 1.0
			var mhp := maxi(1, int(fac.get("max_hp", fac.get("hp", 3))))
			grid[25 * plane + cell] = float(int(fac.get("hp", mhp))) / float(mhp)
			if int(fac.get("disabled_rounds", 0)) > 0:
				grid[26 * plane + cell] = 1.0

		if armies_by_key.has(k):
			var a: Dictionary = armies_by_key[k]
			var aown := int(a.get("owner", -1))
			if aown == player_idx:
				grid[27 * plane + cell] = 1.0
			else:
				grid[28 * plane + cell] = 1.0
			var atk := 0
			var def := 0
			var hp := 0
			var max_rng := 1
			var has_heavy := false
			var has_ap := false
			var is_air := MatchEngine.is_flying_army(a)
			for u in a.get("units", []):
				atk += int(u.get("attack", 1))
				def += int(u.get("defense", 1))
				hp += int(u.get("hp", 2))
				max_rng = maxi(max_rng, int(u.get("range", 1)))
				var uabs: Array = u.get("abilities", [])
				if uabs.has("heavy_armor"):
					has_heavy = true
				if uabs.has("siege") or uabs.has("artillery_barrage") or uabs.has("breakthrough"):
					has_ap = true
			var h: Dictionary = a.get("hero", {})
			if not h.is_empty():
				grid[33 * plane + cell] = 1.0
				atk += int(h.get("attack", 1))
				def += int(h.get("defense", 1))
				hp += int(h.get("hp", 3))
				max_rng = maxi(max_rng, int(h.get("range", 1)))
				var habs: Array = h.get("abilities", [])
				if habs.has("heavy_armor"):
					has_heavy = true
				if habs.has("siege") or habs.has("artillery_barrage") or habs.has("breakthrough"):
					has_ap = true

			grid[29 * plane + cell] = float(atk) / 6.0
			grid[30 * plane + cell] = float(def) / 6.0
			grid[31 * plane + cell] = float(hp) / 8.0
			# Stationary reach. Smoke blocks indirect fire and all direct
			# shots beyond the adjacent hex, including shots from aircraft.
			if MatchEngine.is_tile_smoked(t):
				max_rng = mini(1, MatchEngine.get_army_direct_range(a))
			grid[32 * plane + cell] = float(max_rng) / 3.0
			if aown == player_idx:
				if not bool(a.get("moved_this_round", false)) and not bool(a.get("unloaded_this_round", false)) and str(a.get("committed_to", "")) == "":
					grid[34 * plane + cell] = 1.0
				if MatchEngine.army_attack_available(a) and max_rng > 0:
					grid[35 * plane + cell] = 1.0
			if bool(a.get("stealthed", false)):
				grid[36 * plane + cell] = 1.0
			if is_air:
				grid[37 * plane + cell] = 1.0
			if has_heavy:
				grid[38 * plane + cell] = 1.0
			if has_ap:
				grid[39 * plane + cell] = 1.0
			grid[40 * plane + cell] = float(a.get("cargo", []).size()) / 2.0

		if not t.get("enclave", {}).is_empty():
			grid[41 * plane + cell] = 1.0

	return grid


static func _build_global(view: Dictionary, player_idx: int) -> PackedFloat32Array:
	var g := _zero_vec(GLOBAL_DIM)
	var enemy_idx := 1 - player_idx
	var me: Dictionary = view["players"][player_idx]
	var opp: Dictionary = view["players"][enemy_idx]

	var phase := str(view.get("phase", ""))
	if phase == "initiative_bid":
		g[0] = 1.0
	elif phase == "action":
		g[1] = 1.0
	elif phase == "combat_order":
		g[2] = 1.0
	elif phase == "combat_priority":
		g[3] = 1.0

	var max_r := maxf(1.0, float(int(view.get("max_rounds", 22))))
	var vp_t := maxf(1.0, float(int(view.get("vp_target", 28))))
	var my_vp := float(int(me.get("vp", 0)))
	var opp_vp := float(int(opp.get("vp", 0)))
	g[4] = float(int(view.get("round", 1))) / max_r
	g[5] = my_vp / vp_t
	g[6] = opp_vp / vp_t
	g[7] = (my_vp - opp_vp) / vp_t
	g[8] = float(int(me.get("vp_per_round", 0))) / 5.0
	g[9] = float(int(opp.get("vp_per_round", 0))) / 5.0

	# Keep the vector width stable for the desktop and bundled networks.
	g[10] = 1.0 if view.get("order_phase") == "operations" else 0.0
	g[11] = 1.0 if view.get("order_phase") == "attacks" else 0.0
	g[12] = 1.0 if phase != "initiative_bid" and view.get("initiative", {}).get("winner") == player_idx else 0.0
	g[13] = 1.0 if view.get("last_passer", -1) == enemy_idx else 0.0

	var my_res: Dictionary = me.get("resources", {})
	var my_inc: Dictionary = me.get("income", {}).get("total", {})
	for ri in range(4):
		var rk: String = RES_KEYS[ri]
		g[14 + ri] = float(int(my_res.get(rk, 0))) / 10.0
		g[18 + ri] = float(int(my_inc.get(rk, 0))) / 10.0

	var spy_on := int(view.get("spy_intel_rounds", 0)) > 0
	g[22] = 1.0 if spy_on else 0.0
	if spy_on:
		var opp_res: Dictionary = opp.get("resources", {})
		for ri in range(4):
			g[23 + ri] = float(int(opp_res.get(RES_KEYS[ri], 0))) / 10.0

	g[27] = float(me.get("hand", []).size()) / 9.0
	g[28] = float(int(me.get("deck_count", 0))) / 40.0
	g[29] = float(int(opp.get("hand_count", 0))) / 9.0
	g[30] = float(int(opp.get("deck_count", 0))) / 40.0

	var my_a_cnt := 0
	var opp_a_cnt := 0
	var my_pow := 0.0
	var opp_pow := 0.0
	for a in view.get("armies", {}).values():
		var pw := _army_power(a)
		if int(a["owner"]) == player_idx:
			my_a_cnt += 1
			my_pow += pw
		else:
			opp_a_cnt += 1
			opp_pow += pw
	g[31] = float(my_a_cnt) / 10.0
	g[32] = float(opp_a_cnt) / 10.0
	g[33] = my_pow / 60.0
	g[34] = opp_pow / 60.0

	var my_groves := 0
	var opp_groves := 0
	var my_hq_hp := 0.0
	var opp_hq_hp := 1.0
	var my_cols := 0
	var my_spawns := 0
	for t in view["map"]["tiles"].values():
		if bool(t.get("is_grove", false)):
			var go := int(t.get("grove_scoring_owner", -1))
			if go == player_idx:
				my_groves += 1
			elif go == enemy_idx:
				opp_groves += 1
		var fac: Dictionary = t.get("facility", {})
		if not fac.is_empty():
			var fo := int(fac.get("owner", -1))
			var mhp := maxf(1.0, float(int(fac.get("max_hp", fac.get("hp", 6)))))
			if fo == player_idx:
				if str(fac.get("card_type", "")) == "hq":
					my_hq_hp = float(int(fac.get("hp", 0))) / mhp
				if str(fac.get("facility_kind", "")) == "collector":
					my_cols += 1
				if MatchEngine._is_spawn_facility(fac):
					my_spawns += 1
			elif fo == enemy_idx and str(fac.get("card_type", "")) == "hq":
				opp_hq_hp = float(int(fac.get("hp", 0))) / mhp

	g[35] = float(my_groves) / 5.0
	g[36] = float(opp_groves) / 5.0
	g[37] = my_hq_hp
	g[38] = opp_hq_hp
	g[39] = float(my_cols) / 5.0
	g[40] = float(my_spawns) / 5.0

	var w := str(view.get("weather", ""))
	if w == "":
		g[41] = 1.0
	elif w == "monsoon_squall":
		g[42] = 1.0
	elif w == "ion_storm":
		g[43] = 1.0
	elif w == "amber_surge":
		g[44] = 1.0
	g[45] = float(int(view.get("weather_rounds", 0))) / 2.0

	g[46] = float(me.get("factions", []).size()) / 3.0
	g[47] = float(opp.get("factions", []).size()) / 3.0
	g[48] = float(player_idx)
	g[49] = float(view.get("contested_battles", []).size()) / 5.0

	# Combat context (50..63)
	var combat: Dictionary = view.get("combat", {})
	if phase == "combat_priority" and not combat.is_empty():
		var is_att := int(combat.get("attacker_idx", -1)) == player_idx
		var my_side := "attacker" if is_att else "defender"
		g[50] = 1.0 if is_att else 0.0
		g[51] = 1.0 if str(combat.get("stage", "")) == "post_roll" else 0.0
		g[52] = 1.0 if bool(combat.get("is_neutral", false)) else 0.0
		g[53] = float(combat.get("stack", []).size()) / 5.0
		g[54] = 0.0 if CombatResolver.get_top_counter_target(combat, my_side).is_empty() else 1.0

		var att_dice := float(int(combat.get("att_stats", {}).get("atk_dice", 0)))
		var def_dice := float(int(combat.get("def_stats", {}).get("def_dice", 0)))
		g[55] = (att_dice if is_att else def_dice) / 12.0
		g[56] = (def_dice if is_att else att_dice) / 12.0

		var af := float(int(combat.get("att_fate", 0)))
		var df := float(int(combat.get("def_fate", 0)))
		g[57] = (af if is_att else df) / 4.0
		g[58] = (df if is_att else af) / 4.0

		var att_dmg := float(int(combat.get("tentative_att_damage", 0)))
		var def_dmg := float(int(combat.get("tentative_def_damage", 0)))
		g[59] = (def_dmg if is_att else att_dmg) / 10.0  # my_taking
		g[60] = (att_dmg if is_att else def_dmg) / 10.0  # opp_taking

		var my_units: Array = (combat.get("att_front", []) + combat.get("att_back", [])) if is_att else (combat.get("def_front", []) + combat.get("def_back", []))
		var opp_units: Array = (combat.get("def_front", []) + combat.get("def_back", [])) if is_att else (combat.get("att_front", []) + combat.get("att_back", []))
		g[61] = float(int(my_units[0].get("hp", 3)) if not my_units.is_empty() else 0) / 6.0
		g[62] = float(int(opp_units[0].get("hp", 3)) if not opp_units.is_empty() else 0) / 6.0
		var opp_tot := 0
		for ou in opp_units:
			opp_tot += int(ou.get("hp", 2))
		g[63] = float(opp_tot) / 15.0

	return g


static func _build_critic(engine: MatchEngine, player_idx: int) -> PackedFloat32Array:
	## Privileged full-state features for the Asymmetric PPO Critic ONLY (never fed to the Actor!).
	var c := _zero_vec(CRITIC_DIM)
	var st: Dictionary = engine.state
	var enemy_idx := 1 - player_idx
	var me: Dictionary = st["players"][player_idx]
	var opp: Dictionary = st["players"][enemy_idx]

	var coverage := MatchEngine.supply_by_player(st)
	var sup0 := coverage[0]
	var sup1 := coverage[1]
	var opp_inc: Dictionary = MatchEngine.compute_player_income_breakdown(st, enemy_idx, sup0, sup1)["total"]

	var my_res_sum := 0
	var opp_res_sum := 0
	for ri in range(4):
		var rk: String = RES_KEYS[ri]
		var ov := int(opp["resources"].get(rk, 0))
		var mv := int(me["resources"].get(rk, 0))
		opp_res_sum += ov
		my_res_sum += mv
		c[ri] = float(ov) / 10.0
		c[4 + ri] = float(int(opp_inc.get(rk, 0))) / 10.0

	var my_hq := HexMath.parse_key(str(me["hq_key"]))
	var opp_hq := HexMath.parse_key(str(opp["hq_key"]))

	var opp_cnt := 0
	var opp_pow := 0.0
	var opp_hp := 0
	var my_hp := 0
	var opp_stealthed := 0
	var my_can_move := 0
	var opp_can_move := 0
	var my_comm := 0
	var opp_comm := 0
	var my_dist_sum := 0.0
	var my_cnt := 0
	var opp_dist_sum := 0.0

	for a in st["armies"].values():
		var aown := int(a["owner"])
		var ahp := 0
		for u in a["units"]:
			ahp += int(u.get("hp", 2))
		if not a["hero"].is_empty():
			ahp += int(a["hero"].get("hp", 3))
		var apos := Vector2i(int(a["x"]), int(a["y"]))
		var ready := (not bool(a.get("moved_this_round", false))) and str(a.get("committed_to", "")) == ""
		var comm := str(a.get("committed_to", "")) != ""

		if aown == enemy_idx:
			opp_cnt += 1
			opp_pow += _army_power(a)
			opp_hp += ahp
			if bool(a.get("stealthed", false)):
				opp_stealthed += 1
			if ready:
				opp_can_move += 1
			if comm:
				opp_comm += 1
			opp_dist_sum += float(HexMath.distance(apos, my_hq))
		else:
			my_cnt += 1
			my_hp += ahp
			if ready:
				my_can_move += 1
			if comm:
				my_comm += 1
			my_dist_sum += float(HexMath.distance(apos, opp_hq))

	c[8] = float(opp_cnt) / 10.0
	c[9] = opp_pow / 60.0
	c[10] = float(opp_hp) / 40.0
	c[11] = float(my_hp) / 40.0
	c[12] = float(opp_stealthed) / 5.0

	var opp_cols := 0
	var opp_spawns := 0
	var opp_sups := 0
	var opp_hq_hp := 0.0
	for t in st["map"]["tiles"].values():
		var fac: Dictionary = t.get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == enemy_idx:
			var ct := str(fac.get("card_type", ""))
			var fk := str(fac.get("facility_kind", ""))
			if ct == "hq":
				opp_hq_hp = float(int(fac.get("hp", 0))) / maxf(1.0, float(int(fac.get("max_hp", 6))))
			if fk == "collector":
				opp_cols += 1
			elif MatchEngine._is_spawn_facility(fac):
				opp_spawns += 1
			else:
				opp_sups += 1

	c[13] = float(opp_cols) / 5.0
	c[14] = float(opp_spawns) / 5.0
	c[15] = float(opp_sups) / 5.0
	c[16] = opp_hq_hp

	var ct_map := {"unit": 0, "hero": 1, "facility": 2, "event": 3, "tactic": 4, "tech": 5}
	var opp_h_val := 0.0
	var opp_counters := 0
	var opp_combat_cards := 0
	for hc in opp["hand"]:
		var ct := str(hc.get("card_type", ""))
		var idx: int = int(ct_map.get(ct, -1))
		if idx >= 0:
			c[17 + idx] += 0.2
		opp_h_val += float(int(hc.get("attack", 0)) + int(hc.get("defense", 0)) + int(hc.get("hp", 0)))
		if str(hc.get("timing", "")) == "counter":
			opp_counters += 1
		if ct == "tactic" or (ct == "event" and str(hc.get("timing", "")) != "action_op"):
			opp_combat_cards += 1

	var my_h_val := 0.0
	for hc in me["hand"]:
		var ct := str(hc.get("card_type", ""))
		var idx: int = int(ct_map.get(ct, -1))
		if idx >= 0:
			c[23 + idx] += 0.2
		my_h_val += float(int(hc.get("attack", 0)) + int(hc.get("defense", 0)) + int(hc.get("hp", 0)))

	c[29] = my_h_val / 40.0
	c[30] = opp_h_val / 40.0
	c[31] = float(my_can_move) / 10.0
	c[32] = float(opp_can_move) / 10.0
	c[33] = float(my_comm) / 5.0
	c[34] = float(opp_comm) / 5.0
	c[35] = (my_dist_sum / maxf(1.0, float(my_cnt))) / 15.0
	c[36] = (opp_dist_sum / maxf(1.0, float(opp_cnt))) / 15.0
	c[37] = float(opp_counters) / 3.0
	c[38] = float(opp_combat_cards) / 5.0
	c[39] = float(my_res_sum - opp_res_sum) / 25.0

	return c


static func _army_power(army: Dictionary) -> float:
	var s := 0.0
	for u in army.get("units", []):
		s += float(int(u.get("attack", 2)) * 2 + int(u.get("defense", 2)) * 2 + int(u.get("hp", 2)))
		if int(u.get("tier", 1)) >= 3:
			s += 6.0
	var h: Dictionary = army.get("hero", {})
	if not h.is_empty():
		s += float(int(h.get("attack", 2)) * 2 + int(h.get("fate", 2)) * 2 + int(h.get("hp", 3)))
	return s

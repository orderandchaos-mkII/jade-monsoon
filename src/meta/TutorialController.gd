class_name TutorialController
extends RefCounted

## Deterministic, data-driven Tutorial Director & Fixed Enemy Move Controller.
## Completely decoupled from scene nodes so it runs identically in MatchView and headless tests!

const DEFAULT_SCRIPT_PATH := "res://data/tutorial_boot_camp.json"
const ADVANCED_SCRIPT_PATH := "res://data/tutorial_advanced_ops.json"

var script_path: String = DEFAULT_SCRIPT_PATH
var script_data: Dictionary = {}
var steps: Array = []
var current_step_idx: int = 0
var active: bool = false
var completed: bool = false

# Tracks per-round action cursor & combat response cursor for fixed enemy moves
var _enemy_action_cursors: Dictionary = {}
var _enemy_combat_cursor: int = 0
var _last_combat_key: String = ""


func load_script(path: String = DEFAULT_SCRIPT_PATH) -> bool:
	if not FileAccess.file_exists(path):
		push_error("TutorialController: Missing script file: " + path)
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_error("TutorialController: Invalid JSON in " + path)
		return false
	script_path = path
	script_data = parsed
	steps = script_data.get("steps", []).duplicate(true)
	current_step_idx = 0
	active = true
	completed = false
	_enemy_action_cursors.clear()
	_enemy_combat_cursor = 0
	_last_combat_key = ""
	return true


func build_match_config(commander_name: String) -> Dictionary:
	var cfg := {
		"map_preset": "tutorial",
		"custom_map": script_data.get("map", {}).duplicate(true),
		"seed": int(script_data.get("map", {}).get("seed", 2026)),
		"deck_budget": 999,
		"clock_seconds": 3600.0,
		"player_names": [
			commander_name if commander_name != "" else "Commander",
			str(script_data.get("enemy_name", "DRILL OPFOR — MYCELIAL")),
		],
		"decks": [
			script_data.get("player_deck", {}).duplicate(true),
			script_data.get("enemy_deck", {}).duplicate(true),
		],
		"validate_decks": false,
		"fixed_deck_order": true,
		"tutorial_mode": true,
		"disable_clock": true,
		"reveal_all": true,
		"scripted_rolls": script_data.get("scripted_rolls", {}).duplicate(true),
	}
	if script_data.has("start_resources"):
		cfg["start_resources"] = script_data["start_resources"].duplicate(true)
	if script_data.has("initial_armies"):
		cfg["initial_armies"] = script_data["initial_armies"].duplicate(true)
	return cfg


func get_current_step() -> Dictionary:
	if not active or completed or current_step_idx < 0 or current_step_idx >= steps.size():
		return {}
	var st: Dictionary = steps[current_step_idx].duplicate(true)
	st["step_num"] = current_step_idx + 1
	st["step_total"] = steps.size()
	return st


# ------------------------------------------------------------------------------
# STRICT PLAYER MOVE LOCK & VALIDATION
# ------------------------------------------------------------------------------

func validate_player_action(engine: MatchEngine, action: Dictionary) -> Dictionary:
	if not active or completed or engine == null:
		return {"ok": true}
	var atype := str(action.get("type", ""))
	if atype == "FORFEIT":
		return {"ok": true}

	var st := get_current_step()
	if st.is_empty():
		return {"ok": true}

	var allowed: Dictionary = st.get("allowed", {})
	if allowed.is_empty():
		return {"ok": true}

	var req_type := str(allowed.get("type", ""))
	if atype != req_type:
		return {"ok": false, "error": str(st.get("reject_hint", "Follow the highlighted tutorial move."))}

	match req_type:
		"BID_INITIATIVE":
			var bid: Dictionary = action.get("bid", {})
			var total := 0
			for rk in ["manpower", "alloy", "juice", "resin"]:
				total += maxi(0, int(bid.get(rk, 0)))
			if allowed.has("bid_total") and total != int(allowed["bid_total"]):
				return {"ok": false, "error": str(st.get("reject_hint", "Match the requested initiative bid."))}
			if allowed.has("bid_manpower") and int(bid.get("manpower", 0)) != int(allowed["bid_manpower"]):
				return {"ok": false, "error": str(st.get("reject_hint", "Bid the exact Manpower amount shown."))}

		"DEPLOY_CARD":
			var cidx := int(action.get("card_index", -1))
			var hand: Array = engine.state["players"][0].get("hand", [])
			if cidx < 0 or cidx >= hand.size():
				return {"ok": false, "error": str(st.get("reject_hint", "Select the highlighted card."))}
			var cid := str(hand[cidx].get("id", ""))
			if allowed.has("card_id") and cid != str(allowed["card_id"]):
				return {"ok": false, "error": str(st.get("reject_hint", "Deploy the highlighted card first."))}
			if allowed.has("target_key") and str(action.get("target_key", "")) != str(allowed["target_key"]):
				return {"ok": false, "error": str(st.get("reject_hint", "Deploy onto the highlighted hex."))}

		"PLAY_SUPPLY_DROP":
			var sd_idx := int(action.get("card_index", -1))
			var sd_hand: Array = engine.state["players"][0].get("hand", [])
			if sd_idx < 0 or sd_idx >= sd_hand.size():
				return {"ok": false, "error": str(st.get("reject_hint", "Select the highlighted Supply Drop card."))}
			if allowed.has("card_id") and str(sd_hand[sd_idx].get("id", "")) != str(allowed["card_id"]):
				return {"ok": false, "error": str(st.get("reject_hint", "Play the highlighted Supply Drop card."))}

		"DRAW_CARD":
			pass

		"BRIBE_ENCLAVE":
			if allowed.has("target_key") and str(action.get("target_key", "")) != str(allowed["target_key"]):
				return {"ok": false, "error": str(st.get("reject_hint", "Click the highlighted Enclave hex and press [BRIBE ENCLAVE]."))}

		"MOVE_ARMY", "STAGE_ATTACK":
			var aid := str(action.get("army_id", ""))
			var tk := str(action.get("target_key", ""))
			if allowed.has("target_key") and tk != str(allowed["target_key"]):
				return {"ok": false, "error": str(st.get("reject_hint", "Move onto the highlighted target hex."))}
			if allowed.has("from_key") and engine.state["armies"].has(aid):
				var a: Dictionary = engine.state["armies"][aid]
				var ak := HexMath.key(Vector2i(int(a["x"]), int(a["y"])))
				if ak != str(allowed["from_key"]):
					return {"ok": false, "error": str(st.get("reject_hint", "Select the highlighted army first."))}

		"COMBAT_RESPONSE":
			var ch := str(action.get("choice", ""))
			if allowed.has("choice") and ch != str(allowed["choice"]):
				return {"ok": false, "error": str(st.get("reject_hint", "Use the highlighted Battle Arena action."))}
			if ch == "card" and allowed.has("card_id"):
				var cidx2 := int(action.get("card_index", -1))
				var hand2: Array = engine.state["players"][0].get("hand", [])
				if cidx2 < 0 or cidx2 >= hand2.size() or str(hand2[cidx2].get("id", "")) != str(allowed["card_id"]):
					return {"ok": false, "error": str(st.get("reject_hint", "Play the highlighted combat card."))}

	return {"ok": true}


# ------------------------------------------------------------------------------
# STATE-DRIVEN STEP ADVANCEMENT (NEVER DESYNCS!)
# ------------------------------------------------------------------------------

func on_action_executed(engine: MatchEngine, player_idx: int, action: Dictionary) -> void:
	if not active or completed or engine == null:
		return
	var st := get_current_step()
	if st.is_empty():
		return

	# Real match victory (e.g. HQ Decapitation in Advanced Ops!) completes the tutorial immediately!
	if str(engine.state.get("phase", "")) == "game_over" and int(engine.state.get("winner", -1)) == 0:
		completed = true
		return

	# Final step: player acknowledged victory in Battle Arena -> finish Bootcamp cleanly!
	if player_idx == 0 and str(st.get("id", "")) == "c_finish_battle" and str(action.get("type", "")) == "CONTINUE_COMBAT":
		completed = true
		engine.state["phase"] = "game_over"
		engine.state["winner"] = 0
		engine.state["win_type"] = "tutorial"
		engine.state["win_reason"] = str(script_data.get("completion_reason", "FIELD BOOTCAMP COMPLETE — COLLECTOR ONLINE, SUPPLY DROP CALLED, +1 VP SCORED FROM GROVE [3,2]!"))
		return

	# Advance cleanly when player 0 completes the exact required step action
	if player_idx == 0:
		var allowed: Dictionary = st.get("allowed", {})
		if str(action.get("type", "")) == str(allowed.get("type", "")):
			current_step_idx = mini(steps.size(), current_step_idx + 1)
			if current_step_idx >= steps.size():
				completed = true


# ------------------------------------------------------------------------------
# FIXED SEMANTIC ENEMY MOVE CONTROLLER (ZERO FRAGILE INDICES!)
# ------------------------------------------------------------------------------

func choose_enemy_action(engine: MatchEngine) -> Dictionary:
	if engine == null or engine.state.is_empty():
		return {"type": "PASS"}

	var phase := str(engine.state.get("phase", ""))
	var rnd_key := str(int(engine.state.get("round", 1)))
	var es: Dictionary = script_data.get("enemy_script", {})

	if phase == "initiative_bid":
		var bids: Dictionary = es.get("bids", {})
		var b: Dictionary = bids.get(rnd_key, {})
		return {"type": "BID_INITIATIVE", "bid": b.duplicate(true)}

	if phase == "combat_order":
		return {"type": "CHOOSE_BATTLE", "battle_index": 0}

	if phase == "combat_priority":
		return _resolve_enemy_combat_response(engine, es.get("combat_responses", []))

	if phase == "action":
		var turns: Dictionary = es.get("action_turns", {})
		var seq: Array = turns.get(rnd_key, [])
		var cur := int(_enemy_action_cursors.get(rnd_key, 0))
		while cur < seq.size():
			var cmd: Dictionary = seq[cur]
			cur += 1
			_enemy_action_cursors[rnd_key] = cur
			var resolved := _resolve_enemy_action_cmd(engine, cmd)
			if not resolved.is_empty():
				return resolved
		return {"type": "PASS"}

	return {"type": "PASS"}


func _resolve_enemy_action_cmd(engine: MatchEngine, cmd: Dictionary) -> Dictionary:
	var op := str(cmd.get("op", "PASS"))
	match op:
		"DEPLOY":
			var cid := str(cmd.get("card_id", ""))
			var tk := str(cmd.get("target_key", ""))
			var hand: Array = engine.state["players"][1].get("hand", [])
			for i in range(hand.size()):
				if str(hand[i].get("id", "")) == cid:
					return {"type": "DEPLOY_CARD", "card_index": i, "target_key": tk}
			return {}
		"MOVE":
			var fk := str(cmd.get("from_key", ""))
			var tk := str(cmd.get("target_key", ""))
			for aid in engine.state["armies"].keys():
				var a: Dictionary = engine.state["armies"][aid]
				if int(a["owner"]) == 1 and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == fk:
					return {"type": "MOVE_ARMY", "army_id": aid, "target_key": tk}
			return {}
		"PASS":
			return {"type": "PASS"}
	return {}


func _resolve_enemy_combat_response(engine: MatchEngine, responses: Array) -> Dictionary:
	var combat: Dictionary = engine.state.get("combat", {})
	var ckey := "%d|%s" % [int(engine.state.get("round", 1)), str(combat.get("target_key", ""))]
	if ckey != _last_combat_key:
		_last_combat_key = ckey
		_enemy_combat_cursor = 0

	var stage := str(combat.get("stage", "pre_combat"))
	var stack: Array = combat.get("stack", [])
	var top_kind := str(stack[stack.size() - 1].get("kind", "")) if not stack.is_empty() else ""

	# Check matching conditional scripted responses in order
	while _enemy_combat_cursor < responses.size():
		var r: Dictionary = responses[_enemy_combat_cursor]
		if r.has("when_stage") and str(r["when_stage"]) != stage:
			break
		if r.has("when_stack_empty") and bool(r["when_stack_empty"]) != stack.is_empty():
			break
		if r.has("when_top_kind") and str(r["when_top_kind"]) != top_kind:
			break
		_enemy_combat_cursor += 1
		var op := str(r.get("op", "PASS"))
		if op == "CARD":
			var cid := str(r.get("card_id", ""))
			var hand: Array = engine.state["players"][1].get("hand", [])
			for i in range(hand.size()):
				if str(hand[i].get("id", "")) == cid:
					return {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": i}
		elif op == "FATE":
			return {"type": "COMBAT_RESPONSE", "choice": "fate"}
		return {"type": "COMBAT_RESPONSE", "choice": "pass"}

	return {"type": "COMBAT_RESPONSE", "choice": "pass"}


# ------------------------------------------------------------------------------
# LIVE DYNAMIC UI HIGHLIGHT TARGET CALCULATOR
# ------------------------------------------------------------------------------

## Auto Pass is a local control. Both lessons still advance only after the
## engine accepts the player's PASS, so cancelling never consumes a step.
func auto_pass_lesson(view: Dictionary) -> String:
	if view.get("phase") != "action" or view.active_player != view.viewer:
		return ""
	var lesson := str(get_current_step().get("allowed", {}).get("auto_pass", ""))
	if lesson == "all" or (lesson == "if_no_orders" and not view.get("order_options", {}).get("can_act", true)):
		return lesson
	return ""


func compute_ui_directive(view: Dictionary, selected_card_id: String, selected_army_key: String, bid_vals: Dictionary, inspected_hex_key: String = "") -> Dictionary:
	# Returns exact highlight instruction for MatchView / HexBoardView / TutorialOverlay!
	if not active or completed or view.is_empty():
		return {}
	var phase := str(view.get("phase", ""))
	if phase == "game_over":
		return {}

	var st := get_current_step()
	if st.is_empty():
		return {}

	# Detect when Opponent (AI) is currently executing a fixed turn so player watches smoothly!
	var waiting_enemy := false
	if phase == "action" and int(view.get("active_player", -1)) == 1:
		waiting_enemy = true
	elif phase == "combat_priority":
		var cmb: Dictionary = view.get("combat", {})
		var pside := str(cmb.get("awaiting_priority", ""))
		var pplayer := int(cmb.get("defender_idx", -1)) if pside == "defender" else int(cmb.get("attacker_idx", -1))
		if pplayer == 1:
			waiting_enemy = true

	var out := {
		"id": str(st.get("id", "")),
		"pill_prefix": str(script_data.get("pill_prefix", "BOOTCAMP")),
		"tag": str(st.get("tag", "")),
		"headline": "WATCH OPPONENT'S MOVE..." if waiting_enemy else str(st.get("headline", "")),
		"body": "The Drill Opfor is executing its turn. Watch the hex board and battle log." if waiting_enemy else str(st.get("body", "")),
		"step_num": int(st.get("step_num", 1)),
		"step_total": int(st.get("step_total", steps.size())),
		"waiting_enemy": waiting_enemy,
		"highlight_kind": "",    # "bid_plus", "bid_reset", "bid_submit", "hand_card", "hex_target", "hex_move", "pass_order", "combat_cta", "combat_fate"
		"card_id": "",
		"res_key": "",
		"from_hex": "",
		"target_hex": "",
		"action_badge": "",
	}
	if waiting_enemy:
		return out

	var allowed: Dictionary = st.get("allowed", {})
	var req_type := str(allowed.get("type", ""))
	match req_type:
		"BID_INITIATIVE":
			var req_mp := int(allowed.get("bid_manpower", 0))
			var req_tot := int(allowed.get("bid_total", 0))
			var cur_mp := int(bid_vals.get("manpower", 0))
			var cur_tot := 0
			for rk in ["manpower", "alloy", "juice", "resin"]:
				cur_tot += int(bid_vals.get(rk, 0))
			if cur_tot > req_tot or (req_tot > 0 and cur_mp > req_mp):
				out["highlight_kind"] = "bid_reset"
				out["action_badge"] = "CLICK [RESET]"
			elif cur_mp < req_mp:
				out["highlight_kind"] = "bid_plus"
				out["res_key"] = "manpower"
				out["action_badge"] = "CLICK [+] ON MANPOWER"
			else:
				out["highlight_kind"] = "bid_submit"
				out["action_badge"] = "CLICK [LOCK SECRET BID]"

		"DEPLOY_CARD":
			var cid := str(allowed.get("card_id", ""))
			var tk := str(allowed.get("target_key", ""))
			out["card_id"] = cid
			out["target_hex"] = tk
			if selected_card_id != cid:
				out["highlight_kind"] = "hand_card"
				out["action_badge"] = "1. CLICK HIGHLIGHTED CARD IN HAND"
			else:
				out["highlight_kind"] = "hex_target"
				out["action_badge"] = "2. CLICK HIGHLIGHTED HEX [%s]" % tk

		"PLAY_SUPPLY_DROP":
			var sdcid := str(allowed.get("card_id", ""))
			out["card_id"] = sdcid
			out["target_hex"] = str(view["players"][0].get("hq_key", "1,2"))
			if selected_card_id != sdcid:
				out["highlight_kind"] = "hand_card"
				out["action_badge"] = "1. CLICK [SLING-LOAD SUPPLY DROP] IN HAND"
			else:
				out["highlight_kind"] = "supply_confirm"
				out["action_badge"] = "2. CLICK CARD AGAIN (OR HQ [%s])" % str(out["target_hex"])

		"DRAW_CARD":
			out["highlight_kind"] = "draw_btn"
			out["action_badge"] = "CLICK [DRAW CARD] IN WARDECK DOCK"

		"BRIBE_ENCLAVE":
			var btk := str(allowed.get("target_key", ""))
			out["target_hex"] = btk
			if inspected_hex_key != btk:
				out["highlight_kind"] = "hex_bribe"
				out["action_badge"] = "1. CLICK NEUTRAL ENCLAVE ON [%s]" % btk
			else:
				out["highlight_kind"] = "bribe_btn"
				out["action_badge"] = "2. CLICK [BRIBE ENCLAVE] IN INSPECTOR"

		"MOVE_ARMY", "STAGE_ATTACK":
			var fk := str(allowed.get("from_key", ""))
			var tk := str(allowed.get("target_key", ""))
			out["from_hex"] = fk
			out["target_hex"] = tk
			if selected_army_key != fk:
				out["highlight_kind"] = "hex_source"
				out["action_badge"] = "1. CLICK YOUR ARMY ON [%s]" % fk
			else:
				out["highlight_kind"] = "hex_move"
				out["action_badge"] = "2. CLICK HIGHLIGHTED HEX [%s]" % tk

		"PASS":
			var lesson := auto_pass_lesson(view)
			if lesson == "all":
				out["highlight_kind"] = "auto_pass_all"
				out["action_badge"] = "CLICK [A] ALL OR PRESS A"
			elif lesson == "if_no_orders":
				out["highlight_kind"] = "auto_pass_empty"
				out["action_badge"] = "CLICK [N] IF NO ORDERS OR PRESS N"
			else:
				var label := "PASS" if int(view.get("last_passer", -1)) < 0 else "END " + str(view.order_phase).to_upper()
				out["highlight_kind"] = "pass_order"
				out["action_badge"] = "CLICK %s OR PRESS [P]" % label
				if allowed.has("auto_pass"):
					# A changed scenario may still have an order available.
					out["headline"] = "PASS TO RESOLVE THE ASSAULT"
					out["body"] = "Conditional Auto Pass waits for an empty turn. Press P to pass this turn yourself."

		"COMBAT_RESPONSE":
			var ch := str(allowed.get("choice", "pass"))
			if ch == "fate":
				out["highlight_kind"] = "combat_fate"
				out["action_badge"] = "CLICK [★ SPEND HERO FATE]"
			elif ch == "card":
				out["highlight_kind"] = "hand_card"
				out["card_id"] = str(allowed.get("card_id", ""))
				out["action_badge"] = "PLAY THE HIGHLIGHTED COUNTER FROM YOUR HAND"
			else:
				out["highlight_kind"] = "combat_cta"
				out["action_badge"] = "CLICK HIGHLIGHTED BUTTON AT BOTTOM-RIGHT ▶"

		"CONTINUE_COMBAT":
			out["highlight_kind"] = "combat_cta"
			out["action_badge"] = "CLICK [CONTINUE MATCH ▶]"

	return out

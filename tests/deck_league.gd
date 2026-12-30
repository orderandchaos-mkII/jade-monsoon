extends "res://tests/test_student_parity.gd"

## Batch worker for tools/deck_league.py. Reuse the release benchmark's match
## loop, including the embedded model and the strict failure on illegal actions.

class LeagueMatch extends MatchEngine:
	var battles := [0, 0]
	var clears := [0, 0]
	var advances := [0, 0]
	var sieges := [0, 0]

	func init_match(config: Dictionary, card_db: Node) -> Dictionary:
		var status := super.init_match(config, card_db)
		if status.ok:
			state["_sight_cache"] = FogOfWar.SightCache.new()
		return status

	# The two controllers request views without history. Skip the animation
	# queue and log audience checks, retaining all visibility checks for play.
	func _log(_message: String, _recipient := -1) -> void:
		pass

	func _emit_event(
		_kind: String, _actor: int, _from: String, _to: String, _card: String,
		_label: String, _message := "", _seen := true
	) -> void:
		pass

	func _finalize_active_combat() -> void:
		super._finalize_active_combat()
		var battle: Dictionary = state.combat
		if battle.is_neutral:
			return
		var p: int = battle.attacker_idx
		battles[p] += 1
		sieges[p] += int(battle.att_stats.get("has_siege", false))
		if battle.attacker_won:
			clears[p] += 1
			for army in state.armies.values():
				if army.owner == p and HexMath.key(Vector2i(army.x, army.y)) == battle.target_key:
					advances[p] += 1
					break


class CardMatch extends LeagueMatch:
	var opening := []
	var played := [[], []]

	func init_match(config: Dictionary, card_db: Node) -> Dictionary:
		var status := super.init_match(config, card_db)
		if status.ok:
			for p in state.players:
				opening.append(p.hand.map(func(card): return card.id))
		return status

	func execute_action(player_idx: int, action: Dictionary) -> Dictionary:
		var slot := int(action.get("card_index", -1))
		var hand: Array = state.players[player_idx].hand
		var card := str(hand[slot].id) if slot >= 0 and slot < hand.size() else ""
		var reply := super.execute_action(player_idx, action)
		if reply.ok and not card.is_empty():
			played[player_idx].append(card)
		return reply

	func record(game: Dictionary) -> void:
		game.opening = opening
		game.played = played
		game.undrawn = []
		for p in state.players:
			game.undrawn.append(p.deck.map(func(card): return card.id))


var _current: LeagueMatch
var _record_cards := false


func _match_engine() -> MatchEngine:
	_current = CardMatch.new() if _record_cards else LeagueMatch.new()
	return _current


func _run() -> void:
	var args := _parse_args()
	_record_cards = args.has("record-cards")
	var players := str(args.get("players", ""))
	var style := str(args.get("personality", "strategist")).to_upper()
	var rival := str(args.get("opponent-personality", style)).to_upper()
	# Process uptime includes Godot startup. Check between completed games.
	var budget_seconds := float(args.get("budget-seconds", 0))
	_cdb = root.get_node("CardDB")
	_cdb.ensure_loaded()
	var batch = JSON.parse_string(FileAccess.get_file_as_string(args.get("jobs", "")))
	if not batch is Dictionary or not batch.get("decks") is Array or not batch.get("jobs") is Array \
			or players not in ["neural", "heuristic", "mixed"] \
			or not DistilledAI.Personality.has(style) or not DistilledAI.Personality.has(rival) \
			or (players == "heuristic" and args.has("personality")) \
			or (players != "neural" and args.has("opponent-personality")):
		printerr("[FAIL] Invalid tournament input")
		quit(1)
		return
	_decks = batch.decks
	if players != "heuristic":
		_student = DistilledAI.new()
		if players == "neural":
			_opponent = DistilledAI.new() if rival != style or style == "RANDOM" else _student
		if not _student.is_available() or (_opponent != null and not _opponent.is_available()):
			printerr("[FAIL] Embedded model unavailable")
			quit(1)
			return
	for row in batch.jobs:
		if budget_seconds > 0 and Time.get_ticks_usec() >= budget_seconds * 1_000_000.0:
			break
		var seat := -1 if players == "heuristic" else int(row[5])
		if _student != null:
			_student.configure_personality(DistilledAI.Personality[style], int(row[2]))
		if _opponent != null and _opponent != _student:
			_opponent.configure_personality(DistilledAI.Personality[rival], int(row[2]) ^ 0x52495641)
		var result := _play(row[1], int(row[2]), int(row[3]), int(row[4]), seat)
		if result.is_empty():
			printerr("[FAIL] Incomplete match ", row)
			quit(1)
			return
		var game: Dictionary = result.sequence
		result.erase("sequence")
		game.id = int(row[0])
		game.merge(result)
		# Identify the actual pilots, including both rolls in a Random duel.
		if style != "STRATEGIST" or rival != style:
			game.personality = DistilledAI.Personality.find_key(_student.personality).to_lower()
			if _opponent != null:
				game.opponent_personality = DistilledAI.Personality.find_key(_opponent.personality).to_lower()
		game.battles = _current.battles
		game.clears = _current.clears
		game.advances = _current.advances
		game.sieges = _current.sieges
		game.vp = [_current.state.players[0].vp, _current.state.players[1].vp]
		if _current is CardMatch:
			_current.record(game)
		print("GAME ", JSON.stringify(game))
	print("[PASS] Finished batch")
	quit(0)

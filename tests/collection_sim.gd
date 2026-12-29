extends SceneTree

## Exercise real earnings, pack openings and recipes without touching a player's save.
## Replay sampled starter outcomes to separate the assumed win rate from the deck matchup.
const Simulation = preload("res://tests/simulation.gd")
const BOARDS := ["blitz", "standard", "campaign"]
const START := "2026-12-28T12:00:00" # Monday UTC
const MAX_PACKS := 2000
const WEEKLY_MATCHES := 20
const MATCHES_PER_MONTH := WEEKLY_MATCHES * (365.25 / 7.0 / 12.0)

var _store: Node
var _db: Node
var _now := 0
var _players := 100
var _win_pct := 50
var _extra_pct := 0
var _days := [0, 1, 3, 5, 6]
var _outcomes := [[], []]
var _games := RandomNumberGenerator.new()
var _choices := RandomNumberGenerator.new()


func _initialize() -> void:
	call_deferred("_run")


func _options() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg == "--weekend":
			_days = [5, 6]
			continue
		var pair := arg.split("=", true, 1)
		if pair.size() != 2 or not pair[1].is_valid_int():
			return false
		match pair[0]:
			"--players": _players = int(pair[1])
			"--wins": _win_pct = int(pair[1])
			"--extras": _extra_pct = int(pair[1])
			"--seeds": pass # Parsed by the shared simulation loop.
			_: return false
	return _players > 0 and _win_pct >= 0 and _win_pct <= 100 and _extra_pct >= 0 and _extra_pct <= 100


func _run() -> void:
	if not _options():
		printerr("Use --players=N --wins=0..100 --extras=0..100 --seeds=N [--weekend]")
		quit(2)
		return
	var per_map := Simulation.games_per_pair(4)
	if per_map == 0:
		quit(2)
		return
	_db = root.get_node("CardDB")
	_db.ensure_loaded()
	_store = root.get_node("ProfileStore")
	_store.clock = func(): return _now
	var decks: Array = _db.starter_decks.filter(func(deck): return deck.get("starter_granted", false))
	if decks.size() != 2:
		printerr("Expected two free decks to sample the match rewards")
		quit(1)
		return
	for board in BOARDS:
		for i in per_map:
			var seed_value := 416500 + (i >> 1)
			var result := Simulation.play(_db, decks[i % 2], decks[1 - i % 2], seed_value, board)
			if result.is_empty():
				quit(1)
				return
			for seat in 2:
				var receipt: Dictionary = result.engine.build_match_summary(seat)
				_outcomes[int(receipt.won)].append(receipt)
	print("%d starter games, %d accounts, %d matches over %d days/week, %d%% win chance, %d%% extra copies" % [
		_outcomes[0].size(), _players, WEEKLY_MATCHES, _days.size(), _win_pct, _extra_pct])
	var totals := {"First copies": [], "Full playset": []}
	for i in _players:
		var milestones := _simulate(i)
		if milestones.size() != totals.size():
			printerr("Collection failed for account ", i)
			quit(1)
			return
		for goal in totals:
			totals[goal].append(milestones[goal])
	for goal in totals:
		var matches: Array = totals[goal].map(func(m): return m.matches)
		var packs: Array = totals[goal].map(func(m): return m.paid)
		packs.sort()
		matches.sort()
		var median := ceili(_players * 0.5) - 1
		var middle := int(matches[median])
		var months := middle / MATCHES_PER_MONTH
		print("%s · %d matches (p10–p90 %d–%d) · %.1f weeks · %.2f months · %d packs bought with Scrip" % [
			goal, middle, matches[ceili(_players * 0.1) - 1], matches[ceili(_players * 0.9) - 1],
			float(middle) / WEEKLY_MATCHES, months, packs[median]])
		# Report drift only for the standard collection plan.
		if goal == "First copies" and _players >= 64 and _extra_pct == 0 and _win_pct == 50 and _days.size() == 5:
			var target := roundi(MATCHES_PER_MONTH * 4)
			print("Four-month goal · %d/%d accounts complete by match %d" % [
				matches.bsearch(target, false), _players, target])
			if absf(months - 4.0) > 0.5:
				push_warning("Median first-copy collection time is more than half a month from the four-month goal.")
	quit()


func _simulate(index: int) -> Dictionary:
	var origin := Time.get_unix_time_from_datetime_string(START) + (index % 4) * 7 * 86400
	_now = origin + _days[0] * 86400
	_store.reset_for_testing()
	_store.claim_tutorial_reward()
	_store.claim_tutorial_reward("advanced_ops_02")
	# Changing crafting preferences must never change later pulls or match results.
	_store._rng.seed = 319733 + index
	_games.seed = 934041 + index
	_choices.seed = 551400 + index
	var matches := 0
	var milestones := {}
	var free_packs: int = _store.data.unopened_packs.size()
	for pack in range(1, MAX_PACKS + 1):
		var free: bool = not _store.data.unopened_packs.is_empty()
		while not free and _store.data.scrip < _store.PACK_PRICE_SCRIP:
			var day := (matches / WEEKLY_MATCHES) * 7 + int(_days[(matches % WEEKLY_MATCHES) * _days.size() / WEEKLY_MATCHES])
			_now = origin + day * 86400
			var examples: Array = _outcomes[int(_games.randi_range(1, 100) <= _win_pct)]
			var reward: Dictionary = _store.record_match_result(examples[_games.randi_range(0, examples.size() - 1)])
			if reward.get("total_scrip", 0) <= 0:
				return {}
			matches += 1
		var product: String = _store.data.unopened_packs[0] if free else "supply_drop"
		if not _store.buy_and_open_pack(product, free).ok:
			return {}
		if pack % 5 == 0 and not _spend():
			return {}
		if milestones.is_empty() and _store.data.owned_cards.size() == _db.card_list.size():
			milestones["First copies"] = {"matches": matches, "paid": pack - free_packs}
		if not milestones.is_empty() and _full():
			milestones["Full playset"] = {"matches": matches, "paid": pack - free_packs}
			return milestones
	return {}


func _spend() -> bool:
	# Random among missing names or additional copies. No card ratings or voluntary burns.
	var options := {}
	for grade in _store.MIXED_ODDS:
		options[grade] = [[], []]
	for card in _db.card_list:
		var owned: int = _store.get_owned_count(card.id)
		if owned < _store._copy_limit(card):
			options[card.rarity][int(owned > 0)].append(card)
	for grade in options:
		var choices: Array = options[grade]
		while _store.get_shard_count(grade) >= _store.SHARDS_PER_CARD:
			var category := int(_choices.randi_range(1, 100) <= _extra_pct)
			if choices[category].is_empty():
				category = 1 - category
			if choices[category].is_empty():
				break
			var pool: Array = choices[category]
			var card: Dictionary = pool.pop_at(_choices.randi_range(0, pool.size() - 1))
			var crafted: Dictionary = _store.craft_card(card.id)
			if not crafted.ok:
				return false
			if crafted.owned_now < _store._copy_limit(card):
				choices[1].append(card)
	return true


func _full() -> bool:
	for card in _db.card_list:
		if _store.get_owned_count(card.id) != _store._copy_limit(card):
			return false
	return true

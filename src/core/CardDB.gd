extends Node

## Loads and indexes all Factions, Cards, and Starter Decks from res://data/*.json.

var factions: Dictionary = {}       # faction_id -> Dictionary
var faction_order: Array[String] = []
var cards: Dictionary = {}          # card_id -> Dictionary
var card_list: Array[Dictionary] = []
var starter_decks: Array[Dictionary] = []
var _art_cache: Dictionary = {}     # card_id -> Texture2D (or null)
var _loaded: bool = false


func _ready() -> void:
	ensure_loaded()


func ensure_loaded() -> void:
	if _loaded:
		return
	_load_factions()
	_load_cards()
	_load_starter_decks()
	_loaded = true


func _read_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("CardDB: Failed to open " + path)
		return null
	var text := file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(text)
	if parsed == null:
		push_error("CardDB: Failed to parse JSON at " + path)
	return parsed


func _load_factions() -> void:
	factions.clear()
	faction_order.clear()
	var data = _read_json("res://data/factions.json")
	if data is Dictionary and data.has("factions"):
		for f in data["factions"]:
			var fid: String = str(f.get("id", ""))
			factions[fid] = f
			faction_order.append(fid)


func _load_cards() -> void:
	cards.clear()
	card_list.clear()
	var data = _read_json("res://data/cards.json")
	if data is Dictionary and data.has("cards"):
		for c in data["cards"]:
			var cid: String = str(c.get("id", ""))
			cards[cid] = c
			card_list.append(c)


func _load_starter_decks() -> void:
	starter_decks.clear()
	var data = _read_json("res://data/starter_decks.json")
	if data is Dictionary and data.has("starter_decks"):
		for d in data["starter_decks"]:
			# Filter out any zero-count entries defensively
			var clean_cards: Array = []
			for entry in d.get("cards", []):
				if int(entry.get("count", 0)) > 0:
					clean_cards.append(entry)
			var copy_d: Dictionary = d.duplicate(true)
			copy_d["cards"] = clean_cards
			starter_decks.append(copy_d)


func get_card(card_id: String) -> Dictionary:
	ensure_loaded()
	return cards.get(card_id, {})


func get_faction(faction_id: String) -> Dictionary:
	ensure_loaded()
	return factions.get(faction_id, {})


func get_cards_by_faction(faction_id: String) -> Array[Dictionary]:
	ensure_loaded()
	var result: Array[Dictionary] = []
	for c in card_list:
		if str(c.get("faction", "")) == faction_id:
			result.append(c)
	return result


func get_hq_cards(allowed_factions: Array = []) -> Array[Dictionary]:
	ensure_loaded()
	var result: Array[Dictionary] = []
	for c in card_list:
		if str(c.get("card_type", "")) == "hq":
			if allowed_factions.is_empty() or allowed_factions.has(str(c.get("faction", ""))):
				result.append(c)
	return result


func expand_deck_to_card_ids(deck: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for entry in deck.get("cards", []):
		var cid := str(entry.get("id", ""))
		var cnt := int(entry.get("count", 0))
		for _i in range(cnt):
			ids.append(cid)
	return ids


func format_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	var order := [["manpower", "MP"], ["alloy", "AL"], ["juice", "JU"], ["resin", "RS"]]
	for item in order:
		var val := int(cost.get(item[0], 0))
		if val > 0:
			parts.append("%d%s" % [val, item[1]])
	return " ".join(parts) if not parts.is_empty() else "FREE"


func get_card_art(card_id: String) -> Texture2D:
	if _art_cache.has(card_id):
		return _art_cache[card_id]
	var tex := _load_texture("res://assets/art/cards/%s.png" % card_id)
	if tex == null:
		# Fallback to bespoke faction-archetype illustration so all 70 cards have full painted art
		var card := get_card(card_id)
		var arch_id := _archetype_art_id(card)
		if arch_id != "":
			tex = _load_texture("res://assets/art/cards/%s.png" % arch_id)
	_art_cache[card_id] = tex
	return tex


func get_card_depth(card_id: String) -> Texture2D:
	var ck := "depth_" + card_id
	if _art_cache.has(ck):
		return _art_cache[ck]
	var tex := _load_texture("res://assets/art/depth/%s_depth.png" % card_id)
	if tex == null:
		var arch_id := _archetype_art_id(get_card(card_id))
		if arch_id != "":
			tex = _load_texture("res://assets/art/depth/%s_depth.png" % arch_id)
	_art_cache[ck] = tex
	return tex


func get_card_fg(card_id: String) -> Texture2D:
	var ck := "fg_" + card_id
	if _art_cache.has(ck):
		return _art_cache[ck]
	var tex := _load_texture("res://assets/art/depth/%s_fg.png" % card_id)
	if tex == null:
		var arch_id := _archetype_art_id(get_card(card_id))
		if arch_id != "":
			tex = _load_texture("res://assets/art/depth/%s_fg.png" % arch_id)
	_art_cache[ck] = tex
	return tex


func get_card_bg(card_id: String) -> Texture2D:
	var ck := "bg_" + card_id
	if _art_cache.has(ck):
		return _art_cache[ck]
	var tex := _load_texture("res://assets/art/depth/%s_bg.png" % card_id)
	if tex == null:
		var arch_id := _archetype_art_id(get_card(card_id))
		if arch_id != "":
			tex = _load_texture("res://assets/art/depth/%s_bg.png" % arch_id)
	_art_cache[ck] = tex
	return tex


func get_default_holo_style(_card: Dictionary, is_foil: bool) -> int:
	return 2 if is_foil else 0 # Sunpillar foil for all holographic cards, Matte for standard cards


func get_ui_art(art_name: String) -> Texture2D:
	var ck := "ui_" + art_name
	if _art_cache.has(ck):
		return _art_cache[ck]
	var tex := _load_texture("res://assets/art/ui/%s.png" % art_name)
	_art_cache[ck] = tex
	return tex


func get_terrain_art(terrain_id: String) -> Texture2D:
	var ck := "ter_" + terrain_id
	if _art_cache.has(ck):
		return _art_cache[ck]
	var tex := _load_texture("res://assets/art/terrain/terrain_%s.png" % terrain_id)
	if tex == null:
		tex = _load_texture("res://assets/art/terrain/%s.png" % terrain_id)
	_art_cache[ck] = tex
	return tex


func _load_texture(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var loaded = ResourceLoader.load(res_path)
		if loaded is Texture2D:
			return loaded
	if FileAccess.file_exists(res_path):
		var abs_path := ProjectSettings.globalize_path(res_path)
		var img := Image.new()
		if img.load(abs_path) == OK:
			return ImageTexture.create_from_image(img)
	return null


func _archetype_art_id(card: Dictionary) -> String:
	if card.is_empty():
		return ""
	var f := str(card.get("faction", ""))
	var ct := str(card.get("card_type", ""))
	var sub := str(card.get("subtype", ""))
	if f == "neutral":
		if ct == "facility":
			return "riv_outpost" if sub == "outpost" else "kur_market"
		if ct == "hero":
			return "kur_hero_mira"
		if ct == "tech":
			return "sol_tech_shield"
		if ct == "event":
			return "riv_event_airdrop"
		if sub in ["air"]:
			return "riv_spooky"
		if sub in ["armor"]:
			return "riv_amtrac_apc"
		return "riv_tunnel_rats"
	match f:
		"solari":
			if ct == "event":
				return "sol_event_lance"
			if ct == "tech":
				return "sol_tech_shield"
			if ct == "facility":
				return "sol_outpost"
			if sub in ["armor", "artillery", "combat"]:
				return "sol_dreadnought"
			return "sol_fusiliers"
		"riverine":
			if ct == "event":
				return "riv_event_napalm"
			if ct == "tech":
				return "riv_tech_phosphor"
			if ct == "facility":
				return "riv_outpost"
			if sub in ["air", "armor", "combat"]:
				return "riv_spooky"
			return "riv_grunts"
		"mycelial":
			if ct == "event":
				return "myc_event_bloom_drop"
			if ct == "tech":
				return "myc_tech_carapace"
			if ct == "facility":
				return "myc_outpost"
			if sub in ["artillery", "armor", "combat"]:
				return "myc_goliath"
			return "myc_spore_belcher"
		"kuronoir":
			if ct == "event":
				return "kur_event_blackout"
			if ct == "tech":
				return "kur_tech_cloak"
			if ct == "facility":
				return "kur_market"
			if sub in ["air", "armor", "combat"]:
				return "kur_flak_trike"
			return "kur_hero_rei"
		"rusted":
			if ct == "event":
				return "rus_event_overdrive"
			if ct == "tech":
				return "rus_tech_plating"
			if ct == "facility":
				return "rus_silo"
			if sub in ["armor", "artillery", "combat"]:
				return "rus_colossus"
			return "rus_foundry_crawler"
	return "sol_fusiliers"


func clear_art_cache() -> void:
	_art_cache.clear()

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


const ENCLAVE_ART_MAP := {
	"neutral_raiders": "merc_raiders",
	"neutral_skiff": "merc_gunship",
	"neutral_hermits": "merc_scouts",
	"neutral_walker": "merc_siege_crawler",
}


func get_card_art(card_id: String) -> Texture2D:
	if _art_cache.has(card_id):
		return _art_cache[card_id]
	var art_key: String = str(ENCLAVE_ART_MAP.get(card_id, card_id))
	var tex := _load_texture("res://assets/art/cards/%s.png" % art_key)
	if tex == null:
		# Fallback to bespoke faction-archetype illustration so all cards have full painted art
		var card := get_card(art_key)
		var arch_id := _archetype_art_id(card)
		if arch_id != "":
			tex = _load_texture("res://assets/art/cards/%s.png" % arch_id)
	_art_cache[card_id] = tex
	return tex


func get_card_depth(card_id: String) -> Texture2D:
	var ck := "depth_" + card_id
	if _art_cache.has(ck):
		return _art_cache[ck]
	var art_key: String = str(ENCLAVE_ART_MAP.get(card_id, card_id))
	var tex := _load_texture("res://assets/art/depth/%s_depth.png" % art_key)
	if tex == null:
		var arch_id := _archetype_art_id(get_card(art_key))
		if arch_id != "":
			tex = _load_texture("res://assets/art/depth/%s_depth.png" % arch_id)
	_art_cache[ck] = tex
	return tex


func get_card_fg(card_id: String) -> Texture2D:
	var ck := "fg_" + card_id
	if _art_cache.has(ck):
		return _art_cache[ck]
	var art_key: String = str(ENCLAVE_ART_MAP.get(card_id, card_id))
	var tex := _load_texture("res://assets/art/depth/%s_fg.png" % art_key)
	if tex == null:
		var arch_id := _archetype_art_id(get_card(art_key))
		if arch_id != "":
			tex = _load_texture("res://assets/art/depth/%s_fg.png" % arch_id)
	_art_cache[ck] = tex
	return tex


func get_card_bg(card_id: String) -> Texture2D:
	var ck := "bg_" + card_id
	if _art_cache.has(ck):
		return _art_cache[ck]
	var art_key: String = str(ENCLAVE_ART_MAP.get(card_id, card_id))
	var tex := _load_texture("res://assets/art/depth/%s_bg.png" % art_key)
	if tex == null:
		var arch_id := _archetype_art_id(get_card(art_key))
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
	var gold_facs: Array = card.get("coalition_factions", [])
	if gold_facs.size() >= 2:
		var a := str(gold_facs[0]).substr(0, 3)
		var b := str(gold_facs[1]).substr(0, 3)
		var gkey := "gold_%s_%s" % [a, b]
		if FileAccess.file_exists("res://assets/art/cards/%s.png" % gkey):
			return gkey
	if f == "neutral":
		if ct == "facility":
			return "merc_exchange" if sub in ["market", "intel"] else "merc_fob"
		if ct == "hero":
			return "merc_hero_vance"
		if ct == "tech":
			return "merc_tech_kit"
		if ct == "event" or ct == "tactic":
			return "merc_event_convoy"
		if sub == "air":
			return "merc_gunship"
		if sub == "artillery":
			return "merc_flak_rig"
		if sub == "armor":
			return "merc_apc"
		if sub == "recon":
			return "merc_sapper"
		return "merc_raiders"
	match f:
		"solari":
			if ct == "hq":
				return "sol_hq_helios"
			if ct == "hero":
				return "sol_hero_valerius" if sub == "commander" else "sol_hero_sable"
			if ct == "event":
				if sub == "counter":
					return "sol_event_counter"
				if sub == "reinforcement":
					return "sol_event_drop_pod"
				if sub == "supply_drop":
					return "sol_event_supply"
				if sub in ["ward", "extraction"]:
					return "sol_event_shield"
				if sub in ["weather", "recovery"]:
					return "sol_event_ion_storm"
				return "sol_event_lance"
			if ct == "tactic":
				return "sol_tactic_salvo"
			if ct == "tech":
				return "sol_tech_ram" if "siege" in str(card.get("id", "")) or "ram" in str(card.get("id", "")) else "sol_tech_shield"
			if ct == "facility":
				return "sol_airbase" if sub in ["airbase", "silo"] else ("sol_college" if sub in ["college", "intel"] else "sol_outpost")
			if sub == "air":
				return "sol_flak_skiff"
			if sub == "artillery":
				return "sol_howitzer"
			if sub == "recon":
				return "sol_outriders"
			if sub == "armor":
				return "sol_dreadnought" if int(card.get("tier", 1)) >= 3 else "sol_cataphract"
			return "sol_drop_lancers" if int(card.get("tier", 1)) >= 2 else "sol_fusiliers"
		"riverine":
			if ct == "hq":
				return "riv_hq_mekong"
			if ct == "hero":
				return "riv_hero_kowalski" if sub == "commander" else "riv_hero_doc"
			if ct == "event":
				if sub == "counter":
					return "riv_event_chaff"
				if sub == "reinforcement":
					return "riv_event_reinforce"
				if sub == "supply_drop":
					return "riv_event_airdrop"
				if sub in ["extraction", "recovery"]:
					return "riv_event_dustoff"
				return "riv_event_napalm"
			if ct == "tactic":
				return "riv_tactic_broken_arrow"
			if ct == "tech":
				return "riv_tech_flakpod" if "chaff" in str(card.get("id", "")) else "riv_tech_phosphor"
			if ct == "facility":
				return "riv_silo" if sub in ["silo", "airbase"] else ("riv_lab" if sub in ["lab", "college"] else "riv_outpost")
			if sub == "air":
				return "riv_spooky" if int(card.get("tier", 1)) >= 3 else "riv_huey"
			if sub == "artillery":
				return "riv_puff_mortar"
			if sub == "recon":
				return "riv_lrrp"
			if sub == "armor":
				return "riv_gunboat" if "barge" in str(card.get("id", "")) or "monitor" in str(card.get("id", "")) else "riv_amtrac_apc"
			return "riv_tunnel_rats" if int(card.get("tier", 1)) >= 2 else "riv_grunts"
		"mycelial":
			if ct == "hq":
				return "myc_hq_heart"
			if ct == "hero":
				return "myc_hero_vesper" if sub == "commander" else "myc_hero_bloom"
			if ct == "event":
				if sub == "counter":
					return "myc_event_jam"
				if sub == "reinforcement":
					return "myc_event_bloom_drop"
				if sub == "supply_drop":
					return "myc_event_nutrients"
				if sub in ["recovery", "regen"]:
					return "myc_event_rebirth"
				return "myc_event_mire"
			if ct == "tactic":
				return "myc_tactic_bloom"
			if ct == "tech":
				return "myc_tech_sporesac" if "nectar" in str(card.get("id", "")) else "myc_tech_carapace"
			if ct == "facility":
				return "myc_rootgate" if sub in ["silo", "wormhole"] else ("myc_lab" if sub in ["lab", "intel"] else "myc_outpost")
			if sub == "air":
				return "myc_wasp"
			if sub == "artillery":
				return "myc_mortar"
			if sub == "recon":
				return "myc_moth"
			if sub == "armor":
				return "myc_goliath" if int(card.get("tier", 1)) >= 3 else "myc_spine_hydra"
			return "myc_stalker" if int(card.get("tier", 1)) >= 2 else "myc_drones"
		"kuronoir":
			if ct == "hq":
				return "kur_hq_penthouse"
			if ct == "hero":
				return "kur_hero_rei" if sub == "spy" else "kur_hero_broker"
			if ct == "event":
				if sub == "counter":
					return "kur_event_blackout"
				if sub == "reinforcement":
					return "kur_event_ambush"
				if sub == "supply_drop":
					return "kur_event_dead_drop"
				if sub in ["extraction", "deception"]:
					return "kur_event_decoy"
				return "kur_event_bounty"
			if ct == "tactic":
				return "kur_tactic_rigged"
			if ct == "tech":
				return "kur_tech_signet" if "bribe" in str(card.get("id", "")) else "kur_tech_cloak"
			if ct == "facility":
				return "kur_market" if sub in ["market", "silo"] else ("kur_intel" if sub in ["intel", "lab"] else "kur_outpost")
			if sub == "air":
				return "kur_skimmer"
			if sub == "recon":
				return "kur_ghost"
			if sub == "armor":
				return "kur_specter" if int(card.get("tier", 1)) >= 3 else "kur_jammer"
			return "kur_blade" if int(card.get("tier", 1)) >= 2 else "kur_fixers"
		"rusted":
			if ct == "hq":
				return "rus_hq_kiln"
			if ct == "hero":
				return "rus_hero_kilnmaster" if sub == "commander" else "rus_hero_archivist"
			if ct == "event":
				if sub == "counter":
					return "rus_event_flak"
				if sub == "reinforcement":
					return "rus_event_crawler"
				if sub == "supply_drop":
					return "rus_event_salvage"
				if sub in ["repair", "recovery"]:
					return "rus_event_weld"
				return "rus_event_overdrive"
			if ct == "tactic":
				return "rus_tactic_overclock"
			if ct == "tech":
				return "rus_tech_siegeclaw" if "drill" in str(card.get("id", "")) else "rus_tech_plating"
			if ct == "facility":
				return "rus_silo" if sub in ["silo", "market"] else ("rus_lab" if sub in ["lab", "college"] else "rus_outpost")
			if sub == "air":
				return "rus_carrier"
			if sub == "artillery":
				return "rus_rail"
			if sub == "recon":
				return "rus_seeker"
			if sub == "armor":
				return "rus_colossus" if int(card.get("tier", 1)) >= 3 else "rus_crusher"
			return "rus_foundry_crawler" if int(card.get("tier", 1)) >= 2 else "rus_chassis"
	return "sol_fusiliers"


func clear_art_cache() -> void:
	_art_cache.clear()

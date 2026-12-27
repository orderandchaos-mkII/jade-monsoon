extends Node

## Loads and indexes all Factions, Cards, and Starter Decks from res://data/*.json.

const ART_CACHE_LIMIT := 48

var factions: Dictionary = {}       # faction_id -> Dictionary
var faction_order: Array[String] = []
var cards: Dictionary = {}          # card_id -> Dictionary
var card_list: Array[Dictionary] = []
var starter_decks: Array[Dictionary] = []
var _art_cache: Dictionary = {}     # Resource path -> Texture2D, oldest first.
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


func get_hq_cards(allowed_factions: Array = []) -> Array[Dictionary]:
	ensure_loaded()
	var result: Array[Dictionary] = []
	for c in card_list:
		if str(c.get("card_type", "")) == "hq":
			if allowed_factions.is_empty() or allowed_factions.has(str(c.get("faction", ""))):
				result.append(c)
	return result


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
	var key: String = ENCLAVE_ART_MAP.get(card_id, card_id)
	return _load_texture("res://assets/art/cards/%s.png" % key) if key != "" else null


## Only foils request these textures. Single-layer cards use their full illustration
## with the depth map. Never substitute a different card's cutout for missing art.
func get_foil_images(card_id: String) -> Dictionary:
	var key: String = ENCLAVE_ART_MAP.get(card_id, card_id)
	var layered := int(get_card(key).get("foil_layers", 2)) == 2
	var base: Texture2D
	var cutout: Texture2D
	if layered:
		base = _load_texture("res://assets/art/depth/%s_bg.png" % key)
		cutout = _load_texture("res://assets/art/depth/%s_fg.png" % key)
	if base == null or cutout == null:
		base = get_card_art(key)
		cutout = null
	return {
		"base": base,
		"cutout": cutout,
		"depth": _load_texture("res://assets/art/depth/%s_depth.png" % key),
	}


func get_ui_art(art_name: String) -> Texture2D:
	return _load_texture("res://assets/art/ui/%s.png" % art_name)


func get_terrain_art(terrain_id: String) -> Texture2D:
	var prefix := "" if terrain_id.begins_with("hex_") else "terrain_"
	return _load_texture("res://assets/art/terrain/%s%s.png" % [prefix, terrain_id])


## Release the previous screen's art. Live controls keep their own textures.
func clear_art_cache() -> void:
	_art_cache.clear()


func _load_texture(path: String) -> Texture2D:
	var tex: Texture2D = _art_cache.get(path)
	if tex != null:
		# Dictionaries preserve insertion order. Refresh the entry on a hit.
		_art_cache.erase(path)
		_art_cache[path] = tex
		return tex
	if ResourceLoader.exists(path):
		tex = ResourceLoader.load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var image := Image.load_from_file(ProjectSettings.globalize_path(path))
		if image != null:
			tex = ImageTexture.create_from_image(image)
	if tex != null:
		# Visible nodes hold their own references. Bound only the retained cache.
		while _art_cache.size() >= ART_CACHE_LIMIT:
			_art_cache.erase(_art_cache.keys()[0])
		_art_cache[path] = tex
	return tex

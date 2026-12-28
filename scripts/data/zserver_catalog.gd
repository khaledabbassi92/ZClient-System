class_name ZServerCatalog
extends RefCounted
## Mirror of ZServer-Engine config/content/{weapons,zombies,items,sectors}.toml.
## Hydrated dynamically from GET /api/v1/catalog on login with static fallbacks.

const WEAPON_ORDER: Array[String] = [
	"M9_SIDEARM",
	"MK18_CARBINE",
	"M24_MARKSMAN",
	"FRAG_LAUNCHER",
	"COMBAT_KNIFE",
]

const WEAPONS: Dictionary = {
	"M9_SIDEARM": {
		"display_name": "M9 Tactical Sidearm",
		"short": "M9",
		"damage_type": "ballistic",
		"base_damage": 28.0,
		"headshot_mult": 1.9,
		"fire_interval_ms": 220,
		"max_range": 38.0,
		"unlock_level": 1,
		"recoil": 0.018,
	},
	"MK18_CARBINE": {
		"display_name": "MK18 Containment Carbine",
		"short": "MK18",
		"damage_type": "ballistic",
		"base_damage": 34.0,
		"headshot_mult": 1.85,
		"fire_interval_ms": 110,
		"max_range": 55.0,
		"unlock_level": 1,
		"recoil": 0.014,
	},
	"M24_MARKSMAN": {
		"display_name": "M24 Recon Rifle",
		"short": "M24",
		"damage_type": "precision",
		"base_damage": 95.0,
		"headshot_mult": 2.4,
		"fire_interval_ms": 650,
		"max_range": 95.0,
		"unlock_level": 5,
		"recoil": 0.042,
	},
	"FRAG_LAUNCHER": {
		"display_name": "M320 Breacher Launcher",
		"short": "M320",
		"damage_type": "explosive",
		"base_damage": 140.0,
		"headshot_mult": 1.1,
		"fire_interval_ms": 1100,
		"max_range": 45.0,
		"unlock_level": 8,
		"recoil": 0.055,
	},
	"COMBAT_KNIFE": {
		"display_name": "K-Bar Containment Blade",
		"short": "K-Bar",
		"damage_type": "melee",
		"base_damage": 55.0,
		"headshot_mult": 1.5,
		"fire_interval_ms": 350,
		"max_range": 2.8,
		"unlock_level": 1,
		"recoil": 0.008,
	},
}

const ARCHETYPES: Dictionary = {
	"DRONE": { "height": 1.80, "radius": 0.42, "color": Color(0.52, 0.80, 0.09) },
	"STALKER": { "height": 1.65, "radius": 0.36, "color": Color(0.96, 0.62, 0.04) },
	"BULWARK": { "height": 2.15, "radius": 0.62, "color": Color(0.94, 0.27, 0.27) },
	"BILE_CASTER": { "height": 1.90, "radius": 0.46, "color": Color(0.06, 0.73, 0.51) },
	"SYNAPSE_NODE": { "height": 2.00, "radius": 0.50, "color": Color(0.66, 0.33, 0.97) },
	"APEX_STRAIN": { "height": 2.75, "radius": 0.78, "color": Color(0.86, 0.15, 0.15) },
}

static var _live_items: Dictionary = {}
static var _live_items_list: Array = []
static var _live_sectors: Dictionary = {}
static var _live_sectors_list: Array = []
static var _live_weapons: Dictionary = {}

static func sync_from_server(payload: Dictionary) -> void:
	if payload.has("items") and payload["items"] is Array:
		_live_items.clear()
		_live_items_list = payload["items"]
		for item in _live_items_list:
			if item is Dictionary and item.has("id"):
				_live_items[String(item["id"])] = item
	if payload.has("sectors") and payload["sectors"] is Array:
		_live_sectors.clear()
		_live_sectors_list = payload["sectors"]
		for sec in _live_sectors_list:
			if sec is Dictionary and sec.has("id"):
				_live_sectors[String(sec["id"])] = sec
	if payload.has("weapons") and payload["weapons"] is Array:
		_live_weapons.clear()
		for w in payload["weapons"]:
			if w is Dictionary and w.has("id"):
				_live_weapons[String(w["id"])] = w

static func get_weapon(weapon_id: String) -> Dictionary:
	var base: Dictionary = WEAPONS.get(weapon_id, WEAPONS["MK18_CARBINE"]).duplicate()
	if _live_weapons.has(weapon_id):
		var lw: Dictionary = _live_weapons[weapon_id]
		if lw.has("display_name"):
			base["display_name"] = String(lw["display_name"])
		if lw.has("damage_type"):
			base["damage_type"] = String(lw["damage_type"])
		if lw.has("headshot_multiplier"):
			base["headshot_mult"] = float(lw["headshot_multiplier"])
		if lw.has("fire_interval_ms"):
			base["fire_interval_ms"] = int(lw["fire_interval_ms"])
		if lw.has("max_range"):
			base["max_range"] = float(lw["max_range"])
		if lw.has("unlock_level"):
			base["unlock_level"] = int(lw["unlock_level"])
		if lw.has("base_damage"):
			base["base_damage"] = float(lw["base_damage"])
		if lw.has("required_permission"):
			base["required_permission"] = lw["required_permission"]
	return base

static func get_live_weapon_ids() -> Array[String]:
	var out: Array[String] = []
	for wid in WEAPON_ORDER:
		if _live_weapons.is_empty() or _live_weapons.has(wid):
			out.append(wid)
	for wid in _live_weapons.keys():
		var s: String = String(wid)
		if not out.has(s):
			out.append(s)
	return out

static func get_archetype_visual(archetype_id: String) -> Dictionary:
	return ARCHETYPES.get(archetype_id, ARCHETYPES["DRONE"])

static func get_item(item_id: String) -> Dictionary:
	return _live_items.get(item_id, {})

static func get_all_items() -> Array:
	return _live_items_list

static func get_sector(sector_id: String) -> Dictionary:
	return _live_sectors.get(sector_id, {})

static func get_all_sectors() -> Array:
	return _live_sectors_list

static func is_weapon_unlocked(weapon_id: String, level: int, unlocked_list: Array) -> bool:
	if unlocked_list.has(weapon_id):
		return true
	var w: Dictionary = get_weapon(weapon_id)
	return level >= int(w.get("unlock_level", 1))

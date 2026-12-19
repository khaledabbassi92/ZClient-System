class_name ZServerCatalog
extends RefCounted
## Static mirror of ZServer-Engine config/content/weapons.toml & zombies.toml.
## Keeps weapon cooldowns, ranges, and zombie capsule dimensions synced with the Rust server.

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

static func get_weapon(weapon_id: String) -> Dictionary:
	return WEAPONS.get(weapon_id, WEAPONS["MK18_CARBINE"])

static func get_archetype_visual(archetype_id: String) -> Dictionary:
	return ARCHETYPES.get(archetype_id, ARCHETYPES["DRONE"])

class_name EntState
extends RefCounted
## State of one entity (player or zombie) inside a snapshot.

var id: int = 0                # zombies: entity_id
var key: String = ""           # players: account_id
var is_player: bool = false
var name: String = ""
var pos: Vector3 = Vector3.ZERO
var aim: Vector3 = Vector3.FORWARD
var hp: float = 100.0
var max_hp: float = 100.0
var alive: bool = true
var weapon: String = ""
var level: int = 1
var last_fire_ms: int = 0
var archetype: String = ""
var role: String = ""
var rallied: bool = false
var speed: float = 0.0

static func from_player(d: Dictionary) -> EntState:
	var e := EntState.new()
	e.is_player = true
	e.key = str(d.get("account_id", ""))
	e.name = str(d.get("username", "?"))
	e.pos = Snap.vec3(d.get("position"))
	e.aim = Snap.vec3(d.get("aim_dir"))
	e.hp = float(d.get("hp", 0.0))
	e.max_hp = maxf(1.0, float(d.get("max_hp", 100.0)))
	e.alive = bool(d.get("alive", true))
	e.weapon = str(d.get("equipped_weapon", ""))
	e.level = int(d.get("level", 1))
	e.last_fire_ms = int(d.get("last_fire_ms", 0))
	return e

static func from_zombie(d: Dictionary) -> EntState:
	var e := EntState.new()
	e.id = int(d.get("entity_id", 0))
	e.name = str(d.get("codename", "?"))
	e.archetype = str(d.get("archetype_id", ""))
	e.role = str(d.get("role", ""))
	e.pos = Snap.vec3(d.get("position"))
	e.hp = float(d.get("hp", 0.0))
	e.max_hp = maxf(1.0, float(d.get("max_hp", 1.0)))
	e.rallied = bool(d.get("rallied", false))
	e.speed = float(d.get("move_speed", 0.0))
	e.alive = e.hp > 0.0
	return e

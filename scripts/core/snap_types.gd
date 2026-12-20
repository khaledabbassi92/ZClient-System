class_name Snap
extends RefCounted
## One parsed world snapshot. Entities are typed objects (cheaper and safer than raw dicts).

var tick: int = 0
var t_ms: float = 0.0          # server time of this snapshot
var recv_ms: float = 0.0       # local time it arrived
var wave: int = 0
var phase: String = "lobby"
var phase_remaining: float = 0.0
var difficulty: String = ""
var alive_players: int = 0
var alive_zombies: int = 0
var mutations: Array = []
var event_name: String = ""
var players: Dictionary = {}   # String account_id -> EntState
var zombies: Dictionary = {}   # int entity_id -> EntState

static func vec3(d: Variant) -> Vector3:
	if typeof(d) != TYPE_DICTIONARY:
		return Vector3.ZERO
	return Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))

static func parse(msg: Dictionary, tick_ms: float, recv_time_ms: float) -> Snap:
	var s := Snap.new()
	s.tick = int(msg.get("tick", 0))
	s.t_ms = float(s.tick) * tick_ms
	s.recv_ms = recv_time_ms
	s.wave = int(msg.get("wave_number", 0))
	s.phase = str(msg.get("phase", "lobby"))
	s.phase_remaining = float(msg.get("phase_remaining_secs", 0.0))
	s.difficulty = str(msg.get("difficulty", ""))
	s.alive_players = int(msg.get("alive_players", 0))
	s.alive_zombies = int(msg.get("alive_zombies", 0))
	s.mutations = msg.get("active_mutations", [])
	var ev: Variant = msg.get("active_event", null)
	if typeof(ev) == TYPE_DICTIONARY:
		s.event_name = str(ev.get("display_name", ev.get("id", "")))
	for p in msg.get("players", []):
		var e := EntState.from_player(p)
		s.players[e.key] = e
	for z in msg.get("zombies", []):
		var e := EntState.from_zombie(z)
		s.zombies[e.id] = e
	return s

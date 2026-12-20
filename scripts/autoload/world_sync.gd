extends Node
## Authoritative world state as seen from the client.
##
## Owns the snapshot buffer and the server clock. Nothing here creates scene nodes: views
## (WorldView, HUD, audio...) READ interpolated values from here every frame and listen to the
## events it emits. That separation is what lets models/animations be dropped in later without
## touching any sync code.

var buffer: SnapshotBuffer = SnapshotBuffer.new()
var clock: ClockSync = ClockSync.new()
var latest: Snap = null          # newest snapshot received (raw, not interpolated)
var me: EntState = null          # our entity in `latest`
var me_key: String = ""
var tick_ms: float = 50.0
var render_ms: float = 0.0       # the server time we are currently *drawing*

var _last_wave: int = -1
var _last_phase: String = ""
var _prev_hp: float = -1.0
var _prev_alive: bool = true
var _prev_fire: Dictionary = {}  # player key -> last_fire_ms
var resets: int = 0
var reconcile_count: int = 0     # written by LocalPlayer, shown in the debug overlay

func _ready() -> void:
	clock.reset(tick_ms)
	Net.on("world_snapshot", _on_snapshot)
	Bus.authenticated.connect(_on_authenticated)

func _on_authenticated(msg: Dictionary) -> void:
	tick_ms = 1000.0 / float(maxi(1, int(msg.get("tick_rate_hz", 20))))
	me_key = str(msg.get("card", {}).get("account_id", ""))
	reset()

func reset() -> void:
	buffer.clear()
	clock.reset(tick_ms)
	latest = null
	me = null
	_last_wave = -1
	_last_phase = ""
	_prev_hp = -1.0
	_prev_alive = true
	_prev_fire.clear()
	resets += 1

func _on_snapshot(msg: Dictionary) -> void:
	var now := float(Time.get_ticks_msec())
	var s := Snap.parse(msg, tick_ms, now)
	var newest := buffer.newest()
	if newest != null and s.tick + 40 < newest.tick:
		# the server restarted (tick went far backwards): start over instead of ignoring it forever
		reset()
	buffer.max_extrapolate_ms = Cfg.max_extrapolate_ms
	if not buffer.push(s):
		return
	clock.manual_extra_ms = Cfg.interp_extra_ms
	clock.on_snapshot(s.t_ms, now)
	latest = s
	me = s.players.get(me_key)
	_emit_events(s)

func _emit_events(s: Snap) -> void:
	if s.wave != _last_wave or s.phase != _last_phase:
		_last_wave = s.wave
		_last_phase = s.phase
		Bus.wave_changed.emit(s.wave, s.phase, s.phase_remaining)
	if me != null:
		if _prev_hp >= 0.0 and not is_equal_approx(me.hp, _prev_hp):
			Bus.local_hp_changed.emit(me.hp, me.max_hp, me.hp - _prev_hp)
		elif _prev_hp < 0.0:
			Bus.local_hp_changed.emit(me.hp, me.max_hp, 0.0)
		_prev_hp = me.hp
		if me.alive != _prev_alive:
			_prev_alive = me.alive
			Bus.local_alive_changed.emit(me.alive)
	for key in s.players:
		var p: EntState = s.players[key]
		if key != me_key and _prev_fire.has(key) and p.last_fire_ms > int(_prev_fire[key]):
			Bus.remote_fired.emit(p.pos, p.weapon)
		_prev_fire[key] = p.last_fire_ms

func _process(_delta: float) -> void:
	render_ms = clock.render_time(float(Time.get_ticks_msec()))
	buffer.update_bracket(render_ms)

# --- interpolated reads (called every frame by views) -------------------------------------------
func zombie_pos(id: int, fallback: Vector3) -> Vector3:
	var a := buffer.a
	var b := buffer.b
	if a == null:
		return fallback
	var ea: EntState = a.zombies.get(id)
	var eb: EntState = b.zombies.get(id)
	if ea == null and eb == null:
		return fallback
	if ea == null:
		return eb.pos
	if eb == null:
		return ea.pos
	return ea.pos.lerp(eb.pos, buffer.alpha)

func player_pos(key: String, fallback: Vector3) -> Vector3:
	var a := buffer.a
	var b := buffer.b
	if a == null:
		return fallback
	var ea: EntState = a.players.get(key)
	var eb: EntState = b.players.get(key)
	if ea == null and eb == null:
		return fallback
	if ea == null:
		return eb.pos
	if eb == null:
		return ea.pos
	return ea.pos.lerp(eb.pos, buffer.alpha)

func player_aim(key: String, fallback: Vector3) -> Vector3:
	var b := buffer.b
	if b == null:
		return fallback
	var e: EntState = b.players.get(key)
	return e.aim if e != null else fallback

func render_age_ms() -> float:
	## How far behind real time the picture we draw is (interpolation delay + one-way latency).
	return clock.delay_ms

func debug_summary() -> Dictionary:
	return {
		"rtt": Net.rtt_ms, "jitter": clock.jitter_ms, "delay": clock.delay_ms,
		"buffer": buffer.size(), "extrapolating": buffer.extrapolating,
		"snaps": Net.stats["snapshots"], "dropped_low": Net.stats["dropped_low"],
		"players": latest.players.size() if latest else 0,
		"zombies": latest.zombies.size() if latest else 0,
	}

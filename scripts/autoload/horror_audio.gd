extends Node
## Reactive horror audio director.
##
## Layers (looping): drone (always), tension (rises with danger), heartbeat (rate + volume follow
## danger), breathing (low health / extreme danger). One-shots are spatial when they have a world
## position. A random "ambient event" scheduler places whispers and creaks around the player;
## nearby zombies groan from their real positions.
##
## Danger ("threat", 0..1) is computed 10x/second from the snapshot, never per frame, and
## smoothed with fast attack / slow release so the mix swells quickly and fades slowly.
##
## Replacing a procedural sound with a recording later: put a stream in `streams[name]`.

signal sounds_ready

var is_ready: bool = false
var progress: float = 0.0
var streams: Dictionary = {}              # name -> AudioStream or Array[AudioStream]
var context: String = "menu"              # "menu" | "game"
var threat: float = 0.0

var _thread: Thread = null
var _mutex: Mutex = Mutex.new()
var _staged: Dictionary = {}
var _staged_progress: float = 0.0
var _layers: Dictionary = {}              # name -> AudioStreamPlayer
var _pool2d: Array[AudioStreamPlayer] = []
var _pool3d: Array[AudioStreamPlayer3D] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _threat_target: float = 0.0
var _boost: float = 0.0
var _hp_frac: float = 1.0
var _think_acc: float = 0.0
var _next_ambient_s: float = 8.0
var _next_groan_s: float = 3.0
var _lowpass: AudioEffectLowPassFilter = null
var _stopped_layers: bool = false

const BUSES := ["Music", "Ambience", "SFX", "UI"]

func _ready() -> void:
	_rng.randomize()
	_setup_buses()
	_thread = Thread.new()
	_thread.start(_generate_all)
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool2d.append(p)
	for i in 10:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = "SFX"
		p3.unit_size = 7.0
		p3.max_distance = 80.0
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p3)
		_pool3d.append(p3)
	Bus.settings_changed.connect(apply_settings)
	Bus.hive_alert.connect(_on_hive_alert)
	Bus.wave_changed.connect(_on_wave_changed)
	Bus.combat_result.connect(_on_combat_result)
	Bus.local_fired.connect(_on_local_fired)
	Bus.remote_fired.connect(_on_remote_fired)
	Bus.local_hp_changed.connect(_on_hp_changed)
	Bus.local_alive_changed.connect(_on_alive_changed)
	Bus.announcement.connect(func(_a, _m): play_ui("stinger", -14.0))
	Bus.chat_line.connect(func(_s, _p, _t, _m): play_ui("ui_hover", -22.0))
	Bus.toast.connect(func(_t, kind): if kind == "error": play_ui("creak", -16.0))
	apply_settings()

func _exit_tree() -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()

# ---------------------------------------------------------------------------------------------
# generation (background thread)
# ---------------------------------------------------------------------------------------------
func _generate_all() -> void:
	var jobs: Array = [
		["drone", func(): return ProcAudio.drone()],
		["tension", func(): return ProcAudio.tension()],
		["heartbeat", func(): return ProcAudio.heartbeat()],
		["breath", func(): return ProcAudio.breath()],
		["gunshot", func(): return [ProcAudio.gunshot(false)]],
		["gunshot_heavy", func(): return [ProcAudio.gunshot(true)]],
		["knife", func(): return ProcAudio.knife()],
		["hit_flesh", func(): return ProcAudio.hit_flesh()],
		["groan", func(): return [ProcAudio.groan(0), ProcAudio.groan(1), ProcAudio.groan(2)]],
		["screech", func(): return ProcAudio.screech()],
		["whisper", func(): return [ProcAudio.whisper(0), ProcAudio.whisper(1), ProcAudio.whisper(2)]],
		["creak", func(): return ProcAudio.creak()],
		["footstep", func(): return [ProcAudio.footstep(0), ProcAudio.footstep(1), ProcAudio.footstep(2)]],
		["ui_hover", func(): return ProcAudio.ui_hover()],
		["ui_click", func(): return ProcAudio.ui_click()],
		["stinger", func(): return ProcAudio.stinger()],
		["horn", func(): return ProcAudio.horn()],
		["death", func(): return ProcAudio.death()],
	]
	var done := 0
	for job in jobs:
		var result: Variant = (job[1] as Callable).call()
		_mutex.lock()
		_staged[job[0]] = result
		done += 1
		_staged_progress = float(done) / float(jobs.size())
		_mutex.unlock()
	call_deferred("_on_generated")

func _on_generated() -> void:
	_thread.wait_to_finish()
	_mutex.lock()
	for k in _staged:
		if not streams.has(k):          # a recording dropped into `streams` wins
			streams[k] = _staged[k]
	_staged.clear()
	_mutex.unlock()
	progress = 1.0
	_build_layers()
	is_ready = true
	sounds_ready.emit()
	set_context(context)

func _process(delta: float) -> void:
	if not is_ready:
		_mutex.lock()
		progress = _staged_progress
		_mutex.unlock()
		return
	_think_acc += delta
	if _think_acc >= 0.1:
		var dt := _think_acc
		_think_acc = 0.0
		_think(dt)

# ---------------------------------------------------------------------------------------------
# buses / layers
# ---------------------------------------------------------------------------------------------
func _setup_buses() -> void:
	for name in BUSES:
		if AudioServer.get_bus_index(name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, name)
			AudioServer.set_bus_send(idx, "Master")
	var amb := AudioServer.get_bus_index("Ambience")
	if AudioServer.get_bus_effect_count(amb) == 0:
		var rv := AudioEffectReverb.new()
		rv.room_size = 0.85
		rv.damping = 0.55
		rv.wet = 0.22
		rv.dry = 0.9
		AudioServer.add_bus_effect(amb, rv)
	var sfx := AudioServer.get_bus_index("SFX")
	if AudioServer.get_bus_effect_count(sfx) == 0:
		var rv2 := AudioEffectReverb.new()
		rv2.room_size = 0.6
		rv2.wet = 0.12
		AudioServer.add_bus_effect(sfx, rv2)
	var mus := AudioServer.get_bus_index("Music")
	if AudioServer.get_bus_effect_count(mus) == 0:
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.cutoff_hz = 900.0
		AudioServer.add_bus_effect(mus, _lowpass)
	else:
		_lowpass = AudioServer.get_bus_effect(mus, 0) as AudioEffectLowPassFilter

func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, Cfg.master_volume)))
	_set_bus_linear("Music", Cfg.music_volume)
	_set_bus_linear("Ambience", Cfg.music_volume)
	_set_bus_linear("SFX", Cfg.sfx_volume)
	_set_bus_linear("UI", Cfg.sfx_volume)

func _set_bus_linear(name: String, v: float) -> void:
	var idx := AudioServer.get_bus_index(name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(0.0001, v)))

func _build_layers() -> void:
	var defs := {"drone": "Music", "tension": "Music", "heartbeat": "Music", "breath": "Ambience"}
	for name in defs:
		var p := AudioStreamPlayer.new()
		p.stream = streams[name]
		p.bus = defs[name]
		p.volume_db = -60.0
		add_child(p)
		p.play()
		_layers[name] = p

func set_context(ctx: String) -> void:
	context = ctx
	if not is_ready:
		return
	_threat_target = 0.0
	if ctx == "menu":
		threat = 0.0
		_boost = 0.0
	_next_ambient_s = _rng.randf_range(4.0, 9.0)

# ---------------------------------------------------------------------------------------------
# per-tick mixing (10 Hz)
# ---------------------------------------------------------------------------------------------
func _think(dt: float) -> void:
	if context == "game":
		_compute_threat()
	else:
		_threat_target = 0.0
	_boost = maxf(0.0, _boost - dt * 0.12)
	var target := clampf(_threat_target + _boost, 0.0, 1.0)
	var rate := 2.5 if target > threat else 0.35
	threat += (target - threat) * clampf(rate * dt, 0.0, 1.0)

	var calm := context == "menu"
	_set_db("drone", -19.0 if calm else lerpf(-15.0, -11.0, threat))
	_set_db("tension", lerpf(-60.0, -9.0, smoothstep(0.22, 0.9, threat)) if not calm else -60.0)
	_set_db("heartbeat", lerpf(-60.0, -6.0, smoothstep(0.30, 0.95, threat)) if not calm else -60.0)
	var breath_amt := maxf(smoothstep(0.6, 1.0, threat), smoothstep(0.55, 0.15, _hp_frac) * 0.9)
	_set_db("breath", lerpf(-60.0, -9.0, breath_amt) if not calm else -60.0)
	var hb: AudioStreamPlayer = _layers.get("heartbeat")
	if hb != null:
		hb.pitch_scale = lerpf(0.85, 1.75, threat)
	if _lowpass != null:
		# dread = muffled; danger opens the sound up
		_lowpass.cutoff_hz = lerpf(650.0, 16000.0, smoothstep(0.0, 0.7, threat) if not calm else 0.05)

	if context == "game":
		_next_ambient_s -= dt
		if _next_ambient_s <= 0.0:
			_ambient_event()
			_next_ambient_s = lerpf(15.0, 6.0, threat) * _rng.randf_range(0.7, 1.4)
		_next_groan_s -= dt
		if _next_groan_s <= 0.0:
			_zombie_groan()
			_next_groan_s = _rng.randf_range(1.6, 4.5)
	else:
		_next_ambient_s -= dt
		if _next_ambient_s <= 0.0:
			play_ui("whisper", -17.0)
			_next_ambient_s = _rng.randf_range(14.0, 28.0)

func _set_db(layer: String, db: float) -> void:
	var p: AudioStreamPlayer = _layers.get(layer)
	if p != null:
		p.volume_db = lerpf(p.volume_db, db, 0.35)

func _compute_threat() -> void:
	var s: Snap = WorldSync.latest
	var me: EntState = WorldSync.me
	if s == null or me == null or not me.alive:
		_threat_target = 0.0
		return
	var nearest := 999.0
	var near := 0
	for id in s.zombies:
		var z: EntState = s.zombies[id]
		var d := me.pos.distance_to(z.pos)
		nearest = minf(nearest, d)
		if d < 20.0:
			near += 1
	var t := 0.0
	if nearest < 45.0:
		t += (1.0 - nearest / 45.0) * 0.62
	t += clampf(float(near) / 8.0, 0.0, 1.0) * 0.25
	if s.phase == "active_wave":
		t += 0.10
	_hp_frac = me.hp / me.max_hp
	if _hp_frac < 0.5:
		t += (0.5 - _hp_frac) * 0.9
	_threat_target = clampf(t, 0.0, 1.0)

func _ambient_event() -> void:
	var me: EntState = WorldSync.me
	if me == null:
		return
	var ang := _rng.randf() * TAU
	var pos := me.pos + Vector3(cos(ang), 0.5, sin(ang)) * _rng.randf_range(5.0, 13.0)
	if _rng.randf() < 0.7:
		play_sfx("whisper", pos, -4.0)
	else:
		play_sfx("creak", pos, -2.0)

func _zombie_groan() -> void:
	var s: Snap = WorldSync.latest
	var me: EntState = WorldSync.me
	if s == null or me == null or s.zombies.is_empty():
		return
	var best: EntState = null
	var best_d := 38.0
	for id in s.zombies:
		var z: EntState = s.zombies[id]
		var d := me.pos.distance_to(z.pos)
		if d < best_d and _rng.randf() < 0.55:
			best = z
			best_d = d
	if best == null:
		return
	if best.role == "apex_boss":
		play_sfx("screech", best.pos + Vector3(0, 1.2, 0), 2.0, 0.04)
	else:
		play_sfx("groan", best.pos + Vector3(0, 1.4, 0), 0.0, 0.12)

# ---------------------------------------------------------------------------------------------
# public API
# ---------------------------------------------------------------------------------------------
func _pick(name: String) -> AudioStream:
	var v: Variant = streams.get(name)
	if v == null:
		return null
	if v is Array:
		var arr: Array = v
		return arr[_rng.randi() % arr.size()] if not arr.is_empty() else null
	return v as AudioStream

func play_ui(name: String, volume_db: float = 0.0) -> void:
	if not is_ready:
		return
	var st := _pick(name)
	if st == null:
		return
	for p in _pool2d:
		if not p.playing:
			p.stream = st
			p.bus = "UI"
			p.volume_db = volume_db
			p.pitch_scale = 1.0 + _rng.randf_range(-0.04, 0.04)
			p.play()
			return

func play_sfx(name: String, world_pos: Variant = null, volume_db: float = 0.0, pitch_jitter: float = 0.06) -> void:
	if not is_ready:
		return
	var st := _pick(name)
	if st == null:
		return
	var pitch := 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	if world_pos is Vector3:
		for p3 in _pool3d:
			if not p3.playing:
				p3.stream = st
				p3.global_position = world_pos
				p3.volume_db = volume_db
				p3.pitch_scale = pitch
				p3.play()
				return
	else:
		for p in _pool2d:
			if not p.playing:
				p.stream = st
				p.bus = "SFX"
				p.volume_db = volume_db
				p.pitch_scale = pitch
				p.play()
				return

func play_step() -> void:
	play_sfx("footstep", null, -14.0, 0.1)

func duck_for_death() -> void:
	_boost = 0.0
	_threat_target = 0.0

# ---------------------------------------------------------------------------------------------
# event reactions
# ---------------------------------------------------------------------------------------------
func _on_hive_alert(_wave: int, _event: Variant, warnings: Array) -> void:
	play_ui("stinger", -4.0)
	play_ui("horn", -8.0)
	_boost = minf(1.0, _boost + 0.35 + 0.05 * float(warnings.size()))

func _on_wave_changed(_wave: int, phase: String, _remaining: float) -> void:
	if context != "game":
		return
	if phase == "active_wave":
		play_ui("horn", -6.0)
	elif phase == "intermission":
		_boost = 0.0

func _on_combat_result(hit: Dictionary, _xp: Variant) -> void:
	var id := int(hit.get("target_entity_id", -1))
	var pos: Variant = null
	if WorldSync.latest != null and WorldSync.latest.zombies.has(id):
		pos = WorldSync.latest.zombies[id].pos + Vector3(0, 1.0, 0)
	play_sfx("hit_flesh", pos, -2.0 if bool(hit.get("killed", false)) else -7.0)
	if bool(hit.get("killed", false)):
		play_sfx("groan", pos, -6.0, 0.2)
		_boost = minf(1.0, _boost + 0.05)

func _on_local_fired(weapon_id: String) -> void:
	if weapon_id == "COMBAT_KNIFE":
		play_sfx("knife", null, -4.0)
	elif weapon_id in ["M24_MARKSMAN", "FRAG_LAUNCHER"]:
		play_sfx("gunshot_heavy", null, -2.0)
	else:
		play_sfx("gunshot", null, -5.0)

func _on_remote_fired(world_pos: Vector3, weapon_id: String) -> void:
	var heavy := weapon_id in ["M24_MARKSMAN", "FRAG_LAUNCHER"]
	play_sfx("gunshot_heavy" if heavy else "gunshot", world_pos + Vector3(0, 1.2, 0), -3.0)

func _on_hp_changed(_hp: float, _max_hp: float, delta: float) -> void:
	_hp_frac = _hp / maxf(1.0, _max_hp)
	if delta < -0.5:
		play_sfx("hit_flesh", null, 0.0)
		_boost = minf(1.0, _boost + 0.18)

func _on_alive_changed(alive: bool) -> void:
	if not alive:
		play_sfx("death", null, 0.0, 0.0)
		duck_for_death()

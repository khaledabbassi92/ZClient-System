extends Node
## Reusable procedural horror audio engine for Godot 4.3+.
## Zero external .wav/.ogg files required:
##  - Continuous industrial drone + detuned harmonic tension bed via AudioStreamGenerator
##  - Proximity & HP reactive double-thump heartbeat (lub-dub)
##  - Pre-baked cached AudioStreamWAV cues for zero-overhead polyphonic combat/comms SFX
##  - Drop-in override dictionary: call register_override_stream(cue_name, stream)
##    to swap any synthesized cue for recorded Foley without touching gameplay code.

const MIX_RATE: int = 22050
const DRONE_MIX_RATE: int = 22050

var _cues: Dictionary = {}      # cue_name -> AudioStream
var _overrides: Dictionary = {} # cue_name -> AudioStream (user-supplied files)
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Continuous ambience state
var _amb_player: AudioStreamPlayer
var _amb_playback: AudioStreamGeneratorPlayback
var _drone_phase_a: float = 0.0
var _drone_phase_b: float = 0.0
var _hum_phase: float = 0.0
var _lfo_phase: float = 0.0
var _noise_smooth: float = 0.0

# Dynamic threat drivers
var _tension: float = 0.22      # 0..1 driven by zombie proximity, HP, and wave phase
var _target_tension: float = 0.22
var _hp_ratio: float = 1.0
var _nearest_zombie: float = 999.0
var _wave_phase: String = "lobby"
var _heartbeat_accum: float = 0.0
var _heartbeat_stage: int = 0   # 0=lub, 1=dub
var _ambient_drip_timer: float = 4.5

# Polyphonic one-shot player pool
var _pool: Array[AudioStreamPlayer] = []
const POOL_SIZE: int = 12

func _ready() -> void:
	_rng.randomize()
	_build_player_pool()
	_prebake_cues()
	_start_drone_bed()
	_connect_bus_events()

func _build_player_pool() -> void:
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "SfxVoice_%d" % i
		add_child(p)
		_pool.append(p)

func _connect_bus_events() -> void:
	GameEventBus.local_player_fired.connect(_on_weapon_fired)
	GameEventBus.combat_result_received.connect(_on_combat_result)
	GameEventBus.local_player_damaged.connect(_on_player_damaged)
	GameEventBus.local_player_stepped.connect(_on_stepped)
	GameEventBus.hive_alert_received.connect(_on_hive_alert)
	GameEventBus.chat_received.connect(_on_chat_received)
	GameEventBus.announcement_received.connect(_on_announcement)
	GameEventBus.command_result_received.connect(_on_command_result)
	GameEventBus.threat_proximity_changed.connect(_on_threat_changed)
	GameEventBus.crate_claimed.connect(_on_crate_claimed)
	GameEventBus.loot_dropped.connect(_on_loot_dropped)
	GameEventBus.wallet_updated.connect(_on_wallet_updated)
	GameEventBus.death_summary_received.connect(_on_death_summary)

# --- Public Swappable Asset API ---

func register_override_stream(cue_name: String, stream: AudioStream) -> void:
	_overrides[cue_name] = stream

func clear_override_stream(cue_name: String) -> void:
	_overrides.erase(cue_name)

func play_cue(cue_name: String, bus_name: String = "DiegeticSFX", volume_db: float = 0.0, pitch_jitter: float = 0.04) -> void:
	var stream: AudioStream = _overrides.get(cue_name, _cues.get(cue_name, null))
	if stream == null:
		return
	var player: AudioStreamPlayer = _acquire_voice()
	player.stream = stream
	player.bus = bus_name if AudioServer.get_bus_index(bus_name) >= 0 else "Master"
	player.volume_db = volume_db
	player.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	player.play()

func _acquire_voice() -> AudioStreamPlayer:
	for p in _pool:
		if not p.playing:
			return p
	return _pool[0]

# --- Continuous Horror Ambience Drone ---

func _start_drone_bed() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = DRONE_MIX_RATE
	gen.buffer_length = 0.25
	_amb_player = AudioStreamPlayer.new()
	_amb_player.name = "DroneGenerator"
	_amb_player.bus = "HorrorAmbience"
	_amb_player.stream = gen
	_amb_player.volume_db = -8.0
	add_child(_amb_player)
	_amb_player.play()
	_amb_playback = _amb_player.get_stream_playback() as AudioStreamGeneratorPlayback

func _process(delta: float) -> void:
	_tension = lerpf(_tension, _target_tension, minf(1.0, delta * 1.8))
	_fill_drone_buffer()
	_update_heartbeat(delta)
	_update_random_chamber_drip(delta)

func _fill_drone_buffer() -> void:
	if _amb_playback == null:
		return
	var frames: int = mini(_amb_playback.get_frames_available(), 512)
	if frames <= 0:
		return
	var dt: float = 1.0 / float(DRONE_MIX_RATE)
	var base_freq: float = 41.0 + _tension * 14.0
	var shimmer_freq: float = 116.5 + _tension * 34.0
	for _i in range(frames):
		_drone_phase_a = fposmod(_drone_phase_a + base_freq * dt, 1.0)
		_drone_phase_b = fposmod(_drone_phase_b + (base_freq * 1.015) * dt, 1.0)
		_hum_phase = fposmod(_hum_phase + shimmer_freq * dt, 1.0)
		_lfo_phase = fposmod(_lfo_phase + 0.14 * dt, 1.0)

		var lfo: float = 0.65 + 0.35 * sin(_lfo_phase * TAU)
		var sub: float = sin(_drone_phase_a * TAU) * 0.45 + sin(_drone_phase_b * TAU) * 0.35
		var eerie: float = sin(_hum_phase * TAU) * (0.04 + _tension * 0.12) * lfo
		var raw_noise: float = _rng.randf_range(-1.0, 1.0)
		_noise_smooth = lerpf(_noise_smooth, raw_noise, 0.03)
		var air: float = _noise_smooth * (0.08 + _tension * 0.14)

		var sample: float = clampf((sub * 0.5 + eerie + air), -0.95, 0.95)
		_amb_playback.push_frame(Vector2(sample, sample))

func _update_heartbeat(delta: float) -> void:
	var stress: float = maxf(1.0 - _hp_ratio, clampf(1.0 - (_nearest_zombie / 18.0), 0.0, 1.0))
	if _wave_phase == "lobby" and _hp_ratio > 0.95:
		stress *= 0.25
	if stress < 0.18:
		return

	var bpm: float = lerpf(56.0, 148.0, stress)
	var beat_period: float = 60.0 / bpm
	_heartbeat_accum += delta
	if _heartbeat_stage == 0 and _heartbeat_accum >= beat_period:
		_heartbeat_accum = 0.0
		_heartbeat_stage = 1
		play_cue("heart_lub", "Heartbeat", lerpf(-14.0, -1.0, stress), 0.03)
	elif _heartbeat_stage == 1 and _heartbeat_accum >= beat_period * 0.24:
		_heartbeat_stage = 0
		play_cue("heart_dub", "Heartbeat", lerpf(-17.0, -3.5, stress), 0.03)

func _update_random_chamber_drip(delta: float) -> void:
	_ambient_drip_timer -= delta
	if _ambient_drip_timer <= 0.0:
		_ambient_drip_timer = _rng.randf_range(5.5, 13.0)
		play_cue("chamber_drip", "HorrorAmbience", _rng.randf_range(-20.0, -13.0), 0.22)

# --- Signal Handlers ---

func _on_threat_changed(nearest_dist: float, hp_ratio: float, wave_phase: String) -> void:
	_nearest_zombie = nearest_dist
	_hp_ratio = hp_ratio
	_wave_phase = wave_phase
	var prox: float = clampf(1.0 - (nearest_dist / 22.0), 0.0, 1.0)
	var dmg: float = clampf(1.0 - hp_ratio, 0.0, 1.0)
	var phase_bias: float = 0.32 if wave_phase == "activewave" or wave_phase == "active_wave" else 0.12
	_target_tension = clampf(phase_bias + prox * 0.48 + dmg * 0.38, 0.08, 1.0)

func _on_weapon_fired(weapon_id: String, _muzzle_pos: Vector3) -> void:
	play_cue(weapon_id.to_lower(), "Weapons", -2.5, 0.05)

func _on_combat_result(hit: Dictionary, _xp: Variant) -> void:
	if String(hit.get("shooter_id", "")) != ZServerClient.account_id:
		return
	if bool(hit.get("killed", false)):
		play_cue("kill_sting", "DiegeticSFX", -3.0, 0.04)
	elif bool(hit.get("headshot", false)):
		play_cue("headshot_tick", "DiegeticSFX", -1.5, 0.03)
	else:
		play_cue("hit_tick", "DiegeticSFX", -4.5, 0.05)

func _on_player_damaged(_new_hp: float, _max_hp: float, _delta: float) -> void:
	play_cue("player_hurt", "DiegeticSFX", -1.0, 0.06)

func _on_stepped(sprinting: bool) -> void:
	play_cue("footstep", "DiegeticSFX", -11.0 if sprinting else -15.5, 0.14)

func _on_hive_alert(_wave: int, _event_name: Variant, warnings: Array) -> void:
	if not warnings.is_empty():
		play_cue("hive_horn", "HorrorAmbience", -1.5, 0.02)

func _on_chat_received(_sender: String, _pt: Variant, _st: Variant, _msg: String) -> void:
	play_cue("radio_static", "Comms", -9.0, 0.08)

func _on_announcement(_actor: String, _msg: String) -> void:
	play_cue("hive_horn", "Comms", -5.5, 0.03)

func _on_command_result(output: Dictionary) -> void:
	var ok: bool = bool(output.get("ok", true))
	play_cue("cmd_ok" if ok else "cmd_err", "Comms", -6.0, 0.02)

func _on_crate_claimed(_crate_id: int, _cash: int, _item_id: Variant, _qty: int) -> void:
	play_cue("crate_claim", "DiegeticSFX", -2.5, 0.03)

func _on_loot_dropped(_item_id: String, _display_name: String, _qty: int, _cash: int, bag_full: bool) -> void:
	play_cue("cmd_err" if bag_full else "loot_drop", "DiegeticSFX", -4.5, 0.04)

func _on_wallet_updated(_banked: int, _carried: int, delta_banked: int, _delta_carried: int, reason: String) -> void:
	if reason == "init" or reason == "sync":
		return
	if delta_banked > 0:
		play_cue("cash_bank", "Comms", -3.5, 0.02)

func _on_death_summary(_mode: String, _carried_lost: int, _repair_fee: int, _items_lost: Array, _dur_lost: int) -> void:
	play_cue("death_sting", "DiegeticSFX", -1.5, 0.02)

# --- Pre-baked Procedural AudioStreamWAV Synthesis ---

func _prebake_cues() -> void:
	_cues["m9_sidearm"] = _synth_shot(0.14, 185.0, 0.85, 22.0)
	_cues["mk18_carbine"] = _synth_shot(0.11, 145.0, 0.92, 28.0)
	_cues["m24_marksman"] = _synth_shot(0.32, 95.0, 1.0, 12.0)
	_cues["frag_launcher"] = _synth_shot(0.42, 62.0, 0.95, 8.0)
	_cues["combat_knife"] = _synth_slash(0.12)
	_cues["hit_tick"] = _synth_tone_burst(0.06, 980.0, 620.0, 0.55)
	_cues["headshot_tick"] = _synth_tone_burst(0.11, 1920.0, 1420.0, 0.8)
	_cues["kill_sting"] = _synth_kill_sting(0.28)
	_cues["player_hurt"] = _synth_thump(0.28, 92.0, 38.0, 0.9)
	_cues["heart_lub"] = _synth_thump(0.16, 68.0, 34.0, 0.95)
	_cues["heart_dub"] = _synth_thump(0.13, 56.0, 30.0, 0.78)
	_cues["footstep"] = _synth_step(0.085)
	_cues["radio_static"] = _synth_static(0.095)
	_cues["cmd_ok"] = _synth_tone_burst(0.075, 760.0, 920.0, 0.45)
	_cues["cmd_err"] = _synth_tone_burst(0.14, 240.0, 175.0, 0.65)
	_cues["hive_horn"] = _synth_hive_horn(1.35)
	_cues["chamber_drip"] = _synth_tone_burst(0.12, 1180.0, 2100.0, 0.35)
	_cues["crate_claim"] = _synth_tone_burst(0.18, 520.0, 1040.0, 0.65)
	_cues["loot_drop"] = _synth_tone_burst(0.11, 680.0, 960.0, 0.50)
	_cues["cash_bank"] = _synth_tone_burst(0.15, 880.0, 1320.0, 0.55)
	_cues["death_sting"] = _synth_thump(0.55, 110.0, 32.0, 0.95)

func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v: int = clampi(int(round(samples[i] * 32767.0)), -32768, 32767)
		pcm.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = pcm
	return wav

func _synth_shot(dur: float, start_freq: float, gain: float, decay: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(MIX_RATE)
		var env: float = exp(-t * decay)
		var freq: float = lerpf(start_freq, 36.0, minf(1.0, t * 9.0))
		phase += freq / float(MIX_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		var punch: float = sin(phase * TAU) * exp(-t * decay * 1.15)
		s[i] = clampf((noise * 0.65 + punch * 0.55) * env * gain, -0.98, 0.98)
	return _make_wav(s)

func _synth_slash(dur: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var last: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var env: float = sin(t * PI)
		var raw: float = _rng.randf_range(-1.0, 1.0)
		var hp: float = raw - last
		last = raw
		s[i] = clampf(hp * env * 0.45, -0.9, 0.9)
	return _make_wav(s)

func _synth_thump(dur: float, f0: float, f1: float, gain: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var env: float = sin(minf(1.0, t * 6.0) * PI * 0.5) * exp(-t * 4.8)
		var freq: float = lerpf(f0, f1, t)
		phase += freq / float(MIX_RATE)
		s[i] = clampf(sin(phase * TAU) * env * gain, -0.98, 0.98)
	return _make_wav(s)

func _synth_tone_burst(dur: float, f0: float, f1: float, gain: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var env: float = exp(-t * 5.2)
		phase += lerpf(f0, f1, t) / float(MIX_RATE)
		s[i] = clampf(sin(phase * TAU) * env * gain, -0.95, 0.95)
	return _make_wav(s)

func _synth_kill_sting(dur: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var p1: float = 0.0
	var p2: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var env: float = exp(-t * 3.8)
		p1 += 180.0 / float(MIX_RATE)
		p2 += 269.0 / float(MIX_RATE)
		var sig: float = (sin(p1 * TAU) + sin(p2 * TAU) * 0.65) * 0.45
		s[i] = clampf(sig * env, -0.95, 0.95)
	return _make_wav(s)

func _synth_step(dur: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var smooth: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var env: float = exp(-t * 8.5)
		smooth = lerpf(smooth, _rng.randf_range(-1.0, 1.0), 0.18)
		s[i] = clampf(smooth * env * 0.55, -0.9, 0.9)
	return _make_wav(s)

func _synth_static(dur: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in range(n):
		var t: float = float(i) / float(n)
		var env: float = sin(t * PI)
		s[i] = _rng.randf_range(-0.4, 0.4) * env
	return _make_wav(s)

func _synth_hive_horn(dur: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var p1: float = 0.0
	var p2: float = 0.0
	var p3: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var env: float = minf(1.0, t * 7.0) * pow(1.0 - t, 1.35)
		p1 += lerpf(64.0, 58.0, t) / float(MIX_RATE)
		p2 += lerpf(67.4, 60.8, t) / float(MIX_RATE) # Eerie minor second beat
		p3 += lerpf(192.0, 174.0, t) / float(MIX_RATE)
		var brass: float = tanh((sin(p1 * TAU) + sin(p2 * TAU) + sin(p3 * TAU) * 0.35) * 1.65)
		s[i] = clampf(brass * env * 0.65, -0.95, 0.95)
	return _make_wav(s)

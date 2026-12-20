extends Node
## Headless integration bot. Runs the REAL client stack (Net, Session, WorldSync, WorldView,
## LocalPlayer, Avatar pool) with scripted input and writes a JSON report.
##
##   godot --headless --path . res://test/bot.tscn -- \
##       --name=bot1 --duration=30 --mode=circle|hunter|idle --cx=0 --cz=0 --netsim=120,40 \
##       --teleport_at=12 --report=/tmp/bot1.json --server=127.0.0.1:8090

var a := {"name": "bot", "duration": "30", "mode": "circle", "cx": "0", "cz": "0", "report": "", "teleport_at": "-1", "chat": "1"}
var world: WorldView
var started: bool = false
var failed: String = ""
var t0_ms: int = 0
var elapsed: float = 0.0
var teleported: bool = false
var teleport_gap_after: float = -1.0
var tele_check_at: float = -1.0

# metrics
var speed_samples: Dictionary = {}     # remote player key -> Array[float] per-frame speeds
var last_pos: Dictionary = {}
var max_jump: float = 0.0
var own_err_sum: float = 0.0
var own_err_n: int = 0
var own_err_max: float = 0.0
var combat_hits: int = 0
var combat_kills: int = 0
var heads: int = 0
var chats_seen: int = 0
var cmd_lines_seen: int = 0
var first_snapshot_ms: int = -1
var frames: int = 0
var max_zombies_seen: int = 0
var zombie_avatars_max: int = 0
var min_buffer: int = 999
var extrap_frames: int = 0
var waves_seen: Dictionary = {}
var raw_steps: Dictionary = {}
var remote_players_max: int = 0
var _prev_snap: Snap = null

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var kv := arg.substr(2).split("=", true, 1)
			a[kv[0]] = kv[1]
	Engine.max_fps = 60
	InputSetup.register()
	get_tree().root.add_child.call_deferred(ServerEvents.new())
	Bus.combat_result.connect(func(h, _x):
		combat_hits += 1
		if h.get("killed", false): combat_kills += 1
		if h.get("headshot", false): heads += 1)
	Bus.chat_line.connect(func(_s, _p, _t, _m): chats_seen += 1)
	Bus.command_result.connect(func(_ok, lines): cmd_lines_seen += lines.size())
	Bus.wave_changed.connect(func(w, ph, _r): waves_seen["%d:%s" % [w, ph]] = true)
	_run()

func _fail(msg: String) -> void:
	failed = msg
	printerr("BOT %s FAILED: %s" % [a.name, msg])

func _run() -> void:
	var r := await Session.register(a.name, "CorrectHorse#42")
	if not r.ok:
		r = await Session.login(a.name, "CorrectHorse#42")
	if not r.ok:
		_fail("auth: " + str(r.error))
		return
	Net.connect_game(Session.token)
	var waited := 0.0
	while Net.state != Net.State.ONLINE and waited < 10.0:
		await get_tree().process_frame
		waited += 0.016
	if Net.state != Net.State.ONLINE:
		_fail("never went ONLINE (state %d)" % Net.state)
		return
	world = WorldView.new()
	get_tree().root.add_child(world)
	world.local_player.scripted = true
	t0_ms = Time.get_ticks_msec()
	started = true
	await get_tree().create_timer(1.0).timeout
	if a.chat == "1":
		Net.send_chat("hello from %s" % a.name)
		Net.send_command("/who")

func _nearest_zombie() -> EntState:
	var s: Snap = WorldSync.latest
	if s == null or world == null:
		return null
	var best: EntState = null
	var bd := 1e9
	for id in s.zombies:
		var z: EntState = s.zombies[id]
		var d := world.local_player.global_position.distance_to(z.pos)
		if d < bd and z.alive:
			bd = d
			best = z
	return best

func _process(delta: float) -> void:
	if failed != "":
		_write_report()
		set_process(false)
		get_tree().quit(1)
		return
	if not started:
		return
	frames += 1
	elapsed = float(Time.get_ticks_msec() - t0_ms) / 1000.0
	var lp := world.local_player
	if first_snapshot_ms < 0 and WorldSync.latest != null:
		first_snapshot_ms = Time.get_ticks_msec() - t0_ms

	match a.mode:
		"circle":
			var cx := float(a.cx)
			var cz := float(a.cz)
			# fixed angular rate so the path is a clean circle of radius 6/0.5 = 12
			lp.yaw += 0.5 * delta
			lp.scripted_move = Vector2(0, -1)
			# drift toward the circle centre if we ever get displaced (e.g. after a resync)
			var off := Vector2(lp.global_position.x - cx, lp.global_position.z - cz)
			if off.length() > 30.0:
				lp.yaw = atan2(-(cx - lp.global_position.x), -(cz - lp.global_position.z))
		"hunter":
			var z := _nearest_zombie()
			if z != null:
				var d := z.pos - lp.global_position
				lp.yaw = atan2(-d.x, -d.z)
				lp.scripted_move = Vector2(0, -1) if d.length() > 9.0 else (Vector2(0, 1) if d.length() < 5.0 else Vector2.ZERO)
				lp.scripted_fire = true
			else:
				lp.scripted_move = Vector2.ZERO
				lp.scripted_fire = false
		_:
			lp.scripted_move = Vector2.ZERO

	# forced desync: shove ourselves 30u away locally; the server will ignore that (limit 12u)
	if float(a.teleport_at) > 0.0 and not teleported and elapsed >= float(a.teleport_at):
		teleported = true
		lp.global_position += Vector3(30, 0, 0)
		tele_check_at = elapsed + 4.0
	if tele_check_at > 0.0 and elapsed >= tele_check_at and WorldSync.me != null:
		teleport_gap_after = lp.global_position.distance_to(WorldSync.me.pos)
		tele_check_at = -1.0

	# --- metrics ---
	if WorldSync.me != null and lp.reconciler.last_error >= 0.0 and Net.is_online():
		var e := lp.reconciler.last_error
		own_err_sum += e
		own_err_n += 1
		own_err_max = maxf(own_err_max, e)
	for key in world._players:
		var av: Avatar = world._players[key]
		if last_pos.has(key) and delta > 0.0:
			var d := av.position.distance_to(last_pos[key])
			max_jump = maxf(max_jump, d)
			if not speed_samples.has(key):
				speed_samples[key] = []
			if elapsed > 8.0:                       # ignore join transients
				speed_samples[key].append(d / delta)
		last_pos[key] = av.position
	var ls: Snap = WorldSync.latest
	if ls != null and (_prev_snap == null or ls.tick != _prev_snap.tick):
		if _prev_snap != null and elapsed > 8.0:
			var dts := float(ls.tick - _prev_snap.tick) * WorldSync.tick_ms / 1000.0
			for key in ls.players:
				if key != WorldSync.me_key and _prev_snap.players.has(key) and dts > 0.0:
					if not raw_steps.has(key):
						raw_steps[key] = []
					raw_steps[key].append(ls.players[key].pos.distance_to(_prev_snap.players[key].pos) / dts)
		_prev_snap = ls
	if WorldSync.latest != null:
		max_zombies_seen = maxi(max_zombies_seen, WorldSync.latest.zombies.size())
	zombie_avatars_max = maxi(zombie_avatars_max, world._zombies.size())
	remote_players_max = maxi(remote_players_max, world._players.size())
	min_buffer = mini(min_buffer, WorldSync.buffer.size())
	if WorldSync.buffer.extrapolating:
		extrap_frames += 1

	if elapsed >= float(a.duration):
		_write_report()
		set_process(false)
		get_tree().quit(0)

func _stats(arr: Array) -> Dictionary:
	if arr.is_empty():
		return {"n": 0}
	var m := 0.0
	for v in arr:
		m += v
	m /= arr.size()
	var var_sum := 0.0
	var mx := 0.0
	for v in arr:
		var_sum += (v - m) * (v - m)
		mx = maxf(mx, v)
	return {"n": arr.size(), "mean": snappedf(m, 0.01), "std": snappedf(sqrt(var_sum / arr.size()), 0.01), "max": snappedf(mx, 0.01)}

func _write_report() -> void:
	var remote := {}
	for k in speed_samples:
		remote[str(k).right(8)] = _stats(speed_samples[k])     # UUIDv7 prefixes are timestamps: use the tail
	var raw := {}
	for k in raw_steps:
		raw[str(k).right(8)] = _stats(raw_steps[k])
	var rep := {
		"raw_snapshot_speed": raw,
		"name": a.name, "remote_players_max": remote_players_max, "failed": failed, "elapsed": snappedf(elapsed, 0.1), "frames": frames,
		"fps": snappedf(frames / maxf(0.1, elapsed), 0.1),
		"online": Net.is_online(), "rtt_ms": snappedf(Net.rtt_ms, 0.1), "jitter_ms": snappedf(WorldSync.clock.jitter_ms, 0.1),
		"interp_delay_ms": snappedf(WorldSync.clock.delay_ms, 0.1),
		"snapshots": Net.stats["snapshots"], "snap_hz": snappedf(Net.stats["snapshots"] / maxf(0.1, elapsed), 0.1),
		"msgs_out": Net.stats["msgs_out"], "out_per_s": snappedf(Net.stats["msgs_out"] / maxf(0.1, elapsed), 1.0),
		"dropped_low": Net.stats["dropped_low"], "dropped_high": Net.stats["dropped_high"], "reconnects": Net.stats["reconnects"],
		"reconciles": WorldSync.reconcile_count,
		"own_err_mean": snappedf(own_err_sum / maxf(1.0, own_err_n), 0.01), "own_err_max": snappedf(own_err_max, 0.01),
		"remote_speed": remote, "max_frame_jump": snappedf(max_jump, 0.02),
		"extrap_frames": extrap_frames, "min_buffer": min_buffer,
		"hits": combat_hits, "kills": combat_kills, "headshots": heads,
		"chats_seen": chats_seen, "cmd_lines_seen": cmd_lines_seen,
		"max_zombies": max_zombies_seen, "zombie_avatars_max": zombie_avatars_max,
		"pool_free": world._pool.size() if world != null else -1,
		"teleported": teleported, "gap_after_teleport": snappedf(teleport_gap_after, 0.01),
		"waves": waves_seen.keys(), "first_snapshot_ms": first_snapshot_ms,
		"final_pos": str(world.local_player.global_position) if world != null else "",
		"server_pos": str(WorldSync.me.pos) if WorldSync.me != null else "",
	}
	var txt := JSON.stringify(rep, "  ")
	print("BOT_REPORT ", JSON.stringify(rep))
	if a.report != "":
		var f := FileAccess.open(a.report, FileAccess.WRITE)
		if f != null:
			f.store_string(txt)

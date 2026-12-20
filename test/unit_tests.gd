extends SceneTree
## Pure-logic unit tests (no server needed):
##   godot --headless --path . --script res://test/unit_tests.gd

var _fails: int = 0
var _passes: int = 0

func check(cond: bool, label: String) -> void:
	if cond:
		_passes += 1
	else:
		_fails += 1
		printerr("  FAIL: ", label)

func _mk_snap(tick: int, tick_ms: float, zpos: Vector3) -> Snap:
	var s := Snap.new()
	s.tick = tick
	s.t_ms = tick * tick_ms
	var z := EntState.new()
	z.id = 7
	z.pos = zpos
	s.zombies[7] = z
	return s

func _initialize() -> void:
	test_budget()
	test_buffer()
	test_clock()
	test_reconciler()
	test_picker()
	test_parse()
	print("UNIT TESTS: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)

func test_budget() -> void:
	var b := SendBudget.new(10.0, 5.0)
	var taken := 0
	for i in 20:
		if b.try_take(1000):
			taken += 1
	check(taken == 5, "burst of 5 allowed at t=1000, got %d" % taken)
	check(not b.try_take(1000), "empty bucket refuses")
	check(b.try_take(1100), "after 100ms at 10/s one token is back")
	check(not b.try_take(1100), "only one token was back")
	check(b.available(10000) <= 5.0, "never exceeds burst")

func test_buffer() -> void:
	var buf := SnapshotBuffer.new()
	check(buf.push(_mk_snap(1, 50.0, Vector3(0, 0, 0))), "push 1")
	check(buf.push(_mk_snap(2, 50.0, Vector3(10, 0, 0))), "push 2")
	check(not buf.push(_mk_snap(2, 50.0, Vector3(99, 0, 0))), "duplicate tick rejected")
	check(not buf.push(_mk_snap(1, 50.0, Vector3(99, 0, 0))), "old tick rejected")
	buf.push(_mk_snap(3, 50.0, Vector3(20, 0, 0)))
	buf.update_bracket(125.0)   # between tick 2 (100) and tick 3 (150)
	check(buf.a.tick == 2 and buf.b.tick == 3, "bracket 2..3")
	check(absf(buf.alpha - 0.5) < 0.001, "alpha 0.5, got %f" % buf.alpha)
	check(not buf.extrapolating, "not extrapolating inside range")
	buf.update_bracket(160.0)   # past newest
	check(buf.extrapolating, "extrapolating beyond newest")
	check(buf.alpha > 1.0 and buf.alpha <= 1.0 + 120.0 / 50.0 + 0.001, "extrapolation is capped")
	buf.update_bracket(100000.0)
	check(buf.alpha <= 1.0 + 120.0 / 50.0 + 0.001, "huge delay is clamped (no runaway extrapolation)")
	buf.update_bracket(-5.0)
	check(buf.a.tick == 1 and buf.alpha == 0.0, "before oldest holds oldest")
	for t in range(4, 120):
		buf.push(_mk_snap(t, 50.0, Vector3.ZERO))
	check(buf.size() <= buf.max_len, "buffer bounded")

func test_clock() -> void:
	var c := ClockSync.new()
	c.reset(50.0)
	# steady 20 Hz stream with a constant 30 ms one-way delay and clock offset 1000
	for i in 100:
		c.on_snapshot(i * 50.0, 1000.0 + i * 50.0 + 30.0)
	check(absf(c.offset_ms - 1030.0) < 1.0, "offset tracks min sample, got %f" % c.offset_ms)
	check(c.jitter_ms < 1.0, "no jitter on a perfect stream")
	check(c.delay_ms < 110.0, "calm network keeps delay near 2 ticks, got %f" % c.delay_ms)
	# now a noisy network: +-40 ms
	var noisy := ClockSync.new()
	noisy.reset(50.0)
	seed(42)
	for i in 400:
		noisy.on_snapshot(i * 50.0, 1000.0 + i * 50.0 + 30.0 + randf() * 80.0)
	check(noisy.jitter_ms > 10.0, "jitter measured: %f" % noisy.jitter_ms)
	check(noisy.delay_ms > c.delay_ms + 20.0, "delay grows with jitter (%f vs %f)" % [noisy.delay_ms, c.delay_ms])
	check(noisy.delay_ms <= 50.0 * 6.0 + 1.0, "delay capped at 6 ticks")

func test_reconciler() -> void:
	var r := Reconciler.new()
	# moving along +x at 9 u/s, sampled every 66 ms
	var pos := Vector3.ZERO
	for i in 40:
		r.record(i * 66.0, pos)
		pos.x += 0.6
	var now := 39 * 66.0
	var local := Vector3(0.6 * 39, 0, 0)
	# the server is exactly one RTT behind us: that's NORMAL, must not trigger
	var rtt := 200.0
	var server_pos := r.pos_at(now - rtt - 25.0, local)
	var act := Reconciler.Action.NONE
	for i in 10:
		act = r.evaluate(server_pos, now, rtt, local, true)
	check(act == Reconciler.Action.NONE, "normal latency lag does not trigger a correction")
	# server stuck 20 units behind: it is ignoring us (limit 12) -> HARD resync
	var stuck := local - Vector3(20, 0, 0)
	var got_hard := false
	for i in 5:
		if r.evaluate(stuck, now, rtt, local, true) == Reconciler.Action.HARD:
			got_hard = true
			break
	check(got_hard, "20u divergence causes a HARD resync")
	check(r.corrected_pos.is_equal_approx(stuck), "resync target is the server position")
	# moderate sustained error -> SMOOTH after several strikes
	var r2 := Reconciler.new()
	for i in 40:
		r2.record(i * 66.0, Vector3(i * 0.6, 0, 0))
	var smooth := false
	for i in 8:
		if r2.evaluate(Vector3(0.6 * 39 - 5.0, 0, 0), now, 0.0, local, true) == Reconciler.Action.SMOOTH:
			smooth = true
	check(smooth, "sustained 5u error causes SMOOTH correction")
	# dead players are never 'corrected'
	var r3 := Reconciler.new()
	check(r3.evaluate(Vector3(100, 0, 0), 0.0, 0.0, Vector3.ZERO, false) == Reconciler.Action.NONE, "no correction while dead")

func test_picker() -> void:
	var zs := {}
	for spec in [[1, Vector3(0, 0, -10)], [2, Vector3(10, 0, 0)], [3, Vector3(0, 0, -60)]]:
		var z := EntState.new()
		z.id = spec[0]
		z.pos = spec[1]
		zs[spec[0]] = z
	var view := func(id: int) -> Vector3: return zs[id].pos
	var t := TargetPicker.pick(Vector3.ZERO, Vector3(0, 0, -1), zs, view, 50.0)
	check(not t.is_empty() and t["id"] == 1, "aims at zombie 1 straight ahead")
	check(t["headshot"], "dead-center aim qualifies for a headshot claim")
	var t2 := TargetPicker.pick(Vector3.ZERO, Vector3(1, 0, 0), zs, view, 50.0)
	check(t2["id"] == 2, "aims at zombie 2 to the right")
	var t3 := TargetPicker.pick(Vector3.ZERO, Vector3(0, 0, 1), zs, view, 50.0)
	check(t3.is_empty(), "nothing behind us")
	var t4 := TargetPicker.pick(Vector3.ZERO, Vector3(0, 0, -1), {3: zs[3]}, view, 50.0)
	check(t4.is_empty(), "zombie beyond weapon range is not targeted")
	# the shot is aimed at the newest position even when the view lags behind
	zs[1].pos = Vector3(2, 0, -10)
	var lagged := func(_id: int) -> Vector3: return Vector3(0, 0, -10)
	var t5 := TargetPicker.pick(Vector3.ZERO, Vector3(0, 0, -1), zs, lagged, 50.0)
	check(not t5.is_empty() and t5["aim"].x > 0.15, "aim vector follows the newest server position")

func test_parse() -> void:
	var msg := {
		"tick": 40, "wave_number": 2, "phase": "active_wave", "phase_remaining_secs": 12.5,
		"players": [{"account_id": "abc", "username": "bob", "position": {"x": 1, "y": 0, "z": 2},
			"aim_dir": {"x": 0, "y": 0, "z": -1}, "hp": 80.0, "max_hp": 100.0, "alive": true,
			"equipped_weapon": "MK18_CARBINE", "last_fire_ms": 5, "level": 3}],
		"zombies": [{"entity_id": 9, "codename": "Z", "archetype_id": "WALKER", "role": "swarm",
			"position": {"x": 5, "y": 0, "z": 5}, "hp": 30.0, "max_hp": 60.0, "rallied": true, "move_speed": 3.0}],
	}
	var s := Snap.parse(msg, 50.0, 123.0)
	check(s.tick == 40 and absf(s.t_ms - 2000.0) < 0.01, "server time = tick * tick_ms")
	check(s.players.has("abc") and s.players["abc"].pos == Vector3(1, 0, 2), "player parsed")
	check(s.zombies.has(9) and s.zombies[9].rallied, "zombie parsed")
	check(s.phase == "active_wave" and s.wave == 2, "phase and wave parsed")
	var bad := Snap.parse({"tick": 1}, 50.0, 0.0)
	check(bad.players.is_empty() and bad.zombies.is_empty(), "missing fields do not crash")
	var weird := Snap.parse({"tick": 1, "players": [{"position": "nonsense"}], "zombies": [{}]}, 50.0, 0.0)
	check(weird.players.size() == 1, "malformed entity survives")

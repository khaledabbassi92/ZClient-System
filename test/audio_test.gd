extends SceneTree
## Generates every sound and reports timing + sanity (not silent, not clipping, loops closed).
func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var results := {}
	var gens := {
		"drone": ProcAudio.drone(), "tension": ProcAudio.tension(), "heartbeat": ProcAudio.heartbeat(),
		"breath": ProcAudio.breath(), "gunshot": ProcAudio.gunshot(false), "gunshot_heavy": ProcAudio.gunshot(true),
		"knife": ProcAudio.knife(), "hit_flesh": ProcAudio.hit_flesh(), "groan0": ProcAudio.groan(0),
		"groan2": ProcAudio.groan(2), "screech": ProcAudio.screech(), "whisper": ProcAudio.whisper(1),
		"creak": ProcAudio.creak(), "footstep": ProcAudio.footstep(0), "ui_hover": ProcAudio.ui_hover(),
		"ui_click": ProcAudio.ui_click(), "stinger": ProcAudio.stinger(), "horn": ProcAudio.horn(),
		"death": ProcAudio.death(),
	}
	var bad := 0
	for k in gens:
		var st: AudioStreamWAV = gens[k]
		var n := st.data.size() / 2
		var peak := 0
		var energy := 0.0
		for i in n:
			var v := st.data.decode_s16(i * 2)
			peak = maxi(peak, absi(v))
			energy += float(v) * float(v)
		var rms := sqrt(energy / maxf(1.0, n)) / 32768.0
		var seam := 0.0
		if st.loop_mode == AudioStreamWAV.LOOP_FORWARD:
			seam = absf(float(st.data.decode_s16((n - 1) * 2)) - float(st.data.decode_s16(0))) / 32768.0
		var ok := peak > 3000 and peak <= 32001 and rms > 0.01 and seam < 0.12
		if not ok:
			bad += 1
		print("%-14s %5.2fs peak=%5d rms=%.3f loop_seam=%.3f %s" % [k, float(n) / ProcAudio.RATE, peak, rms, seam, "ok" if ok else "BAD"])
	print("AUDIO: %d sounds in %d ms, %d bad" % [gens.size(), Time.get_ticks_msec() - t0, bad])
	quit(1 if bad > 0 else 0)

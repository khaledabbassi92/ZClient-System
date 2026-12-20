extends Node
## Visual capture. Needs a real renderer: run under xvfb with --rendering-driver opengl3.
var main: Node
var out_dir := "/tmp/shots"

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	Engine.max_fps = 30
	main = preload("res://scripts/main.gd").new()
	add_child(main)
	_run()

func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, name])
	print("shot ", name, " ", img.get_size())

func wait_for(cond: Callable, timeout: float = 10.0) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()

func wait_s(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _run() -> void:
	await wait_s(1.6)
	await shot("1_boot")
	await wait_for(func(): return main.current_id == "login", 20.0)
	await wait_s(0.8)
	await shot("2_login")
	var login: Node = main._screen
	login._user.text = "shot_overseer"
	login._pass.text = "CorrectHorse#42"
	login._do("claim")
	await wait_for(func(): return main.current_id == "menu", 12.0)
	await wait_s(1.5)
	await shot("3_menu")
	Bus.goto_screen.emit("settings", {})
	await wait_for(func(): return main.current_id == "settings")
	await wait_s(0.6)
	await shot("4_settings")
	Bus.goto_screen.emit("game", {})
	await wait_for(func(): return main.current_id == "game")
	await wait_for(func(): return Net.is_online() and WorldSync.me != null, 12.0)
	var g: Node = main._screen
	g.world.local_player.scripted = true
	for c in ["/zombie spawn DRONE 6", "/zombie spawn STALKER 3", "/zombie spawn BULWARK 2", "/zombie spawn APEX_STRAIN 1"]:
		Bus.run_command.emit(c)
		await wait_s(0.15)
	Bus.chat_line.emit("Voss", "[BIO]", "[OV]", "they're coming from the east, hold the line")
	Bus.chat_line.emit("RookieKestrel", "", "", "I can hear them breathing")
	Bus.system_line.emit("warn", "link jitter detected")
	# face the nearest hostile and let the horde close in
	var t := 0.0
	while t < 7.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		var s: Snap = WorldSync.latest
		if s != null and not s.zombies.is_empty():
			var best: EntState = null
			var bd := 1e9
			for id in s.zombies:
				var z: EntState = s.zombies[id]
				var d: float = g.world.local_player.global_position.distance_to(z.pos)
				if d < bd:
					bd = d
					best = z
			if best != null:
				var dv: Vector3 = best.pos - g.world.local_player.global_position
				g.world.local_player.yaw = lerp_angle(g.world.local_player.yaw, atan2(-dv.x, -dv.z), 0.2)
				g.world.local_player.scripted_fire = bd < 30.0
	await shot("5_game_combat")
	Bus.announcement.emit("Voss", "Fall back to the extraction point")
	Bus.hive_alert.emit(2, "fog bank", ["flankers adapt to your flashlight", "bulwarks gain armor"])
	await wait_s(1.6)
	await shot("6_game_announce")
	g._toggle_admin()
	g.chat.open("/rank inspect shot_overseer")
	await wait_s(0.5)
	await shot("7_admin_chat")
	g.chat.close()
	g._toggle_admin()
	g._toggle_pause()
	await wait_s(0.4)
	await shot("8_pause")
	get_tree().quit(0)

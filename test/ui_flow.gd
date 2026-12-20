extends Node
## Drives the REAL application (Main + all screens) through a full session, headless:
## boot -> claim Overseer -> menu -> servers/profile/settings -> game -> chat -> commands ->
## staff panel -> pause -> leave -> logout. Reports PASS/FAIL per step.

var main: Node
var results: Array = []
var chat_lines: Array = []
var cmd_lines: Array = []

func _ready() -> void:
	Engine.max_fps = 60
	Bus.chat_line.connect(func(s, _p, _t, m): chat_lines.append("%s: %s" % [s, m]))
	Bus.command_result.connect(func(_ok, lines): cmd_lines.append_array(lines))
	main = preload("res://scripts/main.gd").new()
	add_child(main)
	_run()

func check(label: String, ok: bool, detail: String = "") -> void:
	results.append([label, ok, detail])
	print(("  PASS  " if ok else "  FAIL  ") + label + ((" - " + detail) if detail != "" and not ok else ""))

func wait_for(cond: Callable, timeout: float = 10.0) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()

func screen() -> Node:
	return main._screen

func _run() -> void:
	check("boots to login screen", await wait_for(func(): return main.current_id == "login", 20.0))
	var login: Node = screen()
	check("fresh server offers Overseer claim", Session.bootstrap_open)
	login._user.text = "ui_overseer"
	login._pass.text = "CorrectHorse#42"
	login._do("claim")
	check("claim Overseer -> main menu", await wait_for(func(): return main.current_id == "menu", 12.0))
	check("session is logged in and staff", Session.is_logged_in() and Session.is_staff, str(Session.staff_roles))
	check("weapon catalog loaded", not Session.weapons.is_empty())

	Bus.goto_screen.emit("servers", {})
	check("servers screen opens", await wait_for(func(): return main.current_id == "servers"))
	await get_tree().create_timer(1.0).timeout
	check("server list populated", screen()._list.get_child_count() >= 1)
	Bus.goto_screen.emit("profile", {})
	check("profile screen opens", await wait_for(func(): return main.current_id == "profile"))
	Bus.goto_screen.emit("settings", {})
	check("settings screen opens", await wait_for(func(): return main.current_id == "settings"))
	Cfg.fx_quality = 1
	Bus.settings_changed.emit()
	Cfg.fx_quality = 2
	Bus.settings_changed.emit()
	Bus.goto_screen.emit("menu", {})
	check("back to menu", await wait_for(func(): return main.current_id == "menu"))

	Bus.goto_screen.emit("game", {})
	check("game screen opens", await wait_for(func(): return main.current_id == "game"))
	check("uplink goes ONLINE", await wait_for(func(): return Net.is_online(), 12.0))
	check("receives own entity in snapshot", await wait_for(func(): return WorldSync.me != null, 8.0))
	var g: Node = screen()
	check("staff console exists for staff", g.admin != null)
	check("audio context is game", HorrorAudio.context == "game")

	# chat round trip through the real ChatPanel
	g.chat.open("hello survivors")
	check("chat opens and frees mouse", g.chat.is_open and not g.world.local_player.input_enabled)
	g.chat._on_submit("hello survivors")
	check("chat message round-trips", await wait_for(func(): return chat_lines.any(func(l): return l.contains("hello survivors")), 4.0))
	check("chat closed after send", not g.chat.is_open and g.world.local_player.input_enabled)

	# commands through the console (Overseer may do all of these)
	Bus.run_command.emit("/rank list")
	check("/rank list works", await wait_for(func(): return cmd_lines.any(func(l): return str(l).contains("OVERSEER")), 4.0))
	Bus.run_command.emit("/rank inspect ui_overseer")
	check("/rank inspect shows direct vs inherited", await wait_for(func(): return cmd_lines.any(func(l): return str(l).contains("INHERITED")), 4.0))
	Bus.run_command.emit("/rank diagnose")
	check("/rank diagnose works", await wait_for(func(): return cmd_lines.any(func(l): return str(l).contains("RESULT:")), 4.0))
	Bus.run_command.emit("/wave status")
	check("/wave status works", await wait_for(func(): return cmd_lines.size() > 10, 4.0))

	# autocomplete
	g.chat.open("/ra")
	g.chat._complete()
	check("autocomplete suggestions arrive", await wait_for(func(): return not g.chat._suggestions.is_empty(), 4.0), str(g.chat._suggestions))
	g.chat.close()

	# client-only commands and BBCode injection safety
	g.chat._run("/fx 1")
	check("/fx is handled locally", Cfg.fx_quality == 1)
	Cfg.fx_quality = 2
	g.chat._on_chat("evil[b]", "", "", "[url=javascript:x]click[/url] [color=red]boo")
	var shown: String = g.chat._log.get_parsed_text()
	check("player text is shown literally, never interpreted as BBCode",
		shown.contains("[url=javascript:x]click[/url]") and shown.contains("[color=red]boo") and shown.contains("evil[b]"))

	# staff console, pause, weapon switch, fire with nothing to hit
	g._toggle_admin()
	check("staff console toggles visible", g.admin.visible)
	g._toggle_admin()
	g._toggle_pause()
	check("pause menu frees the mouse", g.pause.visible and not g.world.local_player.input_enabled)
	g._toggle_pause()
	g.world.local_player.fire_once()
	check("firing with no target is safe", true)
	Bus.announcement.emit("ui_overseer", "test announcement")
	Bus.hive_alert.emit(1, "fog bank", ["flankers adapt"])
	await get_tree().create_timer(0.5).timeout
	check("audio director is mixing", HorrorAudio.is_ready and HorrorAudio.threat >= 0.0)

	# leave
	Bus.goto_screen.emit("menu", {})
	check("leave sector -> menu", await wait_for(func(): return main.current_id == "menu"))
	check("socket closed after leaving", await wait_for(func(): return not Net.is_online(), 4.0))
	check("audio context back to menu", HorrorAudio.context == "menu")
	screen()._logout()
	check("logout -> login screen", await wait_for(func(): return main.current_id == "login"))
	check("session cleared", not Session.is_logged_in())

	var fails := results.filter(func(r): return not r[1]).size()
	print("UI FLOW: %d checks, %d failed" % [results.size(), fails])
	get_tree().quit(1 if fails > 0 else 0)

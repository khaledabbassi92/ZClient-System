extends Screen

func _build() -> void:
	var col := centered_panel(560)
	col.add_child(UiKit.label("OPERATIVE FILE", 30, HorrorTheme.BLOOD_HI))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	col.add_child(body)
	col.add_child(UiKit.button("BACK", func(): goto("menu"), Vector2(160, 40)))
	_render(body)
	var r := await Session.refresh_profile()
	if is_inside_tree() and r.ok:
		_render(body)

func _render(body: VBoxContainer) -> void:
	for c in body.get_children():
		c.queue_free()
	var card := Session.card
	var stats: Dictionary = card.get("progression", {}).get("stats", {})
	var prog: Dictionary = card.get("progression", {})
	body.add_child(UiKit.label(str(card.get("display_name", Session.username)), 24))
	for r in card.get("identity", {}).get("staff_roles", []):
		body.add_child(UiKit.label("%s  %s" % [str(r.get("short_tag", "")), str(r.get("display_name", ""))], 15, HorrorTheme.STAFF_RED))
	for r in card.get("identity", {}).get("player_ranks", []):
		body.add_child(UiKit.label("%s  %s" % [str(r.get("short_tag", "")), str(r.get("display_name", ""))], 14, HorrorTheme.AMBER))
	body.add_child(UiKit.spacer(8))
	var xp_into := float(prog.get("xp_into_level", 0))
	var xp_need := maxf(1.0, float(prog.get("xp_for_next_level", 1)))
	body.add_child(UiKit.label("LEVEL %d   (%d / %d XP)" % [int(stats.get("level", 1)), int(xp_into), int(xp_need)], 15))
	var bar := ProgressBar.new()
	bar.max_value = xp_need
	bar.value = xp_into
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 12)
	body.add_child(bar)
	body.add_child(UiKit.spacer(8))
	for k in ["kills", "headshots", "deaths", "waves_survived", "damage_dealt"]:
		body.add_child(UiKit.label("%-16s %s" % [k.replace("_", " ").to_upper(), str(int(stats.get(k, 0)))], 14, HorrorTheme.DIM))
	body.add_child(UiKit.spacer(8))
	body.add_child(UiKit.label("ARMORY: " + ", ".join(PackedStringArray(Session.unlocked_weapons())), 13, HorrorTheme.DIM))

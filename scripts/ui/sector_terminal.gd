extends CanvasLayer
## Red & black Sector Terminal overlay (toggle with B) wired directly to
## ZServer-Engine's sector economy REST endpoints and slash commands.
## Always keeps MOUSE_FILTER_IGNORE when closed so mouse look is never blocked.

enum Tab { LOADOUT, STORE, MARKET, TRADES, PROFILE }

const COL_BACKDROP := Color(0.012, 0.006, 0.008, 0.78)
const COL_PANEL := Color(0.028, 0.016, 0.019, 0.97)
const COL_SURFACE := Color(0.060, 0.030, 0.034, 0.98)
const COL_SURFACE_HI := Color(0.115, 0.044, 0.048, 0.98)
const COL_BORDER := Color(0.42, 0.12, 0.13, 0.92)
const COL_BORDER_DIM := Color(0.24, 0.08, 0.09, 0.78)
const COL_RED := Color(0.84, 0.14, 0.16, 1.0)
const COL_RED_BRIGHT := Color(0.98, 0.24, 0.26, 1.0)
const COL_TEXT := Color(0.94, 0.91, 0.88, 1.0)
const COL_MUTED := Color(0.64, 0.56, 0.56, 1.0)
const COL_DIM := Color(0.46, 0.40, 0.40, 1.0)
const COL_OK := Color(0.48, 0.80, 0.58, 1.0)
const COL_GOLD := Color(0.94, 0.78, 0.42, 1.0)

var is_open: bool = false
var _active_tab: Tab = Tab.LOADOUT

var _backdrop: ColorRect
var _title_lbl: Label
var _sector_meta_lbl: Label
var _cash_lbl: Label
var _slots_lbl: Label
var _feedback_lbl: Label
var _tab_buttons: Dictionary = {}
var _list_box: VBoxContainer
var _quick_bar: HBoxContainer

func _ready() -> void:
	layer = 3
	_build_ui()
	GameEventBus.sector_data_updated.connect(_on_sector_data)
	GameEventBus.wallet_updated.connect(_on_wallet_updated)
	GameEventBus.command_result_received.connect(_on_command_result)
	GameEventBus.server_error_received.connect(_on_server_error)
	GameEventBus.auth_succeeded.connect(func(_c, _s, _hz, _r): _refresh_header())

func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.visible = false
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.color = COL_BACKDROP
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(880, 560)
	panel.add_theme_stylebox_override("panel", _make_style(COL_PANEL, COL_BORDER, 2, 22, 18))
	center.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	panel.add_child(root)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root.add_child(header)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	header.add_child(title_col)

	_title_lbl = Label.new()
	_title_lbl.text = "SECTOR TERMINAL"
	_title_lbl.add_theme_font_size_override("font_size", 20)
	_title_lbl.modulate = COL_RED_BRIGHT
	title_col.add_child(_title_lbl)

	_sector_meta_lbl = Label.new()
	_sector_meta_lbl.text = "SECTOR-01 · TIER 1"
	_sector_meta_lbl.add_theme_font_size_override("font_size", 11)
	_sector_meta_lbl.modulate = COL_MUTED
	title_col.add_child(_sector_meta_lbl)

	var wallet_col := VBoxContainer.new()
	wallet_col.add_theme_constant_override("separation", 2)
	header.add_child(wallet_col)

	_cash_lbl = Label.new()
	_cash_lbl.text = "$0 BANK · $0 CARRIED"
	_cash_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cash_lbl.add_theme_font_size_override("font_size", 13)
	_cash_lbl.modulate = COL_GOLD
	wallet_col.add_child(_cash_lbl)

	_slots_lbl = Label.new()
	_slots_lbl.text = "BAG 0 · STASH 0/32"
	_slots_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_slots_lbl.add_theme_font_size_override("font_size", 11)
	_slots_lbl.modulate = COL_MUTED
	wallet_col.add_child(_slots_lbl)

	var close_btn := _make_btn("CLOSE [B]", false)
	close_btn.custom_minimum_size = Vector2(96, 34)
	close_btn.pressed.connect(func(): set_open(false))
	header.add_child(close_btn)

	root.add_child(_make_hairline())

	# Tab strip
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	root.add_child(tab_row)
	for entry in [
		[Tab.LOADOUT, "LOADOUT"],
		[Tab.STORE, "STORE"],
		[Tab.MARKET, "MARKET"],
		[Tab.TRADES, "TRADES"],
		[Tab.PROFILE, "SECTORS & PROFILE"],
	]:
		var tid: Tab = entry[0]
		var btn := Button.new()
		btn.text = entry[1]
		btn.custom_minimum_size = Vector2(118, 32)
		btn.pressed.connect(func(): _switch_tab(tid))
		_tab_buttons[tid] = btn
		tab_row.add_child(btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.add_child(spacer)

	var refresh_btn := _make_btn("REFRESH", false)
	refresh_btn.custom_minimum_size = Vector2(88, 32)
	refresh_btn.pressed.connect(func():
		ZServerClient.refresh_sector_state()
		_set_feedback("Refreshing from server...", COL_MUTED)
	)
	tab_row.add_child(refresh_btn)

	# Context quick action bar
	_quick_bar = HBoxContainer.new()
	_quick_bar.add_theme_constant_override("separation", 8)
	root.add_child(_quick_bar)

	# Scrollable list body
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_list_box)

	root.add_child(_make_hairline())

	_feedback_lbl = Label.new()
	_feedback_lbl.text = "Ready."
	_feedback_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_lbl.add_theme_font_size_override("font_size", 12)
	_feedback_lbl.modulate = COL_MUTED
	root.add_child(_feedback_lbl)

	_update_tab_styles()

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var chat := get_parent().get_node_or_null("CommandChat")
	if chat != null and bool(chat.get("is_open")):
		return
	var hud := get_parent().get_node_or_null("GameHUD")
	if hud != null and hud.has_method("is_pause_open") and bool(hud.call("is_pause_open")):
		return
	if is_open and event.keycode == KEY_ESCAPE:
		set_open(false)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_sector"):
		set_open(not is_open)
		get_viewport().set_input_as_handled()

func set_open(open: bool) -> void:
	is_open = open
	_backdrop.visible = open
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP if open else Control.MOUSE_FILTER_IGNORE
	GameEventBus.terminal_focus_changed.emit(open)
	if open:
		_refresh_header()
		ZServerClient.refresh_sector_state()
		_render_active_tab()

func _switch_tab(tab: Tab) -> void:
	_active_tab = tab
	_update_tab_styles()
	_render_active_tab()

func _update_tab_styles() -> void:
	for k in _tab_buttons.keys():
		var btn: Button = _tab_buttons[k]
		if k == _active_tab:
			btn.add_theme_stylebox_override("normal", _make_style(COL_SURFACE_HI, COL_RED, 2, 10, 6))
			btn.add_theme_stylebox_override("hover", _make_style(COL_SURFACE_HI, COL_RED_BRIGHT, 2, 10, 6))
			btn.modulate = COL_TEXT
		else:
			btn.add_theme_stylebox_override("normal", _make_style(Color(0, 0, 0, 0), COL_BORDER_DIM, 2, 10, 6))
			btn.add_theme_stylebox_override("hover", _make_style(COL_SURFACE, COL_BORDER, 2, 10, 6))
			btn.modulate = COL_MUTED

func _refresh_header() -> void:
	var sec: Dictionary = ZServerClient.current_sector
	var sid: String = String(sec.get("sector_preset_id", ZServerClient.current_server_id))
	if sid == "":
		sid = "ZSERVER"
	var tier: int = int(sec.get("sector_tier", 1))
	var safe: bool = bool(sec.get("safe_zone", false))
	var zone_txt: String = "SAFE ZONE" if safe else "QUARANTINE · T%d" % tier
	var mult: float = float(sec.get("loot_multiplier", 1.0))
	_sector_meta_lbl.text = "%s · %s · LOOT x%.2f" % [sid.to_upper(), zone_txt, mult]
	_cash_lbl.text = "$%d BANK  ·  $%d CARRIED" % [ZServerClient.banked_cash, ZServerClient.carried_cash]
	_slots_lbl.text = "BAG %d  ·  STASH %d/%d" % [ZServerClient.bag_count, ZServerClient.stash_count, ZServerClient.stash_slots]

func _clear_container(box: Container) -> void:
	for ch in box.get_children():
		ch.queue_free()

func _run_cmd(cmd: String) -> void:
	_set_feedback("> " + cmd, COL_MUTED)
	ZServerClient.send_command(cmd)

func _render_active_tab() -> void:
	_clear_container(_quick_bar)
	_clear_container(_list_box)
	_refresh_header()
	match _active_tab:
		Tab.LOADOUT:
			_render_loadout()
		Tab.STORE:
			_render_store()
		Tab.MARKET:
			_render_market()
		Tab.TRADES:
			_render_trades()
		Tab.PROFILE:
			_render_profile_and_sectors()

func _render_loadout() -> void:
	_add_quick_btn("EXTRACT LOOT", func(): _run_cmd("/extract"))
	_add_quick_btn("REPAIR GEAR", func(): _run_cmd("/shop repair"))
	_add_quick_btn("UPGRADE STASH", func(): _run_cmd("/stash upgrade"))
	_add_quick_btn("DEPOSIT ALL", func(): _run_cmd("/bank deposit all"))

	if ZServerClient.owned_items.is_empty():
		_add_empty("No items loaded yet. Press REFRESH or claim loot in sector.")
		return

	for raw in ZServerClient.owned_items:
		if not (raw is Dictionary):
			continue
		var item: Dictionary = raw
		var item_id: String = String(item.get("item_id", "ITEM"))
		var def: Dictionary = ZServerCatalog.get_item(item_id)
		var name_txt: String = String(def.get("display_name", item_id))
		var cat: String = String(def.get("category", "item")).to_upper()
		var loc: String = String(item.get("location", "stash")).to_upper()
		var qty: int = int(item.get("quantity", 1))
		var dur: int = int(item.get("durability", 0))
		var max_dur: int = int(item.get("max_durability", 0))
		var mods: Variant = item.get("mods", [])
		var eq_slot: Variant = item.get("equipped_slot", null)
		var inst_id: String = String(item.get("instance_id", ""))
		var short_ref: String = inst_id.substr(0, 8) if inst_id != "" else item_id

		var sub_parts: Array[String] = [cat, loc]
		if max_dur > 0:
			sub_parts.append("DUR %d/%d" % [dur, max_dur])
		if eq_slot != null and String(eq_slot) != "":
			sub_parts.append("EQUIPPED")
		if mods is Array and not mods.is_empty():
			sub_parts.append("MODS: " + ", ".join(PackedStringArray(mods)))

		var row := _add_row_card("%s  ×%d" % [name_txt, qty], " · ".join(sub_parts))
		if cat == "CONSUMABLE":
			var ubtn := _make_btn("USE", true)
			ubtn.pressed.connect(func(): _run_cmd("/use %s" % item_id))
			row.add_child(ubtn)
		elif cat in ["WEAPON", "ARMOR", "BACKPACK"]:
			var ebtn := _make_btn("EQUIP", false)
			ebtn.pressed.connect(func(): _run_cmd("/equip %s" % short_ref))
			row.add_child(ebtn)
		elif cat == "WEAPON_MOD":
			var mbtn := _make_btn("ATTACH HINT", false)
			mbtn.pressed.connect(func(): _set_feedback("Attach via chat: /mod attach <weapon_ref> %s" % short_ref, COL_MUTED))
			row.add_child(mbtn)
		if int(def.get("sell_price", 0)) > 0:
			var sbtn := _make_btn("SELL $%d" % int(def.get("sell_price", 0)), false)
			sbtn.pressed.connect(func(): _run_cmd("/shop sell %s 1" % short_ref))
			row.add_child(sbtn)

func _render_store() -> void:
	_add_quick_btn("DEPOSIT ALL", func(): _run_cmd("/bank deposit all"))
	_add_quick_btn("WITHDRAW $250", func(): _run_cmd("/bank withdraw 250"))
	_add_quick_btn("REPAIR ALL", func(): _run_cmd("/shop repair"))

	var items: Array = ZServerCatalog.get_all_items()
	if items.is_empty():
		_add_empty("Catalog not loaded yet. Press REFRESH.")
		return

	for raw in items:
		if not (raw is Dictionary):
			continue
		var def: Dictionary = raw
		var iid: String = String(def.get("id", ""))
		var buy_p: int = int(def.get("buy_price", 0))
		var sell_p: int = int(def.get("sell_price", 0))
		var cat: String = String(def.get("category", "")).to_upper()
		var tier: int = int(def.get("min_sector_tier", 1))
		var desc: String = String(def.get("description", ""))
		var sub: String = "%s · T%d — %s" % [cat, tier, desc]
		var row := _add_row_card(String(def.get("display_name", iid)), sub)
		if buy_p > 0:
			var bbtn := _make_btn("BUY $%d" % buy_p, true)
			bbtn.pressed.connect(func(): _run_cmd("/shop buy %s 1" % iid))
			row.add_child(bbtn)
		if sell_p > 0:
			var sbtn := _make_btn("SELL $%d" % sell_p, false)
			sbtn.pressed.connect(func(): _run_cmd("/shop sell %s 1" % iid))
			row.add_child(sbtn)

func _render_market() -> void:
	_add_quick_btn("LISTINGS", func():
		ZServerClient.fetch_market()
		_set_feedback("Market refreshed.", COL_MUTED)
	)
	if ZServerClient.market_listings.is_empty():
		_add_empty("No open flea-market listings. Use /market sell <ref> <price> to post one.")
		return
	for raw in ZServerClient.market_listings:
		if not (raw is Dictionary):
			continue
		var lst: Dictionary = raw
		var lid: String = String(lst.get("listing_id", ""))
		var short_id: String = lid.substr(0, 8)
		var iid: String = String(lst.get("item_id", ""))
		var def: Dictionary = ZServerCatalog.get_item(iid)
		var qty: int = int(lst.get("quantity", 1))
		var price: int = int(lst.get("price_cash", 0))
		var mine: bool = String(lst.get("seller_account_id", "")) == ZServerClient.account_id
		var row := _add_row_card("%s ×%d  —  $%d" % [String(def.get("display_name", iid)), qty, price], "ID %s · %s" % [short_id, "YOUR LISTING" if mine else "PLAYER LISTING"])
		if mine:
			var cbtn := _make_btn("CANCEL", false)
			cbtn.pressed.connect(func(): _run_cmd("/market cancel %s" % short_id))
			row.add_child(cbtn)
		else:
			var bbtn := _make_btn("BUY $%d" % price, true)
			bbtn.pressed.connect(func(): _run_cmd("/market buy %s" % short_id))
			row.add_child(bbtn)

func _render_trades() -> void:
	_add_quick_btn("CHECK TRADES", func():
		ZServerClient.fetch_trades()
		_set_feedback("Trades refreshed.", COL_MUTED)
	)
	if ZServerClient.trade_offers.is_empty():
		_add_empty("No trade offers. Use /trade offer <user> <cash> [req_cash] [item|none] [req_item|none].")
		return
	for raw in ZServerClient.trade_offers:
		if not (raw is Dictionary):
			continue
		var tr: Dictionary = raw
		var tid: String = String(tr.get("trade_id", "")).substr(0, 8)
		var status: String = String(tr.get("status", "pending")).to_upper()
		var off_cash: int = int(tr.get("offered_cash", 0))
		var req_cash: int = int(tr.get("requested_cash", 0))
		var incoming: bool = String(tr.get("to_account_id", "")) == ZServerClient.account_id
		var off_item: Variant = tr.get("offered_item_instance_id", null)
		var req_item: Variant = tr.get("requested_item_instance_id", null)
		var off_tag: String = " + item" if off_item != null and String(off_item) != "" else ""
		var req_tag: String = " + item" if req_item != null and String(req_item) != "" else ""
		var row := _add_row_card(
			"%s OFFER #%s" % ["INCOMING" if incoming else "OUTGOING", tid],
			"Offer $%d%s · Request $%d%s · Status: %s" % [off_cash, off_tag, req_cash, req_tag, status]
		)
		if status == "PENDING":
			if incoming:
				var abtn := _make_btn("ACCEPT", true)
				abtn.pressed.connect(func(): _run_cmd("/trade accept %s" % tid))
				row.add_child(abtn)
			var dbtn := _make_btn("DECLINE" if incoming else "CANCEL", false)
			dbtn.pressed.connect(func(): _run_cmd("/trade decline %s" % tid))
			row.add_child(dbtn)

func _render_profile_and_sectors() -> void:
	var card: Dictionary = ZServerClient.player_card
	var prog: Dictionary = card.get("progression", {}) if card.get("progression") is Dictionary else {}
	var stats: Dictionary = prog.get("stats", {}) if prog.get("stats") is Dictionary else {}
	var ident: Dictionary = card.get("identity", {}) if card.get("identity") is Dictionary else {}
	var tags: Array[String] = []
	if ident.get("primary_identity") is Dictionary:
		tags.append(String(ident["primary_identity"].get("short_tag", "")))
	var sroles: Variant = ident.get("staff_roles", [])
	if sroles is Array:
		for r in sroles:
			if r is Dictionary and String(r.get("short_tag", "")) != "":
				tags.append(String(r["short_tag"]))

	var tag_str: String = (" [%s]" % ", ".join(tags)) if not tags.is_empty() else ""
	var xp_into: int = int(prog.get("xp_into_level", 0))
	var xp_next: int = int(prog.get("xp_for_next_level", 0))
	var xp_progress: String = " (%d/%d next)" % [xp_into, xp_next] if xp_next > 0 else ""
	_add_row_card(
		"%s%s  ·  LVL %d" % [ZServerClient.username, tag_str, int(stats.get("level", 1))],
		"XP %d%s · Kills %d · Headshots %d · Deaths %d · Waves %d" % [
			int(stats.get("total_xp", 0)),
			xp_progress,
			int(stats.get("kills", 0)),
			int(stats.get("headshots", 0)),
			int(stats.get("deaths", 0)),
			int(stats.get("waves_survived", 0)),
		]
	)

	var unlocked: Array = ZServerClient.get_unlocked_weapons()
	var lvl: int = ZServerClient.get_player_level()
	var w_parts: Array[String] = []
	for wid in ZServerCatalog.WEAPON_ORDER:
		var wd: Dictionary = ZServerCatalog.get_weapon(wid)
		var ok: bool = ZServerCatalog.is_weapon_unlocked(wid, lvl, unlocked)
		w_parts.append("%s %s" % [String(wd.get("short", wid)), "✓" if ok else "L%d" % int(wd.get("unlock_level", 1))])
	_add_row_card("ARMORY CLEARANCE", "  ·  ".join(w_parts))

	var sectors: Array = ZServerCatalog.get_all_sectors()
	if sectors.is_empty():
		_add_empty("Sector directory unavailable.")
		return
	var active_id: String = String(ZServerClient.current_sector.get("sector_preset_id", ZServerClient.current_server_id))
	for raw in sectors:
		if not (raw is Dictionary):
			continue
		var sec: Dictionary = raw
		var sid: String = String(sec.get("id", ""))
		var dname: String = String(sec.get("display_name", sid))
		var tier: int = int(sec.get("tier", 0))
		var mult: float = float(sec.get("loot_multiplier", 0.0))
		var req_key: Variant = sec.get("entry_key_item_id", null)
		var key_txt: String = " · Key: %s" % String(req_key) if req_key != null and String(req_key) != "" else ""
		var desc: String = String(sec.get("description", ""))
		var row := _add_row_card(dname, "T%d · Loot x%.2f%s — %s" % [tier, mult, key_txt, desc])
		var ibtn := _make_btn("INFO", false)
		ibtn.pressed.connect(func(): _run_cmd("/sector info %s" % sid))
		row.add_child(ibtn)
		if sid == active_id:
			var cur_lbl := Label.new()
			cur_lbl.text = "ACTIVE"
			cur_lbl.add_theme_font_size_override("font_size", 11)
			cur_lbl.modulate = COL_OK
			cur_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(cur_lbl)
		else:
			var shard: Dictionary = ZServerClient.find_live_server(sid)
			var shard_ep: String = String(shard.get("endpoint", ""))
			if not shard.is_empty() and AppConfig.is_ws_transfer_endpoint(shard_ep):
				var tbtn := _make_btn("TRANSFER", true)
				tbtn.pressed.connect(func():
					_set_feedback("Requesting transfer to %s..." % sid, COL_MUTED)
					ZServerClient.request_transfer(sid)
				)
				row.add_child(tbtn)
			elif ZServerClient.is_staff:
				var swbtn := _make_btn("SWITCH PRESET", true)
				swbtn.pressed.connect(func(): _run_cmd("/sector set %s" % sid))
				row.add_child(swbtn)

func _add_quick_btn(text: String, cb: Callable) -> void:
	var btn := _make_btn(text, false)
	btn.custom_minimum_size = Vector2(0, 28)
	btn.pressed.connect(cb)
	_quick_bar.add_child(btn)

func _add_empty(msg: String) -> void:
	var lbl := Label.new()
	lbl.text = msg
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.modulate = COL_DIM
	_list_box.add_child(lbl)

func _add_row_card(title_txt: String, sub_txt: String) -> HBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_style(COL_SURFACE, COL_BORDER_DIM, 2, 12, 8))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	row.add_child(v)

	var t := Label.new()
	t.text = title_txt
	t.add_theme_font_size_override("font_size", 13)
	t.modulate = COL_TEXT
	v.add_child(t)

	var s := Label.new()
	s.text = sub_txt
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	s.add_theme_font_size_override("font_size", 11)
	s.modulate = COL_MUTED
	v.add_child(s)

	_list_box.add_child(card)
	return row

func _make_btn(label_txt: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = label_txt
	b.add_theme_font_size_override("font_size", 11)
	if primary:
		b.add_theme_stylebox_override("normal", _make_style(COL_RED, COL_RED_BRIGHT, 2, 10, 5))
		b.add_theme_stylebox_override("hover", _make_style(COL_RED_BRIGHT, COL_RED_BRIGHT, 2, 10, 5))
		b.modulate = Color(1, 1, 1, 1)
	else:
		b.add_theme_stylebox_override("normal", _make_style(Color(0, 0, 0, 0), COL_BORDER, 2, 10, 5))
		b.add_theme_stylebox_override("hover", _make_style(COL_SURFACE_HI, COL_RED, 2, 10, 5))
		b.modulate = COL_TEXT
	return b

func _make_hairline() -> ColorRect:
	var r := ColorRect.new()
	r.color = COL_BORDER_DIM
	r.custom_minimum_size = Vector2(0, 1)
	return r

func _make_style(bg: Color, border: Color, radius: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1 if border.a > 0.01 else 0)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s

func _set_feedback(msg: String, col: Color) -> void:
	if _feedback_lbl != null:
		_feedback_lbl.text = msg
		_feedback_lbl.modulate = col

func _on_sector_data(_kind: String, _payload: Dictionary) -> void:
	if is_open:
		_render_active_tab()

func _on_wallet_updated(_bank: int, _car: int, _db: int, _dc: int, _reason: String) -> void:
	_refresh_header()

func _on_command_result(output: Dictionary) -> void:
	var ok: bool = bool(output.get("ok", true))
	var lines: Array = output.get("lines", [])
	if is_open and not lines.is_empty():
		_set_feedback(String(lines[0]), COL_OK if ok else COL_RED_BRIGHT)
		ZServerClient.fetch_wallet()
		ZServerClient.fetch_items()
		if _active_tab == Tab.MARKET:
			ZServerClient.fetch_market()
		elif _active_tab == Tab.TRADES:
			ZServerClient.fetch_trades()

func _on_server_error(msg: String) -> void:
	if is_open:
		_set_feedback(msg, COL_RED_BRIGHT)

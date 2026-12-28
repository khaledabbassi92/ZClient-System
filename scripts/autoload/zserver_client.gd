extends Node
## Native Godot 4 WebSocket + HTTP client wired to khaledabbassi92/ZServer-Engine.
## Implements PROTOCOL_VERSION = 1 JSON messages, supply crate claiming,
## wallet/loot/death/crate events, and authenticated sector economy REST APIs.

enum ConnState { DISCONNECTED, CONNECTING, AUTHENTICATING, CONNECTED, RECONNECTING }

var state: ConnState = ConnState.DISCONNECTED
var token: String = ""
var player_card: Dictionary = {}
var account_id: String = ""
var username: String = ""
var current_server_id: String = ""
var tick_rate_hz: int = 20
var last_rtt_ms: int = 0
var is_staff: bool = false
var staff_priority: Variant = null

# Cached sector & economy state hydrated from WS + REST
var banked_cash: int = 0
var carried_cash: int = 0
var stash_slots: int = 32
var bag_count: int = 0
var stash_count: int = 0
var current_sector: Dictionary = {}
var server_instances: Array = []
var owned_items: Array = []
var trade_offers: Array = []
var market_listings: Array = []

var _socket: WebSocketPeer = WebSocketPeer.new()
var _crypto: Crypto = Crypto.new()
var _seq: int = 0
var _ping_timer: float = 0.0
var _reconnect_timer: float = 0.0
var _reconnect_attempts: int = 0
var _initial_connect_attempts: int = 0
var _has_connected_once: bool = false
var _manual_disconnect: bool = false

var _http_health: HTTPRequest
var _http_servers: HTTPRequest
var _http_auth: HTTPRequest
var _http_me: HTTPRequest
var _http_catalog: HTTPRequest
var _http_wallet: HTTPRequest
var _http_items: HTTPRequest
var _http_trades: HTTPRequest
var _http_market: HTTPRequest

func _ready() -> void:
	_http_health = _make_http("HttpHealth", _on_health_done)
	_http_servers = _make_http("HttpServers", _on_servers_done)
	_http_auth = _make_http("HttpAuth", _on_auth_http_done)
	_http_me = _make_http("HttpMe", _on_me_done)
	_http_catalog = _make_http("HttpCatalog", _on_catalog_done)
	_http_wallet = _make_http("HttpWallet", _on_wallet_done)
	_http_items = _make_http("HttpItems", _on_items_done)
	_http_trades = _make_http("HttpTrades", _on_trades_done)
	_http_market = _make_http("HttpMarket", _on_market_done)
	set_process(true)

func _make_http(node_name: String, cb: Callable) -> HTTPRequest:
	var req := HTTPRequest.new()
	req.name = node_name
	req.timeout = 8.0
	add_child(req)
	req.request_completed.connect(cb)
	return req

func _auth_headers() -> PackedStringArray:
	if token == "":
		return PackedStringArray()
	return PackedStringArray(["Authorization: Bearer " + token])

# --- HTTP Discovery, Auth & Sector Economy ---

func check_health() -> void:
	var url: String = AppConfig.server_http_url.trim_suffix("/") + "/health"
	_http_health.cancel_request()
	var err := _http_health.request(url)
	if err != OK:
		GameEventBus.health_checked.emit(false, {"error": "HTTP error %d" % err})

func fetch_servers() -> void:
	var url: String = AppConfig.server_http_url.trim_suffix("/") + "/api/v1/servers"
	_http_servers.cancel_request()
	_http_servers.request(url)

func fetch_catalog() -> void:
	var url: String = AppConfig.server_http_url.trim_suffix("/") + "/api/v1/catalog"
	_http_catalog.cancel_request()
	_http_catalog.request(url)

func fetch_wallet() -> void:
	if token == "":
		return
	var url: String = AppConfig.server_http_url.trim_suffix("/") + "/api/v1/me/wallet"
	_http_wallet.cancel_request()
	_http_wallet.request(url, _auth_headers())

func fetch_items() -> void:
	if token == "":
		return
	var url: String = AppConfig.server_http_url.trim_suffix("/") + "/api/v1/me/items"
	_http_items.cancel_request()
	_http_items.request(url, _auth_headers())

func fetch_trades() -> void:
	if token == "":
		return
	var url: String = AppConfig.server_http_url.trim_suffix("/") + "/api/v1/me/trades"
	_http_trades.cancel_request()
	_http_trades.request(url, _auth_headers())

func fetch_market() -> void:
	var url: String = AppConfig.server_http_url.trim_suffix("/") + "/api/v1/market"
	_http_market.cancel_request()
	_http_market.request(url)

func fetch_me() -> void:
	if token == "":
		return
	var url: String = AppConfig.server_http_url.trim_suffix("/") + "/api/v1/auth/me"
	_http_me.cancel_request()
	_http_me.request(url, _auth_headers())

func refresh_sector_state() -> void:
	fetch_servers()
	fetch_catalog()
	fetch_me()
	fetch_wallet()
	fetch_items()
	fetch_trades()
	fetch_market()

func find_live_server(server_id: String) -> Dictionary:
	for raw in server_instances:
		if raw is Dictionary and String(raw.get("server_id", "")) == server_id:
			return raw
	return {}

func register_account(user: String, password: String) -> void:
	_post_auth("/api/v1/auth/register", user, password)

func login_account(user: String, password: String) -> void:
	_post_auth("/api/v1/auth/login", user, password)

func _post_auth(endpoint: String, user: String, password: String) -> void:
	var url: String = AppConfig.server_http_url.trim_suffix("/") + endpoint
	var payload: String = JSON.stringify({
		"username": user.strip_edges(),
		"password": password,
	})
	_http_auth.cancel_request()
	var err := _http_auth.request(url, ["Content-Type: application/json"], HTTPClient.METHOD_POST, payload)
	if err != OK:
		GameEventBus.auth_failed.emit("Cannot reach server (%s)" % url)

func _on_health_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		GameEventBus.health_checked.emit(false, {"code": code})
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary:
		GameEventBus.health_checked.emit(true, parsed)
	else:
		GameEventBus.health_checked.emit(false, {"error": "Invalid JSON"})

func _on_servers_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		server_instances = []
		GameEventBus.servers_listed.emit([])
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Array:
		server_instances = parsed
		GameEventBus.servers_listed.emit(parsed)
	elif parsed is Dictionary and parsed.has("servers") and parsed["servers"] is Array:
		server_instances = parsed["servers"]
		GameEventBus.servers_listed.emit(parsed["servers"])
	else:
		server_instances = []
		GameEventBus.servers_listed.emit([])

func _on_me_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary:
		if parsed.get("card") is Dictionary:
			player_card = parsed["card"]
			account_id = String(player_card.get("account_id", account_id))
			username = String(player_card.get("username", username))
		is_staff = bool(parsed.get("is_staff", false))
		staff_priority = parsed.get("staff_priority", null)
		GameEventBus.profile_updated.emit(player_card, is_staff, staff_priority)
		GameEventBus.sector_data_updated.emit("profile", parsed)

func _on_catalog_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary:
		ZServerCatalog.sync_from_server(parsed)
		GameEventBus.sector_data_updated.emit("catalog", parsed)

func _on_wallet_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary:
		if parsed.get("wallet") is Dictionary:
			var w: Dictionary = parsed["wallet"]
			banked_cash = int(w.get("banked_cash", banked_cash))
			carried_cash = int(w.get("carried_cash", carried_cash))
			stash_slots = int(w.get("stash_slots", stash_slots))
		bag_count = int(parsed.get("bag_count", bag_count))
		stash_count = int(parsed.get("stash_count", stash_count))
		if parsed.get("sector") is Dictionary:
			current_sector = parsed["sector"]
		GameEventBus.sector_data_updated.emit("wallet", parsed)
		GameEventBus.wallet_updated.emit(banked_cash, carried_cash, 0, 0, "sync")

func _on_items_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary and parsed.get("items") is Array:
		owned_items = parsed["items"]
		GameEventBus.sector_data_updated.emit("items", parsed)

func _on_trades_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary and parsed.get("trades") is Array:
		trade_offers = parsed["trades"]
		GameEventBus.sector_data_updated.emit("trades", parsed)

func _on_market_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary and parsed.get("listings") is Array:
		market_listings = parsed["listings"]
		GameEventBus.sector_data_updated.emit("market", parsed)

func _on_auth_http_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var text: String = body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if result != HTTPRequest.RESULT_SUCCESS:
		GameEventBus.auth_failed.emit("Connection refused. Is ZServer-Engine running on %s?" % AppConfig.server_http_url)
		return
	if code < 200 or code >= 300:
		var msg: String = "Authentication failed (%d)" % code
		if parsed is Dictionary and parsed.has("error"):
			msg = String(parsed["error"])
		GameEventBus.auth_failed.emit(msg)
		return
	if parsed is Dictionary and parsed.has("token"):
		token = String(parsed["token"])
		if parsed.has("card") and parsed["card"] is Dictionary:
			player_card = parsed["card"]
			account_id = String(player_card.get("account_id", ""))
			username = String(player_card.get("username", ""))
		_has_connected_once = false
		_initial_connect_attempts = 0
		AppConfig.server_http_url = AppConfig.derive_http_url(AppConfig.server_http_url)
		AppConfig.server_ws_url = AppConfig.derive_ws_url(AppConfig.server_http_url)
		connect_ws()
	else:
		GameEventBus.auth_failed.emit("Unexpected auth response payload")

# --- WebSocket Transport ---

func connect_ws(override_url: String = "") -> void:
	_manual_disconnect = false
	if override_url != "":
		AppConfig.server_ws_url = override_url
	elif AppConfig.server_ws_url.strip_edges() == "":
		AppConfig.server_ws_url = AppConfig.derive_ws_url(AppConfig.server_http_url)
	if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN or _socket.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_socket.close(1000, "reconnect")
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = 1024 * 512
	_socket.outbound_buffer_size = 1024 * 256
	_set_state(ConnState.CONNECTING, AppConfig.server_ws_url)
	var err := _socket.connect_to_url(AppConfig.server_ws_url)
	if err != OK:
		_schedule_reconnect("WS connect error %d" % err)

func disconnect_ws(clear_session: bool = false) -> void:
	_manual_disconnect = true
	_reconnect_timer = 0.0
	_reconnect_attempts = 0
	_initial_connect_attempts = 0
	_has_connected_once = false
	if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN or _socket.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_socket.close(1000, "client_disconnect")
	if clear_session:
		token = ""
		player_card = {}
		account_id = ""
		username = ""
		current_server_id = ""
		last_rtt_ms = 0
		is_staff = false
		staff_priority = null
		banked_cash = 0
		carried_cash = 0
		bag_count = 0
		stash_count = 0
		current_sector = {}
		server_instances.clear()
		owned_items.clear()
		trade_offers.clear()
		market_listings.clear()
	_set_state(ConnState.DISCONNECTED, "Disconnected")

func is_ready_for_gameplay() -> bool:
	return state == ConnState.CONNECTED and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN

func get_player_level() -> int:
	var prog: Variant = player_card.get("progression", {})
	if prog is Dictionary and prog.get("stats") is Dictionary:
		return maxi(1, int(prog["stats"].get("level", 1)))
	return 1

func get_unlocked_weapons() -> Array:
	var inv: Variant = player_card.get("inventory", {})
	if inv is Dictionary and inv.get("unlocked_weapons") is Array:
		return inv["unlocked_weapons"]
	return []

func _process(delta: float) -> void:
	if _reconnect_timer > 0.0:
		_reconnect_timer -= delta
		if _reconnect_timer <= 0.0 and not _manual_disconnect and token != "":
			connect_ws()
		return

	if state == ConnState.DISCONNECTED:
		return

	_socket.poll()
	var ws_state: int = _socket.get_ready_state()

	if ws_state == WebSocketPeer.STATE_OPEN:
		if state == ConnState.CONNECTING or state == ConnState.RECONNECTING:
			_set_state(ConnState.AUTHENTICATING, "Verifying session token")
			_send_json({
				"type": "authenticate",
				"token": token,
				"client_version": AppConfig.client_version,
			})
		while _socket.get_available_packet_count() > 0:
			var pkt: PackedByteArray = _socket.get_packet()
			_handle_packet(pkt.get_string_from_utf8())
		if state == ConnState.CONNECTED:
			_ping_timer += delta
			if _ping_timer >= 2.5:
				_ping_timer = 0.0
				send_ping()
	elif ws_state == WebSocketPeer.STATE_CLOSED:
		if _manual_disconnect:
			_set_state(ConnState.DISCONNECTED, "Closed")
		else:
			_schedule_reconnect("Socket closed (%d)" % _socket.get_close_code())

func _schedule_reconnect(reason: String) -> void:
	if _manual_disconnect or token == "":
		_set_state(ConnState.DISCONNECTED, reason)
		return
	if not _has_connected_once:
		_initial_connect_attempts += 1
		if _initial_connect_attempts >= 2:
			_manual_disconnect = true
			_set_state(ConnState.DISCONNECTED, reason)
			GameEventBus.auth_failed.emit("WebSocket handshake failed (%s). Check %s." % [reason, AppConfig.server_ws_url])
			return
	_reconnect_attempts += 1
	var delay: float = minf(pow(1.6, float(_reconnect_attempts)), AppConfig.reconnect_max_backoff_secs)
	_reconnect_timer = delay
	_set_state(ConnState.RECONNECTING, "%s — retry in %.1fs" % [reason, delay])

func _set_state(new_state: ConnState, detail: String) -> void:
	state = new_state
	var label: String = ConnState.keys()[new_state].to_lower()
	GameEventBus.connection_state_changed.emit(label, detail)

# --- Outbound ClientMessages (exact snake_case wire format) ---

func send_move_intent(pos: Vector3, aim_dir: Vector3) -> void:
	if not is_ready_for_gameplay():
		return
	_seq += 1
	var clamped := Vector3(
		clampf(pos.x, -30.0, 30.0),
		clampf(pos.y, 0.0, 8.0),
		clampf(pos.z, -30.0, 30.0)
	)
	var dir: Vector3 = aim_dir.normalized() if aim_dir.length_squared() > 0.0001 else Vector3.FORWARD
	_send_json({
		"type": "move_intent",
		"pos": {"x": clamped.x, "y": clamped.y, "z": clamped.z},
		"aim_dir": {"x": dir.x, "y": dir.y, "z": dir.z},
		"seq": _seq,
	})

func send_fire_intent(weapon_id: String, aim_dir: Vector3, target_entity_id: int, claim_headshot: bool) -> void:
	if not is_ready_for_gameplay():
		return
	_seq += 1
	var dir: Vector3 = aim_dir.normalized() if aim_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var nonce: String = _crypto.generate_random_bytes(12).hex_encode() + "-" + str(_seq)
	_send_json({
		"type": "fire_intent",
		"weapon_id": weapon_id,
		"aim_dir": {"x": dir.x, "y": dir.y, "z": dir.z},
		"target_entity_id": target_entity_id,
		"claim_headshot": claim_headshot,
		"seq": _seq,
		"nonce": nonce,
	})

func claim_crate(crate_id: int) -> void:
	if not is_ready_for_gameplay():
		GameEventBus.server_error_received.emit("Not connected to ZServer.")
		return
	_send_json({"type": "claim_crate", "crate_id": crate_id})

func send_chat(message: String) -> void:
	var trimmed: String = message.strip_edges()
	if trimmed.is_empty():
		return
	if trimmed.begins_with("/"):
		send_command(trimmed)
		return
	if trimmed.length() > 280:
		GameEventBus.server_error_received.emit("Chat message must be 280 characters or fewer.")
		return
	if not is_ready_for_gameplay():
		GameEventBus.server_error_received.emit("Not connected to ZServer.")
		return
	_send_json({"type": "chat", "message": trimmed})

func send_command(raw: String) -> void:
	var trimmed: String = raw.strip_edges()
	if trimmed.is_empty():
		return
	if not is_ready_for_gameplay():
		GameEventBus.server_error_received.emit("Not connected to ZServer.")
		return
	if not trimmed.begins_with("/"):
		trimmed = "/" + trimmed
	_send_json({"type": "command", "raw": trimmed})

func request_autocomplete(prefix: String) -> void:
	if not is_ready_for_gameplay():
		return
	_send_json({"type": "autocomplete", "prefix": prefix})

func request_transfer(target_server_id: String) -> void:
	if not is_ready_for_gameplay():
		GameEventBus.server_error_received.emit("Not connected to ZServer.")
		return
	_send_json({"type": "request_transfer", "target_server_id": target_server_id})

func send_ping() -> void:
	_send_json({"type": "ping", "ts_ms": Time.get_ticks_msec()})

func _send_json(payload: Dictionary) -> void:
	if _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_socket.send_text(JSON.stringify(payload))

# --- Inbound ServerMessages ---

func _handle_packet(raw: String) -> void:
	var msg: Variant = JSON.parse_string(raw)
	if not (msg is Dictionary):
		return
	var msg_type: String = String(msg.get("type", ""))
	match msg_type:
		"authenticated":
			_reconnect_attempts = 0
			_initial_connect_attempts = 0
			_has_connected_once = true
			player_card = msg.get("card", player_card)
			account_id = String(player_card.get("account_id", account_id))
			username = String(player_card.get("username", username))
			current_server_id = String(msg.get("server_id", ""))
			tick_rate_hz = int(msg.get("tick_rate_hz", 20))
			_set_state(ConnState.CONNECTED, "Linked to %s (%d Hz)" % [current_server_id, tick_rate_hz])
			refresh_sector_state()
			GameEventBus.auth_succeeded.emit(player_card, current_server_id, tick_rate_hz, bool(msg.get("resumed_session", false)))
		"world_snapshot":
			GameEventBus.world_snapshot_received.emit(msg)
		"combat_result":
			var hit_d: Dictionary = msg.get("hit", {}) if msg.get("hit") is Dictionary else {}
			var xp_v: Variant = msg.get("xp", null)
			if player_card.get("progression") is Dictionary and player_card["progression"].get("stats") is Dictionary:
				var stats: Dictionary = player_card["progression"]["stats"]
				if bool(hit_d.get("killed", false)):
					stats["kills"] = int(stats.get("kills", 0)) + 1
					if bool(hit_d.get("headshot", false)):
						stats["headshots"] = int(stats.get("headshots", 0)) + 1
				if xp_v is Dictionary:
					stats["level"] = int(xp_v.get("new_level", get_player_level()))
					stats["total_xp"] = int(xp_v.get("new_total_xp", stats.get("total_xp", 0)))
					if bool(xp_v.get("leveled_up", false)):
						fetch_me()
			GameEventBus.combat_result_received.emit(hit_d, xp_v)
		"wallet_update":
			banked_cash = int(msg.get("banked_cash", banked_cash))
			carried_cash = int(msg.get("carried_cash", carried_cash))
			GameEventBus.wallet_updated.emit(
				banked_cash,
				carried_cash,
				int(msg.get("delta_banked", 0)),
				int(msg.get("delta_carried", 0)),
				String(msg.get("reason", ""))
			)
		"loot_drop":
			GameEventBus.loot_dropped.emit(
				String(msg.get("item_id", "")),
				String(msg.get("display_name", "")),
				int(msg.get("quantity", 1)),
				int(msg.get("cash_awarded", 0)),
				bool(msg.get("bag_full", false))
			)
			fetch_items()
			fetch_wallet()
		"death_summary":
			if player_card.get("progression") is Dictionary and player_card["progression"].get("stats") is Dictionary:
				var dstats: Dictionary = player_card["progression"]["stats"]
				dstats["deaths"] = int(dstats.get("deaths", 0)) + 1
			GameEventBus.death_summary_received.emit(
				String(msg.get("mode", "")),
				int(msg.get("carried_cash_lost", 0)),
				int(msg.get("repair_fee", 0)),
				msg.get("bag_items_lost", []),
				int(msg.get("durability_lost", 0))
			)
			fetch_me()
			fetch_items()
			fetch_wallet()
		"crate_claimed":
			GameEventBus.crate_claimed.emit(
				int(msg.get("crate_id", 0)),
				int(msg.get("cash_awarded", 0)),
				msg.get("item_id", null),
				int(msg.get("quantity", 0))
			)
			fetch_items()
			fetch_wallet()
		"chat_broadcast":
			GameEventBus.chat_received.emit(
				String(msg.get("sender_name", "unknown")),
				msg.get("primary_tag", null),
				msg.get("staff_tag", null),
				String(msg.get("message", "")),
			)
		"announcement":
			GameEventBus.announcement_received.emit(String(msg.get("actor", "SYSTEM")), String(msg.get("message", "")))
		"hive_alert":
			GameEventBus.hive_alert_received.emit(int(msg.get("wave", 0)), msg.get("event", null), msg.get("warnings", []))
		"command_result":
			GameEventBus.command_result_received.emit(msg)
		"autocomplete_suggestions":
			GameEventBus.autocomplete_received.emit(msg.get("suggestions", []))
		"transfer_ticket":
			var target_id: String = String(msg.get("to_server_id", ""))
			var endpoint: String = String(msg.get("endpoint", "")).strip_edges()
			var ticket: String = String(msg.get("ticket", ""))
			GameEventBus.transfer_ticket_received.emit(target_id, endpoint, ticket)
			if target_id == current_server_id:
				GameEventBus.announcement_received.emit("SECTOR", "Already connected to %s." % target_id)
			elif not AppConfig.is_ws_transfer_endpoint(endpoint):
				GameEventBus.server_error_received.emit("Transfer aborted: shard `%s` advertised non-WebSocket endpoint `%s`. Set AEGIS_PUBLIC_ENDPOINT on that server." % [target_id, endpoint])
			elif ticket != "":
				# Keep both HTTP REST base URL and WS endpoint in sync on shard handoff.
				# ZServer-Engine validates the existing signed session token on WS authenticate.
				AppConfig.server_http_url = AppConfig.derive_http_url(endpoint)
				AppConfig.server_ws_url = AppConfig.derive_ws_url(AppConfig.server_http_url)
				connect_ws(AppConfig.server_ws_url)
		"kicked":
			_manual_disconnect = true
			var reason: String = String(msg.get("reason", "Removed by server"))
			disconnect_ws(true)
			GameEventBus.kicked.emit(reason)
		"error":
			var err_msg: String = String(msg.get("message", "Server error"))
			GameEventBus.server_error_received.emit(err_msg)
			if state == ConnState.CONNECTING or state == ConnState.AUTHENTICATING:
				_manual_disconnect = true
				disconnect_ws(true)
				GameEventBus.auth_failed.emit(err_msg)
		"pong":
			var sent_ms: int = int(msg.get("ts_ms", Time.get_ticks_msec()))
			last_rtt_ms = maxi(0, Time.get_ticks_msec() - sent_ms)
			GameEventBus.rtt_updated.emit(last_rtt_ms)

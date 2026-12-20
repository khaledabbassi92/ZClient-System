extends Node
## Native Godot 4.3 WebSocket + HTTP client wired to khaledabbassi92/ZServer-Engine.
## Implements exact PROTOCOL_VERSION = 1 JSON messages with zero extra framing overhead.

enum ConnState { DISCONNECTED, CONNECTING, AUTHENTICATING, CONNECTED, RECONNECTING }

var state: ConnState = ConnState.DISCONNECTED
var token: String = ""
var player_card: Dictionary = {}
var account_id: String = ""
var username: String = ""
var current_server_id: String = ""
var tick_rate_hz: int = 20
var last_rtt_ms: int = 0

var _socket: WebSocketPeer = WebSocketPeer.new()
var _crypto: Crypto = Crypto.new()
var _seq: int = 0
var _ping_timer: float = 0.0
var _reconnect_timer: float = 0.0
var _reconnect_attempts: int = 0
var _manual_disconnect: bool = false
var _http_health: HTTPRequest
var _http_servers: HTTPRequest
var _http_auth: HTTPRequest

func _ready() -> void:
	_http_health = _make_http("HttpHealth", _on_health_done)
	_http_servers = _make_http("HttpServers", _on_servers_done)
	_http_auth = _make_http("HttpAuth", _on_auth_http_done)
	set_process(true)

func _make_http(node_name: String, cb: Callable) -> HTTPRequest:
	var req := HTTPRequest.new()
	req.name = node_name
	req.timeout = 8.0
	add_child(req)
	req.request_completed.connect(cb)
	return req

# --- HTTP Discovery & Auth ---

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
		GameEventBus.servers_listed.emit([])
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Array:
		GameEventBus.servers_listed.emit(parsed)
	elif parsed is Dictionary and parsed.has("servers"):
		GameEventBus.servers_listed.emit(parsed["servers"])
	else:
		GameEventBus.servers_listed.emit([])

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
		connect_ws()
	else:
		GameEventBus.auth_failed.emit("Unexpected auth response payload")

# --- WebSocket Transport ---

func connect_ws(override_url: String = "") -> void:
	_manual_disconnect = false
	if override_url != "":
		AppConfig.server_ws_url = override_url
	if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN or _socket.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_socket.close(1000, "reconnect")
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = 1024 * 512
	_socket.outbound_buffer_size = 1024 * 256
	_set_state(ConnState.CONNECTING, AppConfig.server_ws_url)
	var err := _socket.connect_to_url(AppConfig.server_ws_url)
	if err != OK:
		_schedule_reconnect("WS connect error %d" % err)

func disconnect_ws() -> void:
	_manual_disconnect = true
	_reconnect_timer = 0.0
	_reconnect_attempts = 0
	if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN or _socket.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_socket.close(1000, "client_disconnect")
	_set_state(ConnState.DISCONNECTED, "Disconnected")

func is_ready_for_gameplay() -> bool:
	return state == ConnState.CONNECTED and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN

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
		# Lightweight RTT ping every 2.5 seconds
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
	var dir: Vector3 = aim_dir.normalized() if aim_dir.length_squared() > 0.0001 else Vector3.FORWARD
	_send_json({
		"type": "move_intent",
		"pos": {"x": pos.x, "y": pos.y, "z": pos.z},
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

func send_chat(message: String) -> void:
	var trimmed: String = message.strip_edges()
	if trimmed.is_empty():
		return
	if trimmed.begins_with("/"):
		send_command(trimmed)
		return
	_send_json({"type": "chat", "message": trimmed})

func send_command(raw: String) -> void:
	var trimmed: String = raw.strip_edges()
	if trimmed.is_empty():
		return
	if not trimmed.begins_with("/"):
		trimmed = "/" + trimmed
	_send_json({"type": "command", "raw": trimmed})

func request_autocomplete(prefix: String) -> void:
	_send_json({"type": "autocomplete", "prefix": prefix})

func request_transfer(target_server_id: String) -> void:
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
			player_card = msg.get("card", player_card)
			account_id = String(player_card.get("account_id", account_id))
			username = String(player_card.get("username", username))
			current_server_id = String(msg.get("server_id", ""))
			tick_rate_hz = int(msg.get("tick_rate_hz", 20))
			_set_state(ConnState.CONNECTED, "Linked to %s (%d Hz)" % [current_server_id, tick_rate_hz])
			GameEventBus.auth_succeeded.emit(player_card, current_server_id, tick_rate_hz, bool(msg.get("resumed_session", false)))
		"world_snapshot":
			GameEventBus.world_snapshot_received.emit(msg)
		"combat_result":
			GameEventBus.combat_result_received.emit(msg.get("hit", {}), msg.get("xp", null))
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
			if endpoint == "" or endpoint.begins_with("0.0.0.0") or endpoint.begins_with("[::]") or endpoint.begins_with("::"):
				GameEventBus.server_error_received.emit("Transfer aborted: shard `%s` advertised unreachable endpoint `%s`." % [target_id, endpoint])
			elif ticket != "":
				connect_ws(AppConfig.derive_ws_url(endpoint))
		"kicked":
			_manual_disconnect = true
			var reason: String = String(msg.get("reason", "Removed by server"))
			disconnect_ws()
			GameEventBus.kicked.emit(reason)
		"error":
			var err_msg: String = String(msg.get("message", "Server error"))
			GameEventBus.server_error_received.emit(err_msg)
			if state == ConnState.CONNECTING or state == ConnState.AUTHENTICATING:
				_manual_disconnect = true
				disconnect_ws()
				GameEventBus.auth_failed.emit(err_msg)
		"pong":
			var sent_ms: int = int(msg.get("ts_ms", Time.get_ticks_msec()))
			last_rtt_ms = maxi(0, Time.get_ticks_msec() - sent_ms)
			GameEventBus.rtt_updated.emit(last_rtt_ms)

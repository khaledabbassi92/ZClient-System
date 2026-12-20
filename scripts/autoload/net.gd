extends Node
## Network service: HTTP helper + the game WebSocket.
##
## Design goals
##  * Never exceed the server's per-account message limit: every outbound message goes through
##    a token bucket. High-priority messages (shots, chat, commands) queue briefly when tokens
##    run out; low-priority ones (movement) are simply dropped, because the next one replaces them.
##  * Survive disconnects: exponential backoff + jitter, automatic re-authentication.
##  * Measure RTT/jitter continuously (ping) for the debug overlay and the reconciler.
##  * Optional artificial latency (Cfg.netsim_*) so sync can be tested under bad networks.
##  * Zero polling timers: everything is driven from one `_process`.

enum State { OFFLINE, CONNECTING, AUTHENTICATING, ONLINE, RECONNECTING, FAILED }

var state: int = State.OFFLINE
var rtt_ms: float = 0.0
var jitter_ms: float = 0.0
var stats := {
	"msgs_in": 0, "msgs_out": 0, "bytes_in": 0, "bytes_out": 0,
	"dropped_low": 0, "queued_high": 0, "dropped_high": 0, "reconnects": 0, "snapshots": 0,
}

var _ws: WebSocketPeer = WebSocketPeer.new()
var _token: String = ""
var _handlers: Dictionary = {}          # type -> Array[Callable]
var _budget: SendBudget = SendBudget.new()
var _high_queue: Array[String] = []
var _seq: int = 0
var _auth_sent: bool = false
var _was_open: bool = false
var _connect_started_ms: int = 0
var _reconnect_at_ms: int = 0
var _attempt: int = 0
var _want_online: bool = false
var _next_ping_ms: int = 0
var _tick_rate_hz: int = 20
var _in_delay: Array = []               # netsim: [{due, text}]
var _out_delay: Array = []

func _ready() -> void:
	set_process(true)
	_budget = SendBudget.new(Cfg.send_rate, Cfg.send_burst)

# ---------------------------------------------------------------------------------------------
# HTTP
# ---------------------------------------------------------------------------------------------
func http(method: int, path: String, body: Variant = null, token: String = "") -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 8.0
	add_child(req)
	var headers := PackedStringArray(["Accept: application/json"])
	var payload := ""
	if body != null:
		headers.append("Content-Type: application/json")
		payload = JSON.stringify(body)
	if token != "":
		headers.append("Authorization: Bearer " + token)
	var err := req.request(Cfg.http_base() + path, headers, method, payload)
	if err != OK:
		req.queue_free()
		return {"ok": false, "status": 0, "data": null, "error": "cannot start request (%s)" % error_string(err)}
	var res: Array = await req.request_completed
	req.queue_free()
	var result_code: int = res[0]
	var status: int = res[1]
	var raw: PackedByteArray = res[3]
	if result_code != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "status": 0, "data": null, "error": _http_result_text(result_code)}
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8()) if raw.size() > 0 else null
	var ok := status >= 200 and status < 300
	var msg := ""
	if not ok:
		msg = str(parsed.get("error", "HTTP %d" % status)) if typeof(parsed) == TYPE_DICTIONARY else "HTTP %d" % status
	return {"ok": ok, "status": status, "data": parsed, "error": msg}

func _http_result_text(code: int) -> String:
	match code:
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR:
			return "cannot reach server at %s" % Cfg.host
		HTTPRequest.RESULT_TIMEOUT:
			return "server did not answer in time"
		_:
			return "network error (%d)" % code

# ---------------------------------------------------------------------------------------------
# Game socket lifecycle
# ---------------------------------------------------------------------------------------------
func connect_game(token: String) -> void:
	_token = token
	_want_online = true
	_attempt = 0
	_open_socket()

func disconnect_game() -> void:
	_want_online = false
	_high_queue.clear()
	_in_delay.clear()
	_out_delay.clear()
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.close(1000, "client leaving")
	_ws = WebSocketPeer.new()
	_was_open = false
	_set_state(State.OFFLINE)

func is_online() -> bool:
	return state == State.ONLINE

func tick_rate() -> int:
	return _tick_rate_hz

func _open_socket() -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	_ws.max_queued_packets = 4096
	_auth_sent = false
	_was_open = false
	_connect_started_ms = Time.get_ticks_msec()
	var err := _ws.connect_to_url(Cfg.ws_url())
	if err != OK:
		_schedule_reconnect("cannot start connection")
		return
	_set_state(State.CONNECTING if _attempt == 0 else State.RECONNECTING)

func _set_state(s: int) -> void:
	if s == state:
		return
	state = s
	Bus.net_state_changed.emit(s)

func _schedule_reconnect(reason: String) -> void:
	if not _want_online:
		_set_state(State.OFFLINE)
		return
	_attempt += 1
	stats["reconnects"] += 1
	var backoff := minf(8000.0, 500.0 * pow(2.0, float(_attempt - 1)))
	backoff += randf() * 300.0
	_reconnect_at_ms = Time.get_ticks_msec() + int(backoff)
	_set_state(State.RECONNECTING)
	Bus.net_error.emit("connection lost (%s); retrying in %.1fs" % [reason, backoff / 1000.0])

# ---------------------------------------------------------------------------------------------
# Message handlers
# ---------------------------------------------------------------------------------------------
func on(msg_type: String, handler: Callable) -> void:
	if not _handlers.has(msg_type):
		_handlers[msg_type] = []
	if not (_handlers[msg_type] as Array).has(handler):
		(_handlers[msg_type] as Array).append(handler)

func off(msg_type: String, handler: Callable) -> void:
	if _handlers.has(msg_type):
		(_handlers[msg_type] as Array).erase(handler)

# ---------------------------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------------------------
func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if state == State.RECONNECTING and _want_online and _ws.get_ready_state() == WebSocketPeer.STATE_CLOSED \
			and now >= _reconnect_at_ms:
		_open_socket()
		return
	if _ws.get_ready_state() == WebSocketPeer.STATE_CLOSED and not _was_open and state != State.CONNECTING \
			and state != State.AUTHENTICATING:
		_flush_netsim(now)
		return

	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_CONNECTING:
			if now - _connect_started_ms > 10000:
				_ws.close()
				_schedule_reconnect("connect timeout")
		WebSocketPeer.STATE_OPEN:
			_was_open = true
			if not _auth_sent:
				_auth_sent = true
				_set_state(State.AUTHENTICATING)
				_raw_send(JSON.stringify({"type": "authenticate", "token": _token, "client_version": Cfg.CLIENT_VERSION}))
			_read_packets(now)
			_flush_out(now)
			_maybe_ping(now)
		WebSocketPeer.STATE_CLOSED:
			if _was_open or state == State.CONNECTING or state == State.AUTHENTICATING:
				_was_open = false
				if state == State.FAILED:
					return
				_schedule_reconnect("socket closed (%d)" % _ws.get_close_code())
	_flush_netsim(now)

func _read_packets(now: int) -> void:
	while _ws.get_available_packet_count() > 0:
		var pkt := _ws.get_packet()
		stats["bytes_in"] += pkt.size()
		var text := pkt.get_string_from_utf8()
		if Cfg.netsim_latency_ms > 0.0:
			var due := now + Cfg.netsim_latency_ms + randf() * Cfg.netsim_jitter_ms
			# keep order: never schedule earlier than the previous packet
			if not _in_delay.is_empty():
				due = maxf(due, _in_delay.back()["due"])
			_in_delay.append({"due": due, "text": text})
		else:
			_handle_text(text, now)

func _flush_netsim(now: int) -> void:
	while not _in_delay.is_empty() and _in_delay[0]["due"] <= now:
		_handle_text(_in_delay.pop_front()["text"], now)
	while not _out_delay.is_empty() and _out_delay[0]["due"] <= now:
		var t: String = _out_delay.pop_front()["text"]
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_ws.send_text(t)

func _handle_text(text: String, now: int) -> void:
	var msg: Variant = JSON.parse_string(text)
	if typeof(msg) != TYPE_DICTIONARY:
		return
	stats["msgs_in"] += 1
	var t: String = msg.get("type", "")
	match t:
		"authenticated":
			_tick_rate_hz = int(msg.get("tick_rate_hz", 20))
			_attempt = 0
			_set_state(State.ONLINE)
			_next_ping_ms = now
			Session.apply_card(msg.get("card", {}))
			Bus.authenticated.emit(msg)
		"pong":
			var sample := float(now - int(msg.get("ts_ms", now)))
			if rtt_ms <= 0.0:
				rtt_ms = sample
			else:
				var dev := absf(sample - rtt_ms)
				jitter_ms += (dev - jitter_ms) * 0.15
				rtt_ms += (sample - rtt_ms) * 0.2
			Bus.rtt_updated.emit(rtt_ms, jitter_ms)
		"error":
			if state == State.AUTHENTICATING:
				# the server closes right after: do not retry with a token it refused
				_want_online = false
				_set_state(State.FAILED)
				Bus.net_error.emit("login to game server refused: %s" % str(msg.get("message", "")))
			else:
				Bus.system_line.emit("error", str(msg.get("message", "server error")))
		"kicked":
			_want_online = false
			Bus.kicked.emit(str(msg.get("reason", "removed by the server")))
		"world_snapshot":
			stats["snapshots"] += 1
		"transfer_ticket":
			Bus.transfer_ticket.emit(str(msg.get("to_server_id", "")), str(msg.get("endpoint", "")), str(msg.get("ticket", "")))
	var hs: Array = _handlers.get(t, [])
	for h in hs:
		h.call(msg)

# ---------------------------------------------------------------------------------------------
# Outbound
# ---------------------------------------------------------------------------------------------
func _raw_send(text: String) -> void:
	stats["msgs_out"] += 1
	stats["bytes_out"] += text.length()
	if Cfg.netsim_latency_ms > 0.0 and state == State.ONLINE:
		_out_delay.append({"due": Time.get_ticks_msec() + Cfg.netsim_latency_ms + randf() * Cfg.netsim_jitter_ms, "text": text})
	else:
		_ws.send_text(text)

func _send(msg: Dictionary, high: bool) -> bool:
	if state != State.ONLINE:
		return false
	var text := JSON.stringify(msg)
	var now := Time.get_ticks_msec()
	if _high_queue.is_empty() and _budget.try_take(now):
		_raw_send(text)
		return true
	if high:
		if _high_queue.size() >= 24:
			_high_queue.pop_front()
			stats["dropped_high"] += 1
		_high_queue.append(text)
		stats["queued_high"] += 1
		return true
	stats["dropped_low"] += 1
	return false

func _flush_out(now: int) -> void:
	while not _high_queue.is_empty() and _budget.try_take(now):
		_raw_send(_high_queue.pop_front())

func _maybe_ping(now: int) -> void:
	if state == State.ONLINE and now >= _next_ping_ms:
		_next_ping_ms = now + int(Cfg.ping_interval_s * 1000.0)
		_send({"type": "ping", "ts_ms": now}, false)

static func _v3(v: Vector3) -> Dictionary:
	return {"x": v.x, "y": v.y, "z": v.z}

func send_move(pos: Vector3, aim: Vector3) -> bool:
	_seq += 1
	return _send({"type": "move_intent", "pos": _v3(pos), "aim_dir": _v3(aim), "seq": _seq}, false)

func send_fire(weapon_id: String, aim: Vector3, target_id: int, claim_headshot: bool) -> bool:
	_seq += 1
	var nonce := "%d-%d-%d" % [Time.get_ticks_usec(), randi(), _seq]
	return _send({"type": "fire_intent", "weapon_id": weapon_id, "aim_dir": _v3(aim),
			"target_entity_id": target_id, "claim_headshot": claim_headshot,
			"seq": _seq, "nonce": nonce}, true)

func send_chat(text: String) -> bool:
	return _send({"type": "chat", "message": text}, true)

func send_command(raw: String) -> bool:
	return _send({"type": "command", "raw": raw}, true)

func send_autocomplete(prefix: String) -> bool:
	return _send({"type": "autocomplete", "prefix": prefix}, false)

func request_transfer(server_id: String) -> bool:
	return _send({"type": "request_transfer", "target_server_id": server_id}, true)

func budget_available() -> float:
	return _budget.available(Time.get_ticks_msec())

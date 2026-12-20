class_name Reconciler
extends RefCounted
## Detects when the server's idea of our position has diverged from ours and resyncs.
##
## Why this exists: movement is client-side predicted and the client sends *positions*. The
## server ignores any position more than 12 units from where it believes we are, with no error
## message. Without detection, a client that gets ahead (lag spike, dropped packet, respawn)
## would be silently stuck forever. We compare the server's reported position with where *we
## were* one round trip ago (history ring), not where we are now, so normal latency is not
## mistaken for divergence.

enum Action { NONE, SMOOTH, HARD }

var soft_dist: float = 3.0
var hard_dist: float = 9.0
var strikes_needed: int = 4

var corrected_pos: Vector3 = Vector3.ZERO
var corrections: int = 0
var last_error: float = 0.0

var _t: PackedFloat64Array = PackedFloat64Array()
var _p: PackedVector3Array = PackedVector3Array()
var _head: int = 0
var _count: int = 0
var _cap: int = 64
var _strikes: int = 0
var _hard_strikes: int = 0

func _init() -> void:
	_t.resize(_cap)
	_p.resize(_cap)

func record(t_ms: float, pos: Vector3) -> void:
	_t[_head] = t_ms
	_p[_head] = pos
	_head = (_head + 1) % _cap
	_count = mini(_count + 1, _cap)

func clear_history() -> void:
	_count = 0
	_head = 0

func pos_at(t_ms: float, fallback: Vector3) -> Vector3:
	## Where were we at `t_ms`? Linear interpolation over a tiny ring, so a scan is fine.
	if _count == 0:
		return fallback
	var oldest := (_head - _count + _cap) % _cap
	var newest := (_head - 1 + _cap) % _cap
	if t_ms >= _t[newest]:
		return _p[newest]
	if t_ms <= _t[oldest]:
		return _p[oldest]
	for k in range(_count - 1):
		var i0 := (oldest + k) % _cap
		var i1 := (oldest + k + 1) % _cap
		if _t[i0] <= t_ms and t_ms <= _t[i1]:
			var span := maxf(0.001, _t[i1] - _t[i0])
			return _p[i0].lerp(_p[i1], (t_ms - _t[i0]) / span)
	return _p[newest]

func evaluate(server_pos: Vector3, now_ms: float, rtt_ms: float, local_pos: Vector3, server_alive: bool) -> int:
	if not server_alive:
		_strikes = 0
		_hard_strikes = 0
		return Action.NONE
	var was_here := pos_at(now_ms - rtt_ms - 25.0, local_pos)
	var err := server_pos.distance_to(was_here)
	last_error = err
	var gap_now := server_pos.distance_to(local_pos)

	if gap_now > hard_dist:
		_hard_strikes += 1
		if _hard_strikes >= 2:
			return _correct(server_pos, Action.HARD)
		return Action.NONE
	_hard_strikes = 0

	if err > soft_dist:
		_strikes += 1
		if _strikes >= strikes_needed:
			return _correct(server_pos, Action.SMOOTH)
	else:
		_strikes = maxi(0, _strikes - 1)
	return Action.NONE

func _correct(server_pos: Vector3, kind: int) -> int:
	corrected_pos = server_pos
	corrections += 1
	_strikes = 0
	_hard_strikes = 0
	clear_history()
	return kind

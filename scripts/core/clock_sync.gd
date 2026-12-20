class_name ClockSync
extends RefCounted
## Maps the server's tick clock onto the local clock and sizes the interpolation delay.
##
## offset = local_time - server_time. Each snapshot gives a sample that includes the one-way
## network delay; the *minimum* over a sliding window is the best estimate (least delayed
## packet), and because rendering uses the same offset, the constant part cancels out.
## The interpolation delay adapts to measured arrival jitter: calm network = low latency,
## bad network = a deeper buffer so motion stays smooth.

var tick_ms: float = 50.0
var offset_ms: float = 0.0
var jitter_ms: float = 0.0
var delay_ms: float = 100.0
var manual_extra_ms: float = 0.0

var _window: PackedFloat64Array = PackedFloat64Array()
var _window_len: int = 60
var _inited: bool = false
var _last_recv_ms: float = -1.0

func reset(p_tick_ms: float) -> void:
	tick_ms = p_tick_ms
	_window = PackedFloat64Array()
	_inited = false
	_last_recv_ms = -1.0
	jitter_ms = 0.0
	delay_ms = tick_ms * 2.0

func on_snapshot(server_ms: float, local_ms: float) -> void:
	var sample := local_ms - server_ms
	_window.append(sample)
	if _window.size() > _window_len:
		_window.remove_at(0)
	var m := _window[0]
	for v in _window:
		if v < m:
			m = v
	if not _inited:
		offset_ms = m
		_inited = true
	else:
		offset_ms += (m - offset_ms) * 0.1
	if _last_recv_ms >= 0.0:
		var dev := absf((local_ms - _last_recv_ms) - tick_ms)
		jitter_ms += (dev - jitter_ms) * 0.1
	_last_recv_ms = local_ms
	var target := clampf(tick_ms * 2.0 + jitter_ms * 2.0, tick_ms * 2.0, tick_ms * 6.0) + manual_extra_ms
	delay_ms += (target - delay_ms) * 0.05

func render_time(local_now_ms: float) -> float:
	return local_now_ms - offset_ms - delay_ms

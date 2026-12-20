class_name SnapshotBuffer
extends RefCounted
## Ordered ring of recent snapshots + allocation-free bracketing for interpolation.
## Per frame the caller asks `update_bracket(render_time)`, then reads `a`, `b`, `alpha`.

var snaps: Array[Snap] = []
var max_len: int = 48
var max_extrapolate_ms: float = 120.0

# results of update_bracket (members, so no per-frame allocation)
var a: Snap = null
var b: Snap = null
var alpha: float = 0.0
var extrapolating: bool = false

func size() -> int:
	return snaps.size()

func newest() -> Snap:
	return snaps.back() if not snaps.is_empty() else null

func push(s: Snap) -> bool:
	## Rejects duplicates and out-of-order snapshots (they would make time run backwards).
	if not snaps.is_empty() and s.tick <= snaps.back().tick:
		return false
	snaps.append(s)
	if snaps.size() > max_len:
		snaps.pop_front()
	return true

func clear() -> void:
	snaps.clear()
	a = null
	b = null

func update_bracket(render_ms: float) -> void:
	extrapolating = false
	var n := snaps.size()
	if n == 0:
		a = null
		b = null
		alpha = 0.0
		return
	if n == 1 or render_ms <= snaps[0].t_ms:
		a = snaps[0]
		b = snaps[0]
		alpha = 0.0
		return
	var j := n - 1
	while j >= 0 and snaps[j].t_ms > render_ms:
		j -= 1
	if j < 0:
		a = snaps[0]
		b = snaps[0]
		alpha = 0.0
	elif j == n - 1:
		# Render time is past the newest snapshot (packet delay): extrapolate briefly, then hold.
		a = snaps[n - 2]
		b = snaps[n - 1]
		var span := maxf(1.0, b.t_ms - a.t_ms)
		alpha = minf((render_ms - a.t_ms) / span, 1.0 + max_extrapolate_ms / span)
		extrapolating = true
	else:
		a = snaps[j]
		b = snaps[j + 1]
		alpha = (render_ms - a.t_ms) / maxf(1.0, b.t_ms - a.t_ms)

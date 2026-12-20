class_name SendBudget
extends RefCounted
## Token bucket mirroring the server's per-account message limit, so the client never gets
## throttled (or silently dropped) by exceeding it. Tokens refill continuously.

var rate: float
var burst: float
var tokens: float
var _last_ms: int = -1

func _init(p_rate: float = 26.0, p_burst: float = 30.0) -> void:
	rate = p_rate
	burst = p_burst
	tokens = p_burst

func _refill(now_ms: int) -> void:
	if _last_ms >= 0:
		tokens = minf(burst, tokens + float(now_ms - _last_ms) * 0.001 * rate)
	_last_ms = now_ms

func try_take(now_ms: int, cost: float = 1.0) -> bool:
	_refill(now_ms)
	if tokens >= cost:
		tokens -= cost
		return true
	return false

func available(now_ms: int) -> float:
	_refill(now_ms)
	return tokens

class_name TargetPicker
extends RefCounted
## Chooses which zombie a shot is aimed at. Reused by the real player and by test bots.
##
## The server validates (range, aim cone) against *its current* zombie positions, but the player
## sees zombies ~100 ms in the past (interpolation). So we pick using what the player SEES
## (the crosshair must be on the zombie), then aim the shot at the zombie's NEWEST known
## position, which is what the server will check.

const MARGIN := 0.5

static func flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length_squared() > 1e-8 else Vector3.FORWARD

## Returns {} when nothing is in the sights, else {id, aim, headshot, dist}.
static func pick(my_pos: Vector3, aim_dir: Vector3, zombies_latest: Dictionary, view_pos_of: Callable,
		weapon_range: float, min_view_dot: float = 0.93, head_dot: float = 0.985) -> Dictionary:
	var aim := flat(aim_dir)
	var best_id := -1
	var best_score := -INF
	var best_dot := 0.0
	var best_dist := 0.0
	var best_aim := Vector3.FORWARD
	for id in zombies_latest:
		var z: EntState = zombies_latest[id]
		if not z.alive:
			continue
		var d_latest := my_pos.distance_to(z.pos)
		if d_latest > weapon_range - MARGIN:
			continue
		var view_pos: Vector3 = view_pos_of.call(id) if view_pos_of.is_valid() else z.pos
		var to_view := view_pos - my_pos
		to_view.y = 0.0
		if to_view.length_squared() < 0.0001:
			# standing on top of it: any direction counts
			best_id = id
			best_dot = 1.0
			best_dist = d_latest
			best_aim = aim
			break
		var dot := aim.dot(to_view.normalized())
		if dot < min_view_dot:
			continue
		var score := dot - d_latest * 0.002
		if score > best_score:
			best_score = score
			best_id = id
			best_dot = dot
			best_dist = d_latest
			best_aim = flat(z.pos - my_pos)
	if best_id < 0:
		return {}
	return {"id": best_id, "aim": best_aim, "headshot": best_dot >= head_dot, "dist": best_dist}

extends Node
## Zero-overhead entity pool & drift-snap synchronizer for ZServer-Engine 20 Hz ticks.
## Syncs local player, remote operators, infected entities, and live supply crates.

const REMOTE_PLAYER_SCENE: PackedScene = preload("res://scenes/entities/remote_player.tscn")
const ZOMBIE_SCENE: PackedScene = preload("res://scenes/entities/zombie_entity.tscn")

var entities_root: Node3D = null
var local_player: CharacterBody3D = null

var _remote_players: Dictionary = {} # account_id -> RemotePlayer
var _zombies: Dictionary = {}        # entity_id (int) -> ZombieEntity
var _crates: Dictionary = {}         # crate_id (int) -> SupplyCrateEntity
var _last_local_hp: float = 100.0
var _latest_phase: String = "lobby"
var _latest_snapshot: Dictionary = {}
var _nearest_crate: Dictionary = {}
var _last_extract_key: String = ""

func _ready() -> void:
	GameEventBus.world_snapshot_received.connect(_on_world_snapshot)
	GameEventBus.combat_result_received.connect(_on_combat_result)

func register_world(root: Node3D, player: CharacterBody3D) -> void:
	entities_root = root
	local_player = player
	clear_entities()

func clear_entities() -> void:
	for p in _remote_players.values():
		if is_instance_valid(p):
			p.queue_free()
	for z in _zombies.values():
		if is_instance_valid(z):
			z.queue_free()
	for c in _crates.values():
		if is_instance_valid(c):
			c.queue_free()
	_remote_players.clear()
	_zombies.clear()
	_crates.clear()
	_last_local_hp = 100.0
	_latest_phase = "lobby"
	_latest_snapshot = {}
	_nearest_crate = {}
	_last_extract_key = ""
	GameEventBus.nearest_crate_changed.emit({})
	GameEventBus.extract_zone_updated.emit(Vector3.ZERO, 8.0, false)

func get_latest_snapshot() -> Dictionary:
	return _latest_snapshot

func get_nearest_crate() -> Dictionary:
	return _nearest_crate

func claim_nearest_crate() -> bool:
	if _nearest_crate.is_empty():
		return false
	var cid: int = int(_nearest_crate.get("crate_id", -1))
	if cid < 0:
		return false
	ZServerClient.claim_crate(cid)
	return true

func _on_world_snapshot(snap: Dictionary) -> void:
	if entities_root == null:
		return
	_latest_snapshot = snap
	_latest_phase = String(snap.get("phase", "lobby")).to_lower()

	var players: Array = snap.get("players", [])
	var seen_players: Dictionary = {}
	var hp_ratio: float = 1.0

	for p_var in players:
		if not (p_var is Dictionary):
			continue
		var p: Dictionary = p_var
		var pid: String = String(p.get("account_id", ""))
		if pid == "":
			continue
		seen_players[pid] = true

		if pid == ZServerClient.account_id:
			hp_ratio = _sync_local_player(p)
		else:
			_sync_remote_player(pid, p)

	var remove_pids: Array[String] = []
	for pid in _remote_players.keys():
		if not seen_players.has(pid):
			remove_pids.append(pid)
	for pid in remove_pids:
		var node: Node = _remote_players[pid]
		if is_instance_valid(node):
			node.queue_free()
		_remote_players.erase(pid)

	# Sync zombies in O(N) & track nearest threat for HorrorAudio
	var zombies: Array = snap.get("zombies", [])
	var seen_zombies: Dictionary = {}
	var nearest_dist: float = 999.0
	var local_pos: Vector3 = local_player.global_position if is_instance_valid(local_player) else Vector3.ZERO

	for z_var in zombies:
		if not (z_var is Dictionary):
			continue
		var z: Dictionary = z_var
		var zid: int = int(z.get("entity_id", -1))
		if zid < 0:
			continue
		seen_zombies[zid] = true
		var znode: Node3D = _sync_zombie(zid, z)
		if znode != null:
			var d: float = znode.global_position.distance_to(local_pos)
			if d < nearest_dist:
				nearest_dist = d

	var remove_zids: Array[int] = []
	for zid in _zombies.keys():
		if not seen_zombies.has(zid):
			remove_zids.append(zid)
	for zid in remove_zids:
		var znode: Node = _zombies[zid]
		if is_instance_valid(znode):
			znode.queue_free()
		_zombies.erase(zid)

	# Sync live supply crates using server-configured claim distance
	var crates_raw: Variant = snap.get("supply_crates", [])
	var seen_crates: Dictionary = {}
	var best_crate: Dictionary = {}
	var claim_range: float = maxf(1.0, float(ZServerClient.current_sector.get("supply_crate_claim_distance", 12.0)))
	var best_crate_dist: float = claim_range + 0.01
	if crates_raw is Array:
		for c_var in crates_raw:
			if not (c_var is Dictionary):
				continue
			var c: Dictionary = c_var
			var cid: int = int(c.get("crate_id", -1))
			if cid < 0:
				continue
			seen_crates[cid] = true
			var cnode: SupplyCrateEntity = _sync_crate(cid, c)
			var cdist: float = cnode.global_position.distance_to(local_pos)
			if cdist <= best_crate_dist:
				best_crate_dist = cdist
				best_crate = {
					"crate_id": cid,
					"tier": int(c.get("tier", 1)),
					"dist": cdist,
				}

	var remove_cids: Array[int] = []
	for cid in _crates.keys():
		if not seen_crates.has(cid):
			remove_cids.append(cid)
	for cid in remove_cids:
		var cnode: Node = _crates[cid]
		if is_instance_valid(cnode):
			cnode.queue_free()
		_crates.erase(cid)

	if int(best_crate.get("crate_id", -1)) != int(_nearest_crate.get("crate_id", -1)):
		_nearest_crate = best_crate
		GameEventBus.nearest_crate_changed.emit(_nearest_crate)
	elif not best_crate.is_empty():
		_nearest_crate = best_crate
		GameEventBus.nearest_crate_changed.emit(_nearest_crate)

	# Sync open-sector extraction zone visual marker
	var open_mode: bool = bool(snap.get("open_sector_mode", false))
	var safe_zone: bool = bool(snap.get("safe_zone", false))
	var ex_pos: Vector3 = _dict_to_vec3(snap.get("extract_zone", {}))
	var ex_rad: float = maxf(1.5, float(snap.get("extract_radius", 8.0)))
	var ex_active: bool = open_mode and not safe_zone
	var ex_key: String = "%s|%.1f|%.1f|%.1f" % [str(ex_active), ex_pos.x, ex_pos.z, ex_rad]
	if ex_key != _last_extract_key:
		_last_extract_key = ex_key
		GameEventBus.extract_zone_updated.emit(ex_pos, ex_rad, ex_active)

	GameEventBus.threat_proximity_changed.emit(nearest_dist, hp_ratio, _latest_phase)

func _sync_local_player(p: Dictionary) -> float:
	var hp: float = float(p.get("hp", 100.0))
	var max_hp: float = maxf(1.0, float(p.get("max_hp", 100.0)))
	if hp < _last_local_hp - 0.5:
		GameEventBus.local_player_damaged.emit(hp, max_hp, _last_local_hp - hp)
	_last_local_hp = hp

	if is_instance_valid(local_player):
		var server_pos := _dict_to_vec3(p.get("position", {}))
		var drift: float = local_player.global_position.distance_to(server_pos)
		if drift > AppConfig.drift_snap_threshold:
			local_player.global_position = server_pos
			local_player.velocity = Vector3.ZERO
			if local_player.has_method("notify_server_snap"):
				local_player.call("notify_server_snap", server_pos)
		if local_player.has_method("set_alive_state"):
			local_player.call("set_alive_state", bool(p.get("alive", true)))
		if local_player.has_method("set_move_speed_multiplier"):
			local_player.call("set_move_speed_multiplier", float(p.get("move_speed_multiplier", 1.0)))
		if p.has("equipped_weapon") and local_player.has_method("apply_server_weapon"):
			local_player.call("apply_server_weapon", String(p.get("equipped_weapon", "")))
	return clampf(hp / max_hp, 0.0, 1.0)

func _sync_remote_player(pid: String, p: Dictionary) -> void:
	var node: Node3D
	if _remote_players.has(pid) and is_instance_valid(_remote_players[pid]):
		node = _remote_players[pid]
	else:
		node = REMOTE_PLAYER_SCENE.instantiate()
		node.name = "Player_" + pid.substr(0, 8)
		entities_root.add_child(node)
		_remote_players[pid] = node
	if node.has_method("apply_snapshot"):
		node.call("apply_snapshot", p, AppConfig.remote_blend_factor)

func _sync_zombie(zid: int, z: Dictionary) -> Node3D:
	var node: Node3D
	if _zombies.has(zid) and is_instance_valid(_zombies[zid]):
		node = _zombies[zid]
	else:
		node = ZOMBIE_SCENE.instantiate()
		node.name = "Zombie_%d" % zid
		entities_root.add_child(node)
		_zombies[zid] = node
	if node.has_method("apply_snapshot"):
		node.call("apply_snapshot", z, AppConfig.remote_blend_factor)
	return node

func _sync_crate(cid: int, c: Dictionary) -> SupplyCrateEntity:
	var node: SupplyCrateEntity
	if _crates.has(cid) and is_instance_valid(_crates[cid]):
		node = _crates[cid]
	else:
		node = SupplyCrateEntity.new()
		node.name = "SupplyCrate_%d" % cid
		entities_root.add_child(node)
		_crates[cid] = node
	node.apply_snapshot(c)
	return node

func _on_combat_result(hit: Dictionary, _xp: Variant) -> void:
	var zid: int = int(hit.get("target_entity_id", -1))
	if _zombies.has(zid) and is_instance_valid(_zombies[zid]):
		var znode: Node = _zombies[zid]
		if znode.has_method("trigger_hit_feedback"):
			znode.call("trigger_hit_feedback", bool(hit.get("headshot", false)), bool(hit.get("killed", false)))

static func _dict_to_vec3(d: Variant) -> Vector3:
	if d is Dictionary:
		return Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
	return Vector3.ZERO

extends Node3D
## Pooled infected entity scaled & tinted per ZServer-Engine archetype.
## Hitbox Area3Ds explicitly disable input_ray_pickable and monitoring so
## nearby zombies can never intercept mouse events or cause picking stalls.

var entity_id: int = -1
var archetype_id: String = ""

static var _shared_head_mat: StandardMaterial3D = null
static var _shared_rally_mat: StandardMaterial3D = null
static var _shared_rally_mesh: TorusMesh = null
static var _archetype_cache: Dictionary = {}

var _visual_mount: Node3D
var _body_mesh: MeshInstance3D
var _head_mesh: MeshInstance3D
var _rally_ring: MeshInstance3D
var _hp_label: Label3D
var _body_mat: StandardMaterial3D
var _hitbox_body: Area3D
var _hitbox_head: Area3D
var _anim_bridge: AnimationBridge
var _initialized: bool = false
var _last_hp_int: int = -1
var _last_max_hp_int: int = -1

func _ready() -> void:
	_build_nodes()

func _build_nodes() -> void:
	_visual_mount = Node3D.new()
	_visual_mount.name = "VisualMount"
	add_child(_visual_mount)

	_body_mat = StandardMaterial3D.new()
	_body_mat.roughness = 0.78
	_body_mat.emission_enabled = true
	_body_mat.emission_energy_multiplier = 0.30

	_body_mesh = MeshInstance3D.new()
	_body_mesh.material_override = _body_mat
	_visual_mount.add_child(_body_mesh)

	if _shared_head_mat == null:
		_shared_head_mat = StandardMaterial3D.new()
		_shared_head_mat.albedo_color = Color(0.86, 0.80, 0.76)
		_shared_head_mat.emission_enabled = true
		_shared_head_mat.emission = Color(0.92, 0.16, 0.16)
		_shared_head_mat.emission_energy_multiplier = 0.65

	if _shared_rally_mesh == null:
		_shared_rally_mesh = TorusMesh.new()
		_shared_rally_mesh.inner_radius = 0.58
		_shared_rally_mesh.outer_radius = 0.72

	if _shared_rally_mat == null:
		_shared_rally_mat = StandardMaterial3D.new()
		_shared_rally_mat.albedo_color = Color(0.85, 0.14, 0.18)
		_shared_rally_mat.emission_enabled = true
		_shared_rally_mat.emission = Color(0.90, 0.16, 0.20)
		_shared_rally_mat.emission_energy_multiplier = 1.4

	_head_mesh = MeshInstance3D.new()
	_head_mesh.material_override = _shared_head_mat
	_visual_mount.add_child(_head_mesh)

	_rally_ring = MeshInstance3D.new()
	_rally_ring.mesh = _shared_rally_mesh
	_rally_ring.position = Vector3(0, 0.08, 0)
	_rally_ring.visible = false
	_rally_ring.material_override = _shared_rally_mat
	add_child(_rally_ring)

	# input_ray_pickable=false & monitoring=false keeps hit raycasts fast and mouse-safe
	_hitbox_body = Area3D.new()
	_hitbox_body.name = "HitboxBody"
	_hitbox_body.input_ray_pickable = false
	_hitbox_body.monitoring = false
	_hitbox_body.monitorable = true
	_hitbox_body.set_meta("hit_zone", "body")
	add_child(_hitbox_body)

	_hitbox_head = Area3D.new()
	_hitbox_head.name = "HitboxHead"
	_hitbox_head.input_ray_pickable = false
	_hitbox_head.monitoring = false
	_hitbox_head.monitorable = true
	_hitbox_head.set_meta("hit_zone", "head")
	add_child(_hitbox_head)

	_hp_label = Label3D.new()
	_hp_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hp_label.font_size = 24
	_hp_label.outline_size = 2
	_hp_label.pixel_size = 0.0045
	add_child(_hp_label)

	_anim_bridge = AnimationBridge.new()
	_anim_bridge.name = "AnimationBridge"
	add_child(_anim_bridge)
	_anim_bridge.setup(_visual_mount, _body_mat)

func _configure_archetype(aid: String) -> void:
	archetype_id = aid
	var spec: Dictionary = ZServerCatalog.get_archetype_visual(aid)
	var h: float = float(spec.get("height", 1.8))
	var r: float = float(spec.get("radius", 0.42))
	var col: Color = spec.get("color", Color(0.75, 0.18, 0.18))

	_body_mat.albedo_color = col.darkened(0.45)
	_body_mat.emission = col.darkened(0.15)
	_anim_bridge.setup(_visual_mount, _body_mat)

	var cached: Dictionary = _get_or_create_archetype_resources(aid, h, r)
	var body_h: float = float(cached["body_h"])
	var head_y: float = float(cached["head_y"])

	_body_mesh.mesh = cached["body_mesh"]
	_body_mesh.position = Vector3(0, body_h * 0.5, 0)

	_head_mesh.mesh = cached["head_mesh"]
	_head_mesh.position = Vector3(0, head_y, 0)

	_hp_label.position = Vector3(0, h + 0.34, 0)
	_rally_ring.scale = Vector3(r * 2.2, 1.0, r * 2.2)

	var bcol: CollisionShape3D
	if _hitbox_body.get_child_count() > 0 and _hitbox_body.get_child(0) is CollisionShape3D:
		bcol = _hitbox_body.get_child(0) as CollisionShape3D
	else:
		bcol = CollisionShape3D.new()
		_hitbox_body.add_child(bcol)
	bcol.shape = cached["body_shape"]
	bcol.position = Vector3(0, body_h * 0.5, 0)

	var hcol: CollisionShape3D
	if _hitbox_head.get_child_count() > 0 and _hitbox_head.get_child(0) is CollisionShape3D:
		hcol = _hitbox_head.get_child(0) as CollisionShape3D
	else:
		hcol = CollisionShape3D.new()
		_hitbox_head.add_child(hcol)
	hcol.shape = cached["head_shape"]
	hcol.position = _head_mesh.position

static func _get_or_create_archetype_resources(aid: String, h: float, r: float) -> Dictionary:
	if _archetype_cache.has(aid):
		return _archetype_cache[aid]
	var body_h: float = maxf(0.8, h * 0.78)
	var head_r: float = clampf(r * 0.56, 0.22, 0.42)
	var head_y: float = body_h + head_r * 0.72

	var cap := CapsuleMesh.new()
	cap.radius = r
	cap.height = body_h

	var sphere := SphereMesh.new()
	sphere.radius = head_r
	sphere.height = head_r * 2.0

	var bshape := CapsuleShape3D.new()
	bshape.radius = r * 1.05
	bshape.height = body_h

	var hshape := SphereShape3D.new()
	hshape.radius = head_r * 1.2

	var entry: Dictionary = {
		"body_h": body_h,
		"head_y": head_y,
		"body_mesh": cap,
		"head_mesh": sphere,
		"body_shape": bshape,
		"head_shape": hshape,
	}
	_archetype_cache[aid] = entry
	return entry

func apply_snapshot(z: Dictionary, blend_factor: float) -> void:
	entity_id = int(z.get("entity_id", -1))
	_hitbox_body.set_meta("entity_id", entity_id)
	_hitbox_head.set_meta("entity_id", entity_id)

	var aid: String = String(z.get("archetype_id", "DRONE"))
	if aid != archetype_id:
		_configure_archetype(aid)

	var pos_dict: Variant = z.get("position", {})
	if pos_dict is Dictionary:
		var target := Vector3(float(pos_dict.get("x", 0.0)), float(pos_dict.get("y", 0.0)), float(pos_dict.get("z", 0.0)))
		if not _initialized or blend_factor <= 0.001:
			global_position = target
			_initialized = true
		else:
			global_position = global_position.lerp(target, clampf(blend_factor, 0.0, 1.0))

	var hp: float = float(z.get("hp", 0.0))
	var max_hp: float = maxf(1.0, float(z.get("max_hp", 1.0)))
	var hp_i: int = int(ceil(hp))
	var max_i: int = int(round(max_hp))
	var rallied: bool = bool(z.get("rallied", false))

	_rally_ring.visible = rallied
	_anim_bridge.set_rallied(rallied)
	if hp_i != _last_hp_int or max_i != _last_max_hp_int:
		_last_hp_int = hp_i
		_last_max_hp_int = max_i
		_hp_label.text = "%d/%d" % [hp_i, max_i]
		_hp_label.modulate = Color(0.95, 0.24, 0.24) if hp < max_hp * 0.4 else Color(0.86, 0.84, 0.82)

func trigger_hit_feedback(headshot: bool, killed: bool) -> void:
	if killed:
		_anim_bridge.trigger_death()
	else:
		_anim_bridge.trigger_hit(headshot)

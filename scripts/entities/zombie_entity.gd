extends Node3D
## Pooled infected capsule scaled & tinted per ZServer-Engine archetype.
## Separate HitboxHead and HitboxBody Area3Ds enable accurate headshot raycasts
## before real 3D zombie meshes & animations are dropped into VisualMount.

var entity_id: int = -1
var archetype_id: String = ""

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

func _ready() -> void:
	_build_nodes()

func _build_nodes() -> void:
	_visual_mount = Node3D.new()
	_visual_mount.name = "VisualMount"
	add_child(_visual_mount)

	_body_mat = StandardMaterial3D.new()
	_body_mat.roughness = 0.72
	_body_mat.emission_enabled = true
	_body_mat.emission_energy_multiplier = 0.35

	_body_mesh = MeshInstance3D.new()
	_body_mesh.material_override = _body_mat
	_visual_mount.add_child(_body_mesh)

	_head_mesh = MeshInstance3D.new()
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.95, 0.88, 0.82)
	hmat.emission_enabled = true
	hmat.emission = Color(0.95, 0.25, 0.2)
	hmat.emission_energy_multiplier = 0.55
	_head_mesh.material_override = hmat
	_visual_mount.add_child(_head_mesh)

	# Synapse rally aura ring
	_rally_ring = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.58
	ring.outer_radius = 0.72
	_rally_ring.mesh = ring
	_rally_ring.position = Vector3(0, 0.08, 0)
	_rally_ring.visible = false
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.75, 0.28, 1.0)
	rmat.emission_enabled = true
	rmat.emission = Color(0.75, 0.28, 1.0)
	rmat.emission_energy_multiplier = 1.6
	_rally_ring.material_override = rmat
	add_child(_rally_ring)

	_hitbox_body = Area3D.new()
	_hitbox_body.name = "HitboxBody"
	_hitbox_body.set_meta("hit_zone", "body")
	add_child(_hitbox_body)

	_hitbox_head = Area3D.new()
	_hitbox_head.name = "HitboxHead"
	_hitbox_head.set_meta("hit_zone", "head")
	add_child(_hitbox_head)

	_hp_label = Label3D.new()
	_hp_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hp_label.font_size = 28
	_hp_label.outline_size = 6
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
	var col: Color = spec.get("color", Color(0.6, 0.8, 0.1))

	_body_mat.albedo_color = col.darkened(0.28)
	_body_mat.emission = col
	_anim_bridge.setup(_visual_mount, _body_mat)

	var body_h: float = maxf(0.8, h * 0.78)
	var cap := CapsuleMesh.new()
	cap.radius = r
	cap.height = body_h
	_body_mesh.mesh = cap
	_body_mesh.position = Vector3(0, body_h * 0.5, 0)

	var head_r: float = clampf(r * 0.56, 0.22, 0.42)
	var sphere := SphereMesh.new()
	sphere.radius = head_r
	sphere.height = head_r * 2.0
	_head_mesh.mesh = sphere
	_head_mesh.position = Vector3(0, body_h + head_r * 0.72, 0)

	_hp_label.position = Vector3(0, h + 0.35, 0)
	_rally_ring.scale = Vector3(r * 2.2, 1.0, r * 2.2)

	# Clear and rebuild body/head Area3D collision shapes
	for c in _hitbox_body.get_children():
		c.queue_free()
	var bcol := CollisionShape3D.new()
	var bshape := CapsuleShape3D.new()
	bshape.radius = r * 1.05
	bshape.height = body_h
	bcol.shape = bshape
	bcol.position = Vector3(0, body_h * 0.5, 0)
	_hitbox_body.add_child(bcol)

	for c in _hitbox_head.get_children():
		c.queue_free()
	var hcol := CollisionShape3D.new()
	var hshape := SphereShape3D.new()
	hshape.radius = head_r * 1.2
	hcol.shape = hshape
	hcol.position = _head_mesh.position
	_hitbox_head.add_child(hcol)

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
	var codename: String = String(z.get("codename", aid))
	var rallied: bool = bool(z.get("rallied", false))

	_rally_ring.visible = rallied
	_anim_bridge.set_rallied(rallied)
	_hp_label.text = "%s  %d/%d" % [codename, int(ceil(hp)), int(round(max_hp))]
	_hp_label.modulate = Color(1.0, 0.45, 0.45) if hp < max_hp * 0.4 else Color(0.92, 0.94, 0.96)

func trigger_hit_feedback(headshot: bool, killed: bool) -> void:
	if killed:
		_anim_bridge.trigger_death()
	else:
		_anim_bridge.trigger_hit(headshot)

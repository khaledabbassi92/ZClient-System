class_name Avatar
extends Node3D
## Visual stand-in for one entity (player or zombie), driven entirely by `update_view`.
##
## MODELS AND ANIMATIONS LATER: nothing outside this class knows the body is a capsule.
## Call `attach_model(packed_scene)` and the capsule is replaced. If the model contains an
## AnimationPlayer with clips named idle / walk / run / attack / hit / death, they are played
## automatically from the same state machine the capsule uses. No sync code changes.

signal anim_state_changed(state: StringName)

enum Kind { PLAYER, ZOMBIE }

var kind: int = Kind.ZOMBIE
var entity_key: String = ""     # players
var entity_id: int = 0          # zombies
var display_name: String = ""
var role: String = ""
var last_seen_t: float = 0.0
var dying: bool = false
var is_local: bool = false

var _body: Node3D               # parent of the visual (capsule or imported model)
var _mesh: MeshInstance3D
var _model: Node3D = null
var _anim_player: AnimationPlayer = null
var _label: Label3D = null
var _hpbar: MeshInstance3D = null
var _anim_state: StringName = &"idle"
var _prev_pos: Vector3 = Vector3.ZERO
var _have_prev: bool = false
var _bob: float = 0.0
var _speed: float = 0.0
var _flash_t: float = 0.0
var _yaw: float = 0.0
var _base_mat: Material = null
var _scale_k: float = 1.0
var _s1: Vector3 = Vector3.ZERO
var _s2: Vector3 = Vector3.ZERO
var _smooth_ready: bool = false

static var _capsule: CapsuleMesh = null
static var _eye: SphereMesh = null
static var _bar_mesh: QuadMesh = null
static var _mats: Dictionary = {}
static var _flash_mat: StandardMaterial3D = null
static var _eye_mat: StandardMaterial3D = null
static var _bar_mat: StandardMaterial3D = null

static func _ensure_shared() -> void:
	if _capsule != null:
		return
	_capsule = CapsuleMesh.new()
	_capsule.radius = 0.4
	_capsule.height = 1.8
	_capsule.radial_segments = 12     # low poly: plenty for a capsule, cheaper for many zombies
	_capsule.rings = 4
	_eye = SphereMesh.new()
	_eye.radius = 0.06
	_eye.height = 0.12
	_eye.radial_segments = 6
	_eye.rings = 3
	_bar_mesh = QuadMesh.new()
	_bar_mesh.size = Vector2(1.0, 0.09)
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.albedo_color = Color(1, 0.9, 0.85)
	_flash_mat.emission_enabled = true
	_flash_mat.emission = Color(1, 0.25, 0.2)
	_flash_mat.emission_energy_multiplier = 1.5
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = Color(1, 0.15, 0.1)
	_eye_mat.emission_enabled = true
	_eye_mat.emission = Color(1, 0.1, 0.05)
	_eye_mat.emission_energy_multiplier = 2.5
	_eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bar_mat = StandardMaterial3D.new()
	_bar_mat.albedo_color = Color(0.8, 0.08, 0.08)
	_bar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bar_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_bar_mat.no_depth_test = true

static func _material_for(key: String, color: Color) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.85
		_mats[key] = m
	return _mats[key]

static func role_color(role_name: String) -> Color:
	match role_name:
		"swarm": return Color(0.30, 0.36, 0.25)
		"flanker": return Color(0.30, 0.20, 0.38)
		"vanguard": return Color(0.46, 0.24, 0.14)
		"artillery": return Color(0.52, 0.5, 0.18)
		"coordinator": return Color(0.30, 0.48, 0.58)
		"apex_boss": return Color(0.55, 0.04, 0.05)
		_: return Color(0.4, 0.3, 0.3)

func _init() -> void:
	_ensure_shared()
	_body = Node3D.new()
	add_child(_body)
	_mesh = MeshInstance3D.new()
	_mesh.mesh = _capsule
	_mesh.position.y = 0.9
	_body.add_child(_mesh)

# ---------------------------------------------------------------------------------------------
func setup_player(p_name: String, p_key: String, local: bool) -> void:
	kind = Kind.PLAYER
	entity_key = p_key
	display_name = p_name
	is_local = local
	dying = false
	_scale_k = 1.0
	_set_material(_material_for("player_local" if local else "player", Color(0.30, 0.36, 0.44) if local else Color(0.34, 0.38, 0.46)))
	if _label == null:
		_label = Label3D.new()
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.pixel_size = 0.0075
		_label.font_size = 40
		_label.outline_size = 10
		_label.no_depth_test = true
		_label.position.y = 2.25
		_label.modulate = Color(0.85, 0.82, 0.75)
		add_child(_label)
	_label.text = p_name
	_label.visible = not local
	_clear_eyes()

func setup_zombie(p_id: int, p_role: String, p_name: String) -> void:
	kind = Kind.ZOMBIE
	entity_id = p_id
	role = p_role
	display_name = p_name
	dying = false
	_scale_k = 1.7 if p_role == "apex_boss" else (1.25 if p_role == "vanguard" else 1.0)
	_set_material(_material_for("z_" + p_role, role_color(p_role)))
	if _label != null:
		_label.visible = false
	_clear_eyes()
	for sx in [-0.13, 0.13]:
		var e := MeshInstance3D.new()
		e.name = "Eye"
		e.mesh = _eye
		e.material_override = _eye_mat
		e.position = Vector3(sx, 1.52, -0.33)
		_body.add_child(e)
	_body.scale = Vector3.ONE * _scale_k
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	modulate_hp(1.0)

func _clear_eyes() -> void:
	for c in _body.get_children():
		if c.name == "Eye":
			c.queue_free()
	_body.scale = Vector3.ONE
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO

func _set_material(m: Material) -> void:
	_base_mat = m
	if _mesh != null:
		_mesh.material_override = m

## Two cascaded exponential low-pass stages. The server only moves a remote player when that
## player's packet arrives, so snapshot positions advance in uneven steps even though the player
## walks steadily; interpolation alone reproduces the unevenness faithfully. Filtering removes it
## for the price of ~2*tau of extra visual delay (80 ms at the default).
func smooth_toward(target: Vector3, dt: float, tau: float) -> Vector3:
	if tau <= 0.0 or not _smooth_ready:
		_s1 = target
		_s2 = target
		_smooth_ready = true
		return target
	var k := 1.0 - exp(-dt / tau)
	_s1 += (target - _s1) * k
	_s2 += (_s1 - _s2) * k
	return _s2

func reset_for_pool() -> void:
	_smooth_ready = false
	dying = false
	_have_prev = false
	_flash_t = 0.0
	_bob = 0.0
	_anim_state = &"idle"
	visible = true
	if _hpbar != null:
		_hpbar.visible = false
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	_body.scale = Vector3.ONE
	if _mesh != null:
		_mesh.visible = _model == null

# ---------------------------------------------------------------------------------------------
## Called once per frame by the owner with the interpolated position.
func update_view(pos: Vector3, dt: float, hp_ratio: float, alive: bool = true) -> void:
	position = pos
	if _have_prev and dt > 0.0:
		var d := pos - _prev_pos
		_speed = lerpf(_speed, Vector2(d.x, d.z).length() / dt, clampf(dt * 12.0, 0.0, 1.0))
		if d.x * d.x + d.z * d.z > 0.00004:
			_yaw = lerp_angle(_yaw, atan2(-d.x, -d.z), clampf(dt * 10.0, 0.0, 1.0))
	_prev_pos = pos
	_have_prev = true
	if kind == Kind.ZOMBIE or not is_local:
		rotation.y = _yaw
	var state: StringName = &"idle"
	if not alive:
		state = &"death"
	elif _speed > 6.5:
		state = &"run"
	elif _speed > 0.35:
		state = &"walk"
	_set_anim_state(state)
	_animate_capsule(dt)
	modulate_hp(hp_ratio)

## For the locally controlled avatar: its position is the parent's, so speed is supplied directly.
func drive_local(speed: float, p_yaw: float, dt: float, alive: bool) -> void:
	_speed = speed
	_yaw = p_yaw
	rotation.y = p_yaw
	_set_anim_state(&"death" if not alive else (&"run" if speed > 6.5 else (&"walk" if speed > 0.35 else &"idle")))
	_animate_capsule(dt)

func face(yaw: float) -> void:
	_yaw = yaw
	rotation.y = yaw

func _set_anim_state(s: StringName) -> void:
	if s == _anim_state:
		return
	_anim_state = s
	anim_state_changed.emit(s)
	if _anim_player != null and _anim_player.has_animation(s):
		_anim_player.play(s, 0.15)

func _animate_capsule(dt: float) -> void:
	if _model != null:
		return
	if _anim_state == &"death":
		_body.rotation.x = lerpf(_body.rotation.x, -PI * 0.5, clampf(dt * 6.0, 0.0, 1.0))
		_body.position.y = lerpf(_body.position.y, 0.3 * _scale_k, clampf(dt * 6.0, 0.0, 1.0))
		return
	_body.rotation.x = lerpf(_body.rotation.x, 0.0, clampf(dt * 8.0, 0.0, 1.0))
	_bob += dt * (3.0 + _speed * 1.6)
	var amount := clampf(_speed / 8.0, 0.0, 1.0)
	_body.position.y = absf(sin(_bob)) * 0.09 * amount * _scale_k
	_body.rotation.z = sin(_bob) * 0.05 * amount
	if kind == Kind.ZOMBIE:
		_body.rotation.x = 0.12 + sin(_bob * 0.5) * 0.03 * amount     # hunched, shambling
	if _flash_t > 0.0:
		_flash_t -= dt
		if _flash_t <= 0.0 and _mesh != null:
			_mesh.material_override = _base_mat

func modulate_hp(ratio: float) -> void:
	if kind != Kind.ZOMBIE:
		return
	if ratio >= 0.999:
		if _hpbar != null:
			_hpbar.visible = false
		return
	if _hpbar == null:
		_hpbar = MeshInstance3D.new()
		_hpbar.mesh = _bar_mesh
		_hpbar.material_override = _bar_mat
		_hpbar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_hpbar)
	_hpbar.visible = true
	_hpbar.position.y = 2.15 * _scale_k
	_hpbar.scale = Vector3(maxf(0.02, ratio) * _scale_k, 1.0, 1.0)

# ---------------------------------------------------------------------------------------------
func play_hit() -> void:
	if _mesh != null and _model == null:
		_mesh.material_override = _flash_mat
		_flash_t = 0.07
	if _anim_player != null and _anim_player.has_animation(&"hit"):
		_anim_player.play(&"hit")

func play_attack() -> void:
	if _anim_player != null and _anim_player.has_animation(&"attack"):
		_anim_player.play(&"attack")

## Replace the capsule with a real model. Clip names looked up: idle, walk, run, attack, hit, death.
func attach_model(scene: PackedScene) -> void:
	if _model != null:
		_model.queue_free()
	_model = scene.instantiate() as Node3D
	_body.add_child(_model)
	_mesh.visible = false
	_anim_player = _find_anim_player(_model)

func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var r := _find_anim_player(c)
		if r != null:
			return r
	return null

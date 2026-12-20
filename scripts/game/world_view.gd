class_name WorldView
extends Node3D
## Renders the world: environment, endless floor, and one Avatar per entity in the snapshot.
## All positions come from WorldSync (interpolated); this class owns no game state.
##
## Performance notes
##  * Avatars are pooled (no instancing churn) and share meshes/materials (few draw calls).
##  * Entities are created/removed only when a NEW snapshot arrives, not every frame.
##  * Per-frame work is one lerp per entity; far entities are hidden and skipped.
##  * No shadows, no glow, cheap fog, GL Compatibility renderer.

var local_player: LocalPlayer = null

var _players: Dictionary = {}     # account_id -> Avatar
var _zombies: Dictionary = {}     # entity_id -> Avatar
var _pool: Array[Avatar] = []
var _last_tick: int = -1
var _ground: MeshInstance3D
var _tracers: Array[MeshInstance3D] = []
var _tracer_i: int = 0
var _flash_light: OmniLight3D

const GROUND_SHADER := """
shader_type spatial;
render_mode cull_disabled;
varying vec3 wpos;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 g = wpos.xz / 4.0;
	vec2 w = fwidth(g);
	vec2 a = abs(fract(g - 0.5) - 0.5) / max(w, vec2(0.0001));
	float line = 1.0 - clamp(min(a.x, a.y), 0.0, 1.0);
	float n = hash(floor(wpos.xz * 1.5));
	vec3 base = mix(vec3(0.075, 0.068, 0.066), vec3(0.13, 0.10, 0.09), n * 0.6);
	ALBEDO = base + vec3(0.20, 0.03, 0.03) * line;
	EMISSION = vec3(0.10, 0.012, 0.012) * line;
	ROUGHNESS = 0.92;
	METALLIC = 0.0;
}
"""

func _ready() -> void:
	_build_environment()
	local_player = LocalPlayer.new()
	add_child(local_player)
	local_player.shot.connect(_on_local_shot)
	Bus.combat_result.connect(_on_combat_result)
	Bus.remote_fired.connect(_on_remote_fired)
	for i in 8:
		var t := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.035, 0.035, 1.0)
		t.mesh = bm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.82, 0.45)
		t.material_override = m
		t.visible = false
		t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(t)
		_tracers.append(t)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.75, 0.45)
	_flash_light.omni_range = 9.0
	_flash_light.light_energy = 0.0
	add_child(_flash_light)

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.01, 0.016)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.13, 0.14, 0.20)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.06, 0.05, 0.065)
	env.fog_density = 0.028
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.5, 0.58, 0.9)
	moon.light_energy = 0.28
	moon.shadow_enabled = false
	moon.rotation_degrees = Vector3(-52, 28, 0)
	add_child(moon)
	_ground = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(420, 420)
	_ground.mesh = pm
	var sh := Shader.new()
	sh.code = GROUND_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_ground.material_override = mat
	_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ground)

# ---------------------------------------------------------------------------------------------
func _acquire() -> Avatar:
	var av: Avatar = _pool.pop_back() if not _pool.is_empty() else Avatar.new()
	av.reset_for_pool()
	if av.get_parent() == null:
		add_child(av)
	av.visible = true
	return av

func _release(av: Avatar) -> void:
	av.visible = false
	av.dying = false
	_pool.append(av)

func _process(dt: float) -> void:
	var s: Snap = WorldSync.latest
	if s != null and s.tick != _last_tick:
		_last_tick = s.tick
		_sync_entities(s)
	_update_avatars(dt)
	if local_player != null:
		_ground.global_position = Vector3(snappedf(local_player.global_position.x, 20.0), -0.01,
				snappedf(local_player.global_position.z, 20.0))
	if _flash_light.light_energy > 0.0:
		_flash_light.light_energy = maxf(0.0, _flash_light.light_energy - dt * 60.0)

func _sync_entities(s: Snap) -> void:
	for id in s.zombies:
		var z: EntState = s.zombies[id]
		var av: Avatar = _zombies.get(id)
		if av == null:
			av = _acquire()
			av.setup_zombie(id, z.role, z.name)
			av.position = z.pos
			av.update_view(z.pos, 0.0, 1.0)
			_zombies[id] = av
		av.last_seen_t = s.t_ms
	for key in s.players:
		if key == WorldSync.me_key:
			continue
		var p: EntState = s.players[key]
		var pav: Avatar = _players.get(key)
		if pav == null:
			pav = _acquire()
			pav.setup_player(p.name, key, false)
			pav.position = p.pos
			_players[key] = pav
		pav.last_seen_t = s.t_ms

func _retire(dict: Dictionary, key: Variant, fall: bool) -> void:
	var av: Avatar = dict[key]
	dict.erase(key)
	if fall and av.kind == Avatar.Kind.ZOMBIE:
		av.dying = true
		av.update_view(av.position, 0.016, 0.0, false)
		var tw := create_tween()
		tw.tween_interval(0.0)
		tw.tween_method(func(_v): av.update_view(av.position, 0.016, 0.0, false), 0.0, 1.0, 0.45)
		tw.tween_callback(_release.bind(av))
	else:
		_release(av)

func _update_avatars(dt: float) -> void:
	var b := WorldSync.buffer.b
	var origin := local_player.global_position if local_player != null else Vector3.ZERO
	var cull2 := Cfg.cull_distance * Cfg.cull_distance
	var render_ms := WorldSync.render_ms
	for id in _zombies.keys():
		var av: Avatar = _zombies[id]
		if render_ms > av.last_seen_t + 1.0:
			_retire(_zombies, id, true)
			continue
		var p := WorldSync.zombie_pos(id, av.position)
		var near := p.distance_squared_to(origin) < cull2
		av.visible = near
		if not near:
			av.position = p
			continue
		var e: EntState = b.zombies.get(id) if b != null else null
		av.update_view(p, dt, (e.hp / e.max_hp) if e != null else 1.0, e.alive if e != null else true)
	for key in _players.keys():
		var pav: Avatar = _players[key]
		if render_ms > pav.last_seen_t + 1.0:
			_retire(_players, key, false)
			continue
		var pp := pav.smooth_toward(WorldSync.player_pos(key, pav.position), dt, Cfg.remote_smooth_tau)
		var near_p := pp.distance_squared_to(origin) < cull2
		pav.visible = near_p
		if not near_p:
			pav.position = pp
			continue
		var pe: EntState = b.players.get(key) if b != null else null
		pav.update_view(pp, dt, 1.0, pe.alive if pe != null else true)
		if pe != null:
			var aim := pe.aim
			if aim.length_squared() > 0.01 and pav._speed < 0.4:
				pav.face(atan2(-aim.x, -aim.z))

# ---------------------------------------------------------------------------------------------
func _on_local_shot(from: Vector3, to: Vector3) -> void:
	_tracer(from, to)
	_flash_light.global_position = from
	_flash_light.light_energy = 3.2

func _on_remote_fired(world_pos: Vector3, _weapon: String) -> void:
	_flash_light.global_position = world_pos + Vector3(0, 1.3, 0)
	_flash_light.light_energy = 1.5

func _tracer(from: Vector3, to: Vector3) -> void:
	var t := _tracers[_tracer_i]
	_tracer_i = (_tracer_i + 1) % _tracers.size()
	var len := from.distance_to(to)
	if len < 0.2:
		return
	t.visible = true
	t.global_position = (from + to) * 0.5
	t.look_at_from_position((from + to) * 0.5, to, Vector3.UP)
	t.scale = Vector3(1, 1, len)
	var tw := create_tween()
	tw.tween_interval(0.05)
	tw.tween_callback(func(): t.visible = false)

func _on_combat_result(hit: Dictionary, _xp: Variant) -> void:
	var id := int(hit.get("target_entity_id", -1))
	var av: Avatar = _zombies.get(id)
	if av != null:
		av.play_hit()
		_damage_number(av.global_position + Vector3(0, 2.3, 0), float(hit.get("damage_dealt", 0.0)),
				bool(hit.get("headshot", false)), bool(hit.get("killed", false)))

func _damage_number(pos: Vector3, amount: float, head: bool, killed: bool) -> void:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.012
	l.font_size = 44 if (head or killed) else 32
	l.outline_size = 12
	l.text = ("%d" % roundi(amount)) + ("!" if head else "")
	l.modulate = Color("ff3b30") if killed else (Color("ffd166") if head else Color("f2e8d5"))
	add_child(l)
	l.global_position = pos
	var tw := create_tween()
	tw.tween_property(l, "global_position:y", pos.y + 1.1, 0.7)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.7)
	tw.tween_callback(l.queue_free)

class_name BoardVFX
extends Node3D

## Presentation-only board effects. The owning player supplies already-computed
## sailing state, keeping this module out of the physics and telemetry loops.

const GameSettingsData := preload("res://core/game_settings.gd")
const ShaderScatterScript := preload("res://world/shader_scatter.gd")

const WAKE_MAX_LIFETIME := 2.8
const WAKE_MIN_LIFETIME := 0.8
const WAKE_MAX_SAMPLES := 72
const WAKE_SAMPLE_SPACING := 0.3
# Board-space point behind the fin where foam leaves the tail.
const WAKE_TAIL := Vector3(0.0, 0.0, 1.75)
const PLANING_SPEED_MPS := 5.4
## Seconds for the plane-entry spray burst to fade.
const PLANE_BURST_SECONDS := 0.7

var intensity := 0.0
var _target_intensity := 0.0
var _reduced_motion := false
var _spray_budget := 96
var _player: Node3D
var laying_wake := false
var _wake: MeshInstance3D
var _wake_mesh: ImmediateMesh
# Newest first: {position, right, age, strength, width}.
var _wake_samples: Array[Dictionary] = []
var _wake_lifetime := WAKE_MIN_LIFETIME
var _planing := 0.0
## 1 at plane entry, fading to 0: a brief, taller sheet of spray.
var plane_burst := 0.0
var _spray: GPUParticles3D
## Performance throws spray as shader-scattered specks instead of particles.
var _spray_scatter: MeshInstance3D
var _scatter_spray := false

func _ready() -> void:
	if get_node_or_null("WakeTrail") == null:
		_build_effects()
	_connect_settings()
	_refresh_settings()

func configure(player: Node3D) -> void:
	_player = player
	if get_node_or_null("WakeTrail") == null:
		_build_effects()
	_connect_settings()
	_refresh_settings()

func update_from_state(
	speed_mps: float,
	planing_factor: float,
	boost_active: bool,
	airborne: bool,
	delta: float
) -> void:
	var speed_drive := smoothstep(1.8, 10.5, maxf(0.0, speed_mps))
	var plane_drive := clampf(planing_factor, 0.0, 1.0)
	_target_intensity = speed_drive * lerpf(0.34, 1.0, plane_drive)
	if speed_mps >= PLANING_SPEED_MPS:
		_target_intensity = maxf(_target_intensity, 0.34 * plane_drive)
	if boost_active:
		_target_intensity = minf(1.0, _target_intensity * 1.2 + 0.12)
	plane_burst = maxf(0.0, plane_burst - maxf(delta, 0.0) / PLANE_BURST_SECONDS)
	_target_intensity = minf(1.0, _target_intensity + plane_burst * 0.4)
	if airborne:
		_target_intensity *= 0.06

	var response := 1.0 - exp(-maxf(delta, 0.0) * (4.2 if _reduced_motion else 6.8))
	intensity = lerpf(intensity, _target_intensity, response)
	_apply_state(speed_mps, plane_drive, boost_active, airborne)
	_update_wake(maxf(delta, 0.0), airborne)

func set_planing(planing: bool) -> void:
	if planing:
		plane_burst = 1.0

func apply_visual_settings(snapshot: Dictionary, budget: Dictionary) -> void:
	_reduced_motion = bool(snapshot.get("reduced_motion", false))
	_scatter_spray = int(snapshot.get("graphics_quality", GameSettingsData.GraphicsQuality.BALANCED)) == GameSettingsData.GraphicsQuality.PERFORMANCE
	_spray_budget = maxi(1, int(budget.get("spray_particles", 96)))
	if is_instance_valid(_spray):
		_spray.amount = _effective_spray_budget()
		_spray.speed_scale = 0.58 if _reduced_motion else 1.0

func _build_effects() -> void:
	_wake = _make_wake()
	_spray = _make_spray()
	_spray_scatter = ShaderScatterScript.spray_sheet()
	_spray_scatter.position = _spray.position
	_spray_scatter.visible = false
	add_child(_wake)
	add_child(_spray)
	add_child(_spray_scatter)

## World-space foam trail laid from the board's recent path. It stays where it
## was laid, curves through turns, widens and breaks up as it ages.
func _make_wake() -> MeshInstance3D:
	var wake := MeshInstance3D.new()
	wake.name = "WakeTrail"
	wake.top_level = true
	wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wake.extra_cull_margin = 16.0
	wake.add_to_group("board_wake")
	wake.set_meta("presentation_effect", "wake_foam")
	_wake_mesh = ImmediateMesh.new()
	wake.mesh = _wake_mesh
	wake.material_override = _make_wake_material()
	return wake

## Seconds a patch of foam survives; speed and planing lengthen the trail.
func trail_lifetime() -> float:
	return _wake_lifetime

func _update_wake(delta: float, airborne: bool) -> void:
	if not is_instance_valid(_wake):
		return
	var motion_scale := 0.58 if _reduced_motion else 1.0
	_wake_lifetime = lerpf(WAKE_MIN_LIFETIME, WAKE_MAX_LIFETIME, intensity) * motion_scale
	laying_wake = intensity > 0.025 and not airborne
	for sample in _wake_samples:
		sample.age = float(sample.age) + delta
	while not _wake_samples.is_empty() and float(_wake_samples.back().age) > _wake_lifetime:
		_wake_samples.pop_back()
	if laying_wake and is_inside_tree():
		var tail := global_transform * WAKE_TAIL
		var sample := {
			"position": tail,
			"right": global_basis.x.normalized(),
			"age": 0.0,
			"strength": intensity,
			"width": lerpf(0.34, 0.62, _planing),
		}
		if _wake_samples.size() < 2 or (_wake_samples[1].position as Vector3).distance_to(tail) >= WAKE_SAMPLE_SPACING:
			_wake_samples.push_front(sample)
		else:
			# Keep the head glued to the tail between committed samples.
			_wake_samples[0] = sample
		while _wake_samples.size() > WAKE_MAX_SAMPLES:
			_wake_samples.pop_back()
	_wake.visible = _wake_samples.size() >= 2
	_rebuild_wake_mesh()
	if _wake.material_override is ShaderMaterial and _player is WindSurfer and _player.wind_field != null:
		_player.wind_field.waves.apply_to(_wake.material_override, _player.simulation_time)
		_wake.material_override.set_shader_parameter("water_level", GameConfig.WATER_LEVEL)

func _rebuild_wake_mesh() -> void:
	_wake_mesh.clear_surfaces()
	if _wake_samples.size() < 2:
		return
	_wake_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for sample in _wake_samples:
		var age := float(sample.age) / maxf(_wake_lifetime, 0.01)
		# Foam spreads quickly behind the fin, then drifts apart and fades.
		var width := float(sample.width) + 2.4 * sqrt(age)
		var fade := float(sample.strength) * (1.0 - smoothstep(0.7, 1.0, age))
		var position: Vector3 = sample.position
		var right: Vector3 = sample.right
		_wake_mesh.surface_set_color(Color(1.0, 1.0, 1.0, fade))
		_wake_mesh.surface_set_uv(Vector2(0.0, age))
		_wake_mesh.surface_add_vertex(position - right * width * 0.5)
		_wake_mesh.surface_set_color(Color(1.0, 1.0, 1.0, fade))
		_wake_mesh.surface_set_uv(Vector2(1.0, age))
		_wake_mesh.surface_add_vertex(position + right * width * 0.5)
	_wake_mesh.surface_end()

func _make_wake_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, world_vertex_coords;
""" + preload("res://physics/wave_surface.gd").shader_code() + """

uniform vec4 foam_color : source_color = vec4(0.90, 0.98, 1.0, 0.9);
uniform float water_level = 0.0;
varying vec3 world_position;

float foam_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float foam_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(foam_hash(i), foam_hash(i + vec2(1.0, 0.0)), f.x),
		mix(foam_hash(i + vec2(0.0, 1.0)), foam_hash(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	VERTEX.y = water_level + surface(VERTEX.xz).x + 0.03;
	world_position = VERTEX;
}

void fragment() {
	float age = UV.y;
	float across = abs(UV.x * 2.0 - 1.0);
	// Foam is anchored in world space: it stays where it was laid and
	// dissolves into lace as it ages instead of scrolling with the board.
	vec2 p = world_position.xz;
	float lace = foam_noise(p * 1.4) * 0.55 + foam_noise(p * 3.7 + 7.1) * 0.3 + foam_noise(p * 9.0) * 0.15;
	float threshold = mix(0.40, 0.74, age);
	float foam = smoothstep(threshold, threshold + 0.18, lace + (1.0 - across) * 0.14);
	float edges = 1.0 - smoothstep(0.62, 1.0, across);
	// Fresh white water directly behind the fin.
	float churn = (1.0 - smoothstep(0.0, 0.12, age)) * (1.0 - smoothstep(0.1, 0.5, across)) * 0.85;
	ALBEDO = foam_color.rgb;
	ALPHA = clamp(max(foam * edges * 0.8, churn), 0.0, 1.0) * COLOR.a * foam_color.a;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	return material

func _make_spray() -> GPUParticles3D:
	var spray := GPUParticles3D.new()
	spray.name = "BoardSpray"
	spray.amount = _spray_budget
	spray.lifetime = 0.62
	spray.randomness = 0.42
	spray.visibility_aabb = AABB(Vector3(-4.0, -1.0, -1.0), Vector3(8.0, 5.0, 9.0))
	spray.emitting = false
	spray.add_to_group("spray_particles")
	spray.set_meta("presentation_base_amount", _spray_budget)
	spray.set_meta("presentation_effect", "board_spray")

	var process_material := ParticleProcessMaterial.new()
	process_material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process_material.emission_box_extents = Vector3(0.58, 0.035, 0.12)
	process_material.direction = Vector3(0.0, 0.44, 1.0)
	process_material.spread = 28.0
	process_material.initial_velocity_min = 2.8
	process_material.initial_velocity_max = 6.4
	process_material.gravity = Vector3(0.0, -8.2, 0.0)
	process_material.scale_min = 0.05
	process_material.scale_max = 0.16
	# Droplets swell as they leave the rail, then shrink and fade into mist.
	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.35))
	scale_curve.add_point(Vector2(0.25, 1.0))
	scale_curve.add_point(Vector2(1.0, 0.2))
	var scale_texture := CurveTexture.new()
	scale_texture.curve = scale_curve
	process_material.scale_curve = scale_texture
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.95))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process_material.color_ramp = fade_texture
	spray.process_material = process_material

	var droplet := QuadMesh.new()
	droplet.size = Vector2(0.055, 0.14)
	droplet.orientation = PlaneMesh.FACE_Z
	var droplet_material := StandardMaterial3D.new()
	droplet_material.albedo_color = Color(0.90, 0.98, 1.0, 0.85)
	droplet_material.albedo_texture = _droplet_texture()
	droplet_material.vertex_color_use_as_albedo = true
	droplet_material.emission_enabled = true
	droplet_material.emission = Color(0.34, 0.58, 0.66)
	droplet_material.emission_energy_multiplier = 0.30
	droplet_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	droplet_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	droplet_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	droplet.material = droplet_material
	spray.draw_pass_1 = droplet
	spray.position = Vector3(0.0, 0.08, 0.62)
	return spray

func _apply_state(speed_mps: float, planing_factor: float, boost_active: bool, airborne: bool) -> void:
	if not is_instance_valid(_spray):
		return
	var motion_scale := 0.58 if _reduced_motion else 1.0
	_planing = planing_factor

	_spray.amount = _effective_spray_budget()
	var spraying := not airborne and intensity > 0.16 and not (_reduced_motion and intensity < 0.48)
	_spray.emitting = spraying and not _scatter_spray
	_spray.amount_ratio = clampf(intensity * (1.12 if boost_active else 0.9), 0.05, 1.0)
	if is_instance_valid(_spray_scatter):
		_spray_scatter.visible = spraying and _scatter_spray
		var scatter := _spray_scatter.material_override as ShaderMaterial
		scatter.set_shader_parameter("intensity", _spray.amount_ratio * (0.4 if _reduced_motion else 1.0))
		scatter.set_shader_parameter("speed_scale", lerpf(0.6, 1.15, clampf(speed_mps / 12.0, 0.0, 1.0)) * motion_scale * (1.0 + plane_burst * 0.5))
	var particle_material := _spray.process_material as ParticleProcessMaterial
	if particle_material != null:
		var speed_boost := clampf(speed_mps / 12.0, 0.0, 1.0)
		var burst_scale := 1.0 + plane_burst * 0.5
		particle_material.initial_velocity_min = lerpf(1.6, 3.5, speed_boost) * motion_scale * burst_scale
		particle_material.initial_velocity_max = lerpf(3.1, 7.6, speed_boost) * motion_scale * burst_scale

func _effective_spray_budget() -> int:
	if _reduced_motion:
		return maxi(8, int(round(float(_spray_budget) * 0.28)))
	return _spray_budget

func _connect_settings() -> void:
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)

func _refresh_settings() -> void:
	var settings := _settings()
	if settings == null:
		apply_visual_settings({"reduced_motion": false}, {"spray_particles": 96})
		return
	apply_visual_settings(settings.snapshot(), settings.get_graphics_budget())

func _on_settings_changed(snapshot: Dictionary) -> void:
	var settings := _settings()
	var budget: Dictionary = settings.get_graphics_budget() if settings != null else {"spray_particles": 96}
	apply_visual_settings(snapshot, budget)

func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")

## Soft round droplet sprite shared by every spray emitter.
static var _droplet_sprite: GradientTexture2D

static func _droplet_texture() -> GradientTexture2D:
	if _droplet_sprite == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
		gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
		gradient.add_point(0.45, Color(1.0, 1.0, 1.0, 0.85))
		_droplet_sprite = GradientTexture2D.new()
		_droplet_sprite.gradient = gradient
		_droplet_sprite.fill = GradientTexture2D.FILL_RADIAL
		_droplet_sprite.fill_from = Vector2(0.5, 0.5)
		_droplet_sprite.fill_to = Vector2(0.5, 0.0)
		_droplet_sprite.width = 32
		_droplet_sprite.height = 32
	return _droplet_sprite

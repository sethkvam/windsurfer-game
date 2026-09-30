class_name BoardVFX
extends Node3D

## Presentation-only board effects. The owning player supplies already-computed
## sailing state, keeping this module out of the physics and telemetry loops.

const GameSettingsData := preload("res://core/game_settings.gd")

const WAKE_MAX_LENGTH := 8.4
const WAKE_MIN_LENGTH := 1.25
const WAKE_BASE_WIDTH := 0.24
const PLANING_SPEED_MPS := 5.4

var intensity := 0.0
var _target_intensity := 0.0
var _reduced_motion := false
var _spray_budget := 96
var _player: Node3D
var _port_wake: MeshInstance3D
var _starboard_wake: MeshInstance3D
var _spray: GPUParticles3D

func _ready() -> void:
	if get_node_or_null("WakePort") == null:
		_build_effects()
	_connect_settings()
	_refresh_settings()

func configure(player: Node3D) -> void:
	_player = player
	if get_node_or_null("WakePort") == null:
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
	if airborne:
		_target_intensity *= 0.06

	var response := 1.0 - exp(-maxf(delta, 0.0) * (4.2 if _reduced_motion else 6.8))
	intensity = lerpf(intensity, _target_intensity, response)
	_apply_state(speed_mps, plane_drive, boost_active, airborne)

func apply_visual_settings(snapshot: Dictionary, budget: Dictionary) -> void:
	_reduced_motion = bool(snapshot.get("reduced_motion", false))
	_spray_budget = maxi(1, int(budget.get("spray_particles", 96)))
	if is_instance_valid(_spray):
		_spray.amount = _effective_spray_budget()
		_spray.speed_scale = 0.58 if _reduced_motion else 1.0
	for wake in [_port_wake, _starboard_wake]:
		if is_instance_valid(wake) and wake.material_override is ShaderMaterial:
			var wake_material := wake.material_override as ShaderMaterial
			wake_material.set_shader_parameter("flow_speed", 0.0 if _reduced_motion else 0.72)

func _build_effects() -> void:
	_port_wake = _make_wake("WakePort", -0.43)
	_starboard_wake = _make_wake("WakeStarboard", 0.43)
	_spray = _make_spray()
	add_child(_port_wake)
	add_child(_starboard_wake)
	add_child(_spray)

func _make_wake(node_name: String, x_offset: float) -> MeshInstance3D:
	var wake := MeshInstance3D.new()
	wake.name = node_name
	wake.position = Vector3(x_offset, 0.025, WAKE_MIN_LENGTH * 0.5 + 0.42)
	wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wake.add_to_group("board_wake")
	wake.set_meta("presentation_effect", "wake_foam")
	var ribbon := PlaneMesh.new()
	ribbon.size = Vector2(WAKE_BASE_WIDTH, WAKE_MIN_LENGTH)
	ribbon.subdivide_depth = 12
	wake.mesh = ribbon
	wake.material_override = _make_wake_material()
	return wake

func _make_wake_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, world_vertex_coords;
""" + preload("res://physics/wave_surface.gd").shader_code() + """

uniform vec4 foam_color : source_color = vec4(0.82, 0.96, 1.0, 0.82);
uniform float wake_strength : hint_range(0.0, 1.0) = 0.0;
uniform float flow_speed = 0.72;
uniform float water_level = 0.0;

void vertex() {
	VERTEX.y = water_level + surface(VERTEX.xz).x + 0.028;
}

void fragment() {
	float along = UV.y;
	float edge = smoothstep(0.0, 0.22, UV.x) * smoothstep(0.0, 0.22, 1.0 - UV.x);
	float broken = 0.68 + 0.32 * sin(UV.y * 54.0 - wave_time * flow_speed * 9.0 + UV.x * 13.0);
	float tail = pow(1.0 - along, 0.62);
	float alpha = edge * tail * broken * wake_strength * foam_color.a;
	ALBEDO = foam_color.rgb;
	EMISSION = foam_color.rgb * (0.12 + wake_strength * 0.12);
	ALPHA = alpha;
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
	var length := lerpf(WAKE_MIN_LENGTH, WAKE_MAX_LENGTH, intensity) * motion_scale
	var width := lerpf(0.78, 1.44, planing_factor)
	for wake in [_port_wake, _starboard_wake]:
		wake.visible = intensity > 0.025 and not airborne
		wake.scale = Vector3(width, 1.0, length / WAKE_MIN_LENGTH)
		wake.position.z = length * 0.5 + 0.42
		if wake.material_override is ShaderMaterial:
			(wake.material_override as ShaderMaterial).set_shader_parameter("wake_strength", intensity)
			if _player is WindSurfer and _player.wind_field != null:
				_player.wind_field.waves.apply_to(wake.material_override, _player.simulation_time)
				wake.material_override.set_shader_parameter("water_level", GameConfig.WATER_LEVEL)

	_spray.amount = _effective_spray_budget()
	_spray.emitting = not airborne and intensity > 0.16 and not (_reduced_motion and intensity < 0.48)
	_spray.amount_ratio = clampf(intensity * (1.12 if boost_active else 0.9), 0.05, 1.0)
	var particle_material := _spray.process_material as ParticleProcessMaterial
	if particle_material != null:
		var speed_boost := clampf(speed_mps / 12.0, 0.0, 1.0)
		particle_material.initial_velocity_min = lerpf(1.6, 3.5, speed_boost) * motion_scale
		particle_material.initial_velocity_max = lerpf(3.1, 7.6, speed_boost) * motion_scale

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

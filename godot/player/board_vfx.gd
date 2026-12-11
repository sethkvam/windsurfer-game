class_name BoardVFX
extends Node3D

## Presentation-only board effects. The owning player supplies already-computed
## sailing state, keeping this module out of the physics and telemetry loops.

const GameSettingsData := preload("res://core/game_settings.gd")
const ShaderScatterScript := preload("res://world/shader_scatter.gd")

const FoamTrailScript := preload("res://player/foam_trail.gd")
## Seconds foam lasts on the water, at a crawl and planing flat out.
const WAKE_MAX_LIFETIME := 6.0
const WAKE_MIN_LIFETIME := 2.5
# Board-space point behind the fin where foam leaves the tail.
const WAKE_TAIL := Vector3(0.0, 0.0, 1.75)
## Seconds for the plane-entry spray burst to fade.
const PLANE_BURST_SECONDS := 0.7

## Smoothed overall effect intensity in the 0 to 1 range.
var intensity := 0.0
var _target_intensity := 0.0
var _reduced_motion := false
var _spray_budget := 96
var _player: Node3D
## Whether the board is currently laying foam into the world-space wake trail.
var laying_wake := false
var _wake: FoamTrail
var _wake_lifetime := WAKE_MIN_LIFETIME
# Smoothed yaw rate (rad/s, positive turning to port) for carve foam.
var _turn_rate := 0.0
var _last_yaw := 0.0
var _has_heading := false
## 1 at plane entry, fading to 0 for a brief, taller sheet of spray.
var plane_burst := 0.0
var _spray: GPUParticles3D
# Performance throws spray as shader-scattered specks instead of particles.
var _spray_scatter: MeshInstance3D
var _scatter_spray := false

func _ready() -> void:
	_setup()

## Binds the owning player node and initializes effects and visual settings.
func configure(player: Node3D) -> void:
	_player = player
	_setup()

func _setup() -> void:
	if get_node_or_null("WakeTrail") == null:
		_build_effects()
	_connect_settings()
	_refresh_settings()

## Advances wake and spray from the current sailing speed, planing factor,
## boost, airborne, and foiling state.
func update_from_state(
	speed_mps: float,
	planing_factor: float,
	boost_active: bool,
	airborne: bool,
	delta: float,
	foiling := false
) -> void:
	var speed_drive := smoothstep(1.8, 10.5, maxf(0.0, speed_mps))
	var plane_drive := clampf(planing_factor, 0.0, 1.0)
	_target_intensity = speed_drive * lerpf(0.34, 1.0, plane_drive)
	if boost_active:
		_target_intensity = minf(1.0, _target_intensity * 1.2 + 0.12)
	plane_burst = maxf(0.0, plane_burst - maxf(delta, 0.0) / PLANE_BURST_SECONDS)
	_target_intensity = minf(1.0, _target_intensity + plane_burst * 0.4)
	if airborne:
		_target_intensity *= 0.06
	elif foiling:
		# Only the foil's mast cuts the water: a thin wake and little spray.
		_target_intensity *= 0.3

	var response := 1.0 - exp(-maxf(delta, 0.0) * (4.2 if _reduced_motion else 6.8))
	intensity = lerpf(intensity, _target_intensity, response)
	_apply_state(speed_mps, boost_active, airborne)
	_update_wake(maxf(delta, 0.0), airborne, plane_drive)

## Lifts the wake and resets carve tracking after a reset or respawn jump so
## the wake never bridges old and new positions.
func teleported() -> void:
	if laying_wake and is_instance_valid(_wake):
		_wake.lift()
	laying_wake = false
	_has_heading = false
	_turn_rate = 0.0

## Triggers the plane-entry spray burst when the board transitions onto the plane.
func set_planing(planing: bool) -> void:
	if planing:
		plane_burst = 1.0

## Applies reduced-motion, graphics-quality, and spray-budget settings to effects.
func apply_visual_settings(snapshot: Dictionary, budget: Dictionary) -> void:
	_reduced_motion = bool(snapshot.get("reduced_motion", false))
	_scatter_spray = int(snapshot.get("graphics_quality", GameSettingsData.GraphicsQuality.BALANCED)) == GameSettingsData.GraphicsQuality.PERFORMANCE
	_spray_budget = maxi(1, int(budget.get("spray_particles", 96)))
	if is_instance_valid(_spray):
		_spray.amount = _effective_spray_budget()
		_spray.speed_scale = 0.58 if _reduced_motion else 1.0

func _build_effects() -> void:
	# World-space foam laid from the board's recent path. It stays where it was
	# laid, curves through turns, spreads into lace and fades over seconds.
	_wake = FoamTrailScript.new()
	_wake.name = "WakeTrail"
	_wake.add_to_group("board_wake")
	_spray = _make_spray()
	_spray_scatter = ShaderScatterScript.spray_sheet()
	_spray_scatter.position = _spray.position
	_spray_scatter.visible = false
	add_child(_wake)
	add_child(_spray)
	add_child(_spray_scatter)

## Returns how many seconds new foam lasts. Speed, planing, and carving lengthen it.
func trail_lifetime() -> float:
	return _wake_lifetime

func _update_wake(delta: float, airborne: bool, plane_drive: float) -> void:
	if not is_instance_valid(_wake):
		return
	_wake.advance(delta)
	var carve := _carve(delta)
	var motion_scale := 0.6 if _reduced_motion else 1.0
	_wake_lifetime = (lerpf(WAKE_MIN_LIFETIME, WAKE_MAX_LIFETIME, intensity) + carve * 1.5) * motion_scale
	var was_laying := laying_wake
	laying_wake = intensity > 0.025 and not airborne
	if laying_wake and is_inside_tree():
		var right := global_basis.x.normalized()
		# A carve throws its foam to the outside of the turn in a broad fan.
		var tail := global_transform * WAKE_TAIL + right * signf(_turn_rate) * carve * 0.3
		var width := lerpf(0.34, 0.62, plane_drive) * (1.0 + carve * 1.3)
		_wake.lay(tail, right, minf(1.0, intensity * (1.0 + carve * 0.5)), width, _wake_lifetime)
	elif was_laying:
		_wake.lift()
	if _player is WindSurfer and _player.wind_field != null:
		_player.wind_field.waves.apply_to(_wake.material_override, _player.simulation_time)
		_wake.material_override.set_shader_parameter("water_level", GameConfig.WATER_LEVEL)

# How hard the board is turning (0..1), from its heading change: a carve gybe
# at speed reaches 1.
func _carve(delta: float) -> float:
	if not is_inside_tree() or delta <= 0.0:
		return 0.0
	var heading := global_basis.z
	var yaw := atan2(heading.x, heading.z)
	if _has_heading:
		var rate := wrapf(yaw - _last_yaw, -PI, PI) / delta
		_turn_rate = lerpf(_turn_rate, rate, 1.0 - exp(-8.0 * delta))
	_last_yaw = yaw
	_has_heading = true
	return smoothstep(0.25, 1.1, absf(_turn_rate)) * intensity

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

func _apply_state(speed_mps: float, boost_active: bool, airborne: bool) -> void:
	if not is_instance_valid(_spray):
		return
	var motion_scale := 0.58 if _reduced_motion else 1.0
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
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)

func _refresh_settings() -> void:
	var settings := get_node_or_null("/root/GameSettings")
	if settings == null:
		apply_visual_settings({"reduced_motion": false}, {"spray_particles": 96})
		return
	apply_visual_settings(settings.snapshot(), settings.get_graphics_budget())

func _on_settings_changed(snapshot: Dictionary) -> void:
	var settings := get_node_or_null("/root/GameSettings")
	var budget: Dictionary = settings.get_graphics_budget() if settings != null else {"spray_particles": 96}
	apply_visual_settings(snapshot, budget)

# Soft round droplet sprite shared by every spray emitter.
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

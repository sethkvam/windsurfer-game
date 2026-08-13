class_name RecoveryFeedback
extends Node3D

## Presentation-only water-contact feedback for the wipeout recovery sequence.
## The node is intended to be parented to the player, so all anchors remain
## player-local and do not participate in movement or collision.

const MAX_EFFECT_IMPULSES := 64

var active_phase := "riding"
var effect_impulse_count := 0

var _player: Node3D
var _rider_rig: Node3D
var _impact_spray: GPUParticles3D
var _entry_splash: GPUParticles3D
var _climb_spray: GPUParticles3D
var _treading_foam: GPUParticles3D
var _water_ring: MeshInstance3D
var _reduced_motion := false
var _spray_budget := 96
var _ring_budget := 34
var _ring_age := 0.0
var _ring_duration := 1.05

func _ready() -> void:
	add_to_group("recovery_feedback")
	_build_effects()
	_connect_events()
	_connect_settings()
	_refresh_settings()

func configure(player_node: Node3D) -> void:
	_player = player_node
	_rider_rig = _find_rider_rig()
	if is_inside_tree():
		_refresh_anchor()

func _process(delta: float) -> void:
	if active_phase == "treading":
		_refresh_anchor()
		_update_treading_ring(delta)
	elif active_phase == "climbing":
		_refresh_anchor()
	elif _water_ring != null and _water_ring.visible:
		_update_temporary_ring(delta)

func active_effect_count() -> int:
	var count := 0
	for effect in [_impact_spray, _entry_splash, _climb_spray, _treading_foam]:
		if is_instance_valid(effect) and effect.emitting:
			count += 1
	if is_instance_valid(_water_ring) and _water_ring.visible:
		count += 1
	return count

func _build_effects() -> void:
	if get_node_or_null("RecoveryImpactSpray") != null:
		return
	_impact_spray = _make_spray("RecoveryImpactSpray", 0.32, 0.54, 5.2, 9.0, true)
	_entry_splash = _make_spray("RecoveryEntrySplash", 0.40, 0.74, 3.5, 7.4, true)
	_climb_spray = _make_spray("RecoveryClimbSpray", 0.28, 0.46, 1.6, 4.2, true)
	_treading_foam = _make_spray("RecoveryTreadingFoam", 0.25, 0.0, 0.35, 1.05, false)
	_treading_foam.process_material = _make_foam_process_material()
	_treading_foam.draw_pass_1 = _make_foam_mesh()
	_water_ring = _make_water_ring()
	for effect in [_impact_spray, _entry_splash, _climb_spray, _treading_foam, _water_ring]:
		add_child(effect)

func _make_spray(
	node_name: String,
	budget_fraction: float,
	lifetime: float,
	minimum_speed: float,
	maximum_speed: float,
	one_shot: bool
) -> GPUParticles3D:
	var spray := GPUParticles3D.new()
	spray.name = node_name
	spray.amount = maxi(4, int(round(float(_spray_budget) * budget_fraction)))
	spray.lifetime = lifetime if lifetime > 0.0 else 1.25
	spray.one_shot = one_shot
	spray.explosiveness = 0.90 if one_shot else 0.0
	spray.randomness = 0.32
	spray.visibility_aabb = AABB(Vector3(-3.8, -1.0, -3.8), Vector3(7.6, 5.0, 7.6))
	spray.emitting = false
	spray.add_to_group("recovery_splash")
	spray.add_to_group("recovery_contact")
	spray.set_meta("presentation_effect", "recovery_splash")
	spray.set_meta("budget_fraction", budget_fraction)

	var material := ParticleProcessMaterial.new()
	material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	material.emission_box_extents = Vector3(0.62, 0.025, 0.62)
	material.direction = Vector3(0.0, 0.82, 0.0)
	material.spread = 72.0
	material.initial_velocity_min = minimum_speed
	material.initial_velocity_max = maximum_speed
	material.gravity = Vector3(0.0, -9.0, 0.0)
	material.scale_min = 0.035
	material.scale_max = 0.13
	spray.process_material = material
	spray.draw_pass_1 = _make_droplet_mesh()
	return spray

func _make_droplet_mesh() -> QuadMesh:
	var droplet := QuadMesh.new()
	droplet.size = Vector2(0.075, 0.14)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.84, 0.97, 1.0, 0.74)
	material.emission_enabled = true
	material.emission = Color(0.30, 0.64, 0.76)
	material.emission_energy_multiplier = 0.20
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	droplet.material = material
	return droplet

func _make_foam_process_material() -> ParticleProcessMaterial:
	var material := ParticleProcessMaterial.new()
	material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	material.emission_ring_radius = 0.66
	material.emission_ring_inner_radius = 0.16
	material.direction = Vector3(0.0, 0.18, 0.0)
	material.spread = 108.0
	material.initial_velocity_min = 0.18
	material.initial_velocity_max = 0.95
	material.gravity = Vector3(0.0, -0.24, 0.0)
	material.scale_min = 0.05
	material.scale_max = 0.17
	return material

func _make_foam_mesh() -> QuadMesh:
	var foam := QuadMesh.new()
	foam.size = Vector2(0.13, 0.13)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.86, 0.98, 1.0, 0.42)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	foam.material = material
	return foam

func _make_water_ring() -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	ring.name = "RecoveryWaterRing"
	ring.mesh = PlaneMesh.new()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	ring.add_to_group("recovery_ring")
	ring.add_to_group("recovery_contact")
	ring.set_meta("presentation_effect", "recovery_ring")
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform vec4 ring_color : source_color = vec4(0.78, 0.95, 1.0, 0.66);
uniform float ring_alpha : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float radius = length(UV - vec2(0.5)) * 2.0;
	float line = smoothstep(0.87, 0.72, radius) * smoothstep(1.02, 0.86, radius);
	ALBEDO = ring_color.rgb;
	EMISSION = ring_color.rgb * 0.12;
	ALPHA = line * ring_alpha * ring_color.a;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	ring.material_override = material
	return ring

func _on_wipeout_started(_reason: String, _sail_force_n: float) -> void:
	# WindSurfer announces catapult immediately before this event. This fallback
	# also handles presentation listeners receiving the wipeout event alone.
	if active_phase != "catapult":
		_enter_phase("catapult")

func _on_recovery_phase_changed(phase: String) -> void:
	var normalized := phase.to_lower()
	if normalized not in ["catapult", "treading", "climbing", "riding"]:
		normalized = "riding"
	if normalized == active_phase:
		return
	_enter_phase(normalized)

func _enter_phase(phase: String) -> void:
	active_phase = phase
	_refresh_anchor()
	match active_phase:
		"catapult":
			_stop_treading_effects()
			_trigger_burst(_impact_spray, 1.0)
			_start_ring(0.82)
		"treading":
			_trigger_burst(_entry_splash, 0.82)
			_start_treading_effects()
			_start_ring(1.0)
		"climbing":
			_stop_treading_effects()
			_trigger_burst(_climb_spray, 0.72)
			_start_ring(0.66)
		_:
			_stop_treading_effects()
			_clear_transient_effects()

func _trigger_burst(effect: GPUParticles3D, intensity: float) -> void:
	if not is_instance_valid(effect):
		return
	effect.amount_ratio = clampf(intensity * (0.46 if _reduced_motion else 1.0), 0.12, 1.0)
	effect.emitting = true
	effect.restart()
	effect_impulse_count = mini(effect_impulse_count + 1, MAX_EFFECT_IMPULSES)

func _start_treading_effects() -> void:
	if not is_instance_valid(_treading_foam):
		return
	_treading_foam.amount_ratio = 0.34 if _reduced_motion else 0.72
	_treading_foam.emitting = true

func _stop_treading_effects() -> void:
	if is_instance_valid(_treading_foam):
		_treading_foam.emitting = false

func _clear_transient_effects() -> void:
	for effect in [_impact_spray, _entry_splash, _climb_spray]:
		if is_instance_valid(effect):
			effect.emitting = false
	if is_instance_valid(_water_ring):
		_water_ring.visible = false
	_ring_age = 0.0

func _start_ring(strength: float) -> void:
	if not is_instance_valid(_water_ring):
		return
	_ring_age = 0.0
	_ring_duration = 1.42 if active_phase == "treading" else 0.92
	_water_ring.visible = true
	_water_ring.scale = Vector3.ONE * (0.52 if _reduced_motion else 0.74)
	var material := _water_ring.material_override as ShaderMaterial
	if material != null:
		material.set_shader_parameter("ring_alpha", strength * (0.56 if _reduced_motion else 1.0))
	effect_impulse_count = mini(effect_impulse_count + 1, MAX_EFFECT_IMPULSES)

func _update_treading_ring(delta: float) -> void:
	_ring_age = fmod(_ring_age + maxf(delta, 0.0), _ring_duration)
	_apply_ring_state(_ring_age / maxf(_ring_duration, 0.01), true)

func _update_temporary_ring(delta: float) -> void:
	_ring_age += maxf(delta, 0.0)
	if _ring_age >= _ring_duration:
		_water_ring.visible = false
		return
	_apply_ring_state(_ring_age / maxf(_ring_duration, 0.01), false)

func _apply_ring_state(progress: float, looping: bool) -> void:
	if not is_instance_valid(_water_ring):
		return
	var motion_scale := 0.35 if _reduced_motion else 1.0
	var size := lerpf(0.74, 2.05, progress * motion_scale)
	_water_ring.scale = Vector3(size, 1.0, size)
	var material := _water_ring.material_override as ShaderMaterial
	if material != null:
		var fade := 0.42 + sin(progress * PI) * 0.42 if looping else 1.0 - progress
		material.set_shader_parameter("ring_alpha", fade * (0.56 if _reduced_motion else 1.0))

func _refresh_anchor() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _rider_rig == null or not is_instance_valid(_rider_rig):
		_rider_rig = _find_rider_rig()
	var local_anchor := Vector3(0.0, 0.08, 0.44)
	if _rider_rig != null and is_instance_valid(_rider_rig):
		# The animated rig is a child of VisualRig. Converting its global pose
		# keeps the water-contact feedback beside the displaced treading rider.
		local_anchor = _player.to_local(_rider_rig.global_position)
		local_anchor.y = 0.08
	position = local_anchor

func _find_rider_rig() -> Node3D:
	if _player == null or not is_instance_valid(_player):
		return null
	return _player.find_child("RiderRig", true, false) as Node3D

func _connect_events() -> void:
	var events := _events()
	if events == null:
		return
	if not events.wipeout_started.is_connected(_on_wipeout_started):
		events.wipeout_started.connect(_on_wipeout_started)
	if not events.recovery_phase_changed.is_connected(_on_recovery_phase_changed):
		events.recovery_phase_changed.connect(_on_recovery_phase_changed)

func _connect_settings() -> void:
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)

func _refresh_settings() -> void:
	var settings := _settings()
	if settings == null:
		apply_visual_settings({"reduced_motion": false}, {"spray_particles": 96, "wave_rings": 34})
		return
	apply_visual_settings(settings.snapshot(), settings.get_graphics_budget())

func apply_visual_settings(snapshot: Dictionary, budget: Dictionary) -> void:
	_reduced_motion = bool(snapshot.get("reduced_motion", false))
	_spray_budget = maxi(8, int(budget.get("spray_particles", 96)))
	_ring_budget = maxi(1, int(budget.get("wave_rings", 34)))
	for effect in [_impact_spray, _entry_splash, _climb_spray, _treading_foam]:
		if not is_instance_valid(effect):
			continue
		var fraction := float(effect.get_meta("budget_fraction", 0.25))
		effect.amount = maxi(4, int(round(float(_spray_budget) * fraction * (0.34 if _reduced_motion else 1.0))))
		effect.speed_scale = 0.58 if _reduced_motion else 1.0
	if is_instance_valid(_water_ring):
		_water_ring.set_meta("ring_budget", _ring_budget)

func _on_settings_changed(snapshot: Dictionary) -> void:
	var settings := _settings()
	var budget: Dictionary = settings.get_graphics_budget() if settings != null else {"spray_particles": 96, "wave_rings": 34}
	apply_visual_settings(snapshot, budget)

func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")

func _events() -> Node:
	return get_node_or_null("/root/GameEvents")

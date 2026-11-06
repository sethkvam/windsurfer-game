extends "res://tests/test_case.gd"

const BoardVFXScript := preload("res://player/board_vfx.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
const OceanSurfaceMaterialScript := preload("res://world/ocean_surface_material.gd")
const GameSettingsScript := preload("res://core/game_settings.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		settings = GameSettingsScript.new()
		settings.name = "GameSettings"
		root.add_child(settings)
	var original: Dictionary = settings.snapshot()

	var player := Node3D.new()
	player.name = "VFXTestPlayer"
	root.add_child(player)
	var effects := BoardVFXScript.new()
	effects.name = "BoardVFX"
	player.add_child(effects)
	effects.configure(player)
	await process_frame

	var wake := effects.get_node_or_null("WakeTrail") as MeshInstance3D
	var spray := effects.get_node_or_null("BoardSpray") as GPUParticles3D
	_check(wake is FoamTrail and wake.top_level, "a world-space foam trail is constructed")
	_check(wake != null and wake.is_in_group("board_wake"), "wake trail exposes its semantic group")
	_check(spray != null and spray.is_in_group("spray_particles"), "spray exposes StyleDirector's budget group")
	_check(spray != null and spray.process_material is ParticleProcessMaterial, "spray has physical ballistic particle motion")

	effects.update_from_state(11.0, 0.92, true, false, 1.0)
	_check(effects.intensity > 0.8, "planing boost drives strong visual intensity")
	_check(effects.laying_wake and effects.trail_lifetime() > 4.0, "speed lays foam that lasts several seconds")
	var standard_lifetime := effects.trail_lifetime()
	_check(spray.emitting and spray.amount_ratio > 0.7, "speed and boost drive spray emission")

	settings.set_graphics_quality(GameSettingsScript.GraphicsQuality.PERFORMANCE)
	await process_frame
	_check(spray.amount == 40, "Performance quality applies the spray budget")
	settings.set_graphics_quality(GameSettingsScript.GraphicsQuality.HIGH)
	await process_frame
	_check(spray.amount == 180, "High quality applies the spray budget")
	settings.set_reduced_motion(true)
	await process_frame
	effects.update_from_state(11.0, 0.92, true, false, 1.0)
	_check(spray.amount <= 51, "reduced motion sharply caps spray density")
	_check(effects.trail_lifetime() < standard_lifetime * 0.7, "reduced motion shortens the wake footprint")
	effects.update_from_state(11.0, 1.0, true, true, 1.0)
	_check(not spray.emitting and not effects.laying_wake, "airborne state suppresses water contact effects")

	# A reset moves the board far away and turns it; the wake must start a new
	# strip there instead of one foam quad across the sea, and the turn is no carve.
	var foam := wake as FoamTrail
	effects.update_from_state(11.0, 0.92, false, false, 1.0 / 60.0)
	effects.update_from_state(11.0, 0.92, false, false, 1.0 / 60.0)
	player.position += Vector3(0.0, 0.0, 40.0)
	player.rotation.y += 2.0
	effects.teleported()
	effects.update_from_state(11.0, 0.92, false, false, 1.0 / 60.0)
	_check(foam._image.get_pixel(foam._committed, 1).b < 0.0, "foam after a reset starts a separate strip")
	_check(is_zero_approx(effects._turn_rate), "the heading jump of a reset is not read as a carve")
	player.position = Vector3.ZERO
	player.rotation = Vector3.ZERO

	# Foam that resumes after a jump starts a new strip; the shader never joins
	# a strip's first sample to the one before it.
	var trail := FoamTrail.new()
	root.add_child(trail)
	trail.advance(0.1)
	trail.lay(Vector3.ZERO, Vector3.RIGHT, 1.0, 0.4, 5.0)
	trail.advance(0.1)
	trail.lay(Vector3(0.0, 0.0, 1.0), Vector3.RIGHT, 1.0, 0.4, 5.0)
	trail.lift()
	trail.advance(1.0)
	trail.lay(Vector3(0.0, 0.0, 20.0), Vector3.RIGHT, 1.0, 0.4, 5.0)
	var strengths := [trail._image.get_pixel(0, 1).b, trail._image.get_pixel(1, 1).b, trail._image.get_pixel(2, 1).b]
	_check(strengths[0] < 0.0 and strengths[1] > 0.0 and strengths[2] < 0.0, "foam after a lift starts a separate strip (%s)" % [strengths])
	trail.free()

	var sail_material := SailSurfaceMaterialScript.create(false)
	_check(sail_material is ShaderMaterial and sail_material.shader != null, "sail factory creates a shader material")
	# The depth-reading ocean sorts as a transparent draw centred on the world
	# origin; it must draw before the sail or it covers the canopy (A22).
	_check(OceanSurfaceMaterialScript.create(false).render_priority < sail_material.render_priority, "ocean draws before the transparent sail canopy")
	SailSurfaceMaterialScript.update_state(sail_material, 0.82, 0.74, 0.28)
	_check(is_equal_approx(float(sail_material.get_shader_parameter("wind_pressure")), 0.82), "sail camber follows supplied wind pressure")
	_check(is_equal_approx(float(sail_material.get_shader_parameter("gust_strength")), 0.74), "sail flutter follows supplied gust strength")
	_check("VERTEX.x +=" in sail_material.shader.code and "sheet_tension" in sail_material.shader.code, "sail shader deforms only presentation vertices")
	SailSurfaceMaterialScript.apply_reduced_motion(sail_material, true)
	_check(float(sail_material.get_shader_parameter("motion_scale")) < 0.3, "reduced motion sharply limits sail deformation")
	var sail_pack := _texture_pack()
	SailSurfaceMaterialScript.apply_texture_pack(sail_material, sail_pack)
	_check(sail_material.get_shader_parameter("basecolor_texture") == sail_pack.textures.basecolor and bool(sail_material.get_shader_parameter("has_basecolor_texture")), "sail shader receives the hero basecolor map")
	_check(sail_material.get_shader_parameter("normal_texture") == sail_pack.textures.normal and bool(sail_material.get_shader_parameter("has_normal_texture")), "sail shader receives the hero normal map")
	_check(sail_material.get_shader_parameter("orm_texture") == sail_pack.textures.orm and bool(sail_material.get_shader_parameter("has_orm_texture")), "sail shader receives the packed ORM map")
	_check(sail_material.get_shader_parameter("customization_texture") == sail_pack.textures.customization and bool(sail_material.get_shader_parameter("has_customization_texture")), "sail shader receives the livery customization mask")
	_check(sail_material.get_shader_parameter("condition_texture") == sail_pack.textures.condition and bool(sail_material.get_shader_parameter("has_condition_texture")), "sail shader receives the equipment condition mask")
	SailSurfaceMaterialScript.apply_style(sail_material, Color("a36fe5"), 0.34, 0.18)
	var livery_before_condition: Color = sail_material.get_shader_parameter("sail_color")
	SailSurfaceMaterialScript.apply_equipment_condition(sail_material, {"wetness": 1.4, "salt": 0.42, "sun_fade": 0.31, "abrasion": -1.0})
	var sail_condition: Vector4 = sail_material.get_shader_parameter("equipment_condition")
	_check(sail_condition.is_equal_approx(Vector4(1.0, 0.42, 0.31, 0.0)), "sail condition API clamps provider-neutral equipment wear")
	_check((sail_material.get_shader_parameter("sail_color") as Color).is_equal_approx(livery_before_condition), "condition updates preserve the selected sail livery")
	var sail_shader_code: String = sail_material.shader.code
	_check("basecolor_texture" in sail_shader_code and "normal_texture" in sail_shader_code and "orm_texture" in sail_shader_code and "customization_texture" in sail_shader_code and "condition_texture" in sail_shader_code, "sail shader samples every shipping texture-map role")
	var sail_normal_strength: Variant = sail_material.get_shader_parameter("normal_strength")
	_check(sail_normal_strength is float and float(sail_normal_strength) > 0.0 and float(sail_normal_strength) <= 0.25, "sail fabric normal detail stays shallow enough to avoid false shadow bands")
	_check("sail_design(sail_position" in sail_shader_code and "panel_seam" in sail_shader_code, "sail panels are colour-blocked procedurally in sail space")
	_check("equipment_condition.w * coverage.b" in sail_shader_code and "equipment_condition.z" in sail_shader_code, "sail condition mask follows R wetness, G salt, B abrasion while sun fade stays global")
	_check("BACKLIGHT" in sail_shader_code and "ALPHA =" in sail_shader_code and "cull_disabled" in sail_shader_code, "sail shader renders two-sided, backlit, transparent film")

	var ocean := OceanSurfaceMaterialScript.create(false)
	_check(ocean is ShaderMaterial and ocean.shader != null, "ocean factory creates a shader material")
	var ocean_mesh := MeshInstance3D.new()
	ocean_mesh.name = "OceanShaderCompileProbe"
	ocean_mesh.mesh = PlaneMesh.new()
	ocean_mesh.material_override = ocean
	root.add_child(ocean_mesh)
	await process_frame
	_check(ocean.get_shader_parameter("shallow_color") != null, "ocean exposes shallow_color for StyleDirector")
	_check(ocean.get_shader_parameter("deep_color") != null, "ocean exposes deep_color for StyleDirector")
	_check(is_zero_approx(float(ocean.get_shader_parameter("wave_gain"))), "ocean starts on exact flat water")
	_check("wave_0" in ocean.shader.code, "ocean accepts shared wave coefficients")
	_check(ocean.get_shader_parameter("foam_strength") != null, "ocean exposes crest foam control")
	_check(ocean.get_shader_parameter("specular_strength") != null, "ocean exposes sun glint control")
	_check(ocean.get_shader_parameter("shore_foam_width") != null, "ocean exposes shoreline foam width")
	_check(ocean.get_shader_parameter("shore_foam_strength") != null, "ocean exposes shoreline foam intensity")
	var shader_code: String = ocean.shader.code
	_check("NORMAL = normalize" in shader_code, "ocean reconstructs normals from displacement")
	_check("fresnel" in shader_code and "sun_glint" in shader_code, "ocean includes Fresnel and sun glint")
	_check("hint_depth_texture" in shader_code and "INV_PROJECTION_MATRIX" in shader_code, "shore foam reconstructs scene depth")
	_check("water_to_scene" in shader_code and "shoreline" in shader_code, "shore foam responds to shallow geometry intersections")
	_check("wave_world_position" in shader_code, "shore foam breakup remains anchored in world space")
	OceanSurfaceMaterialScript.apply_reduced_motion(ocean, true)
	_check(is_zero_approx(float(ocean.get_shader_parameter("wave_gain"))), "reduced motion preserves physical displacement")
	_check(is_equal_approx(float(ocean.get_shader_parameter("shore_flow_speed")), 0.10), "reduced motion slows shoreline foam flow")

	settings.set_art_style(int(original.art_style))
	settings.set_graphics_quality(int(original.graphics_quality))
	settings.set_kit(Kit.from_dict(original))
	settings.set_reduced_motion(bool(original.reduced_motion))
	ocean_mesh.queue_free()
	player.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS graphics_fx_test")
	quit(_failures)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)

func _texture_pack() -> Dictionary:
	return {
		"availability": "complete",
		"textures": {
			"basecolor": GradientTexture2D.new(),
			"normal": GradientTexture2D.new(),
			"orm": GradientTexture2D.new(),
			"customization": GradientTexture2D.new(),
			"condition": GradientTexture2D.new(),
		},
	}

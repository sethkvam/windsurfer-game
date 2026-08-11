class_name WindSurfer
extends CharacterBody3D

const BoardVFXScript := preload("res://player/board_vfx.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
const HERO_ASSET_PATH := "res://assets/models/windsurfer_hero.glb"

## Complete windsurfer controller: SI-unit force integration, authored hero
## with procedural fallback, water handling, VFX, camera, and telemetry.

var wind_field: WindField
var simulation_time := 0.0
var sail_sheet_angle := 0.66
var boost_charge := 1.0
var heel_angle := 0.0
var is_airborne := false

var _spawn_transform := Transform3D.IDENTITY
var _visual_root: Node3D
var _sail_pivot: Node3D
var _camera_rig: SpringFollowCamera
var _board_vfx: Node3D
var _sail_surface_material: ShaderMaterial
var _visual_wind_pressure := 0.0
var _visual_gust_strength := 0.0
var _last_gust_factor := 0.0
var _last_aero := {}
var _last_hydro := {}
var _landing_air_time := 0.0
var _owns_wind_field := false
var _uses_authored_visuals := false

const WATER_RIDE_HEIGHT := 0.52
const MAX_HEEL_RAD := deg_to_rad(31.0)
const MAX_SHEET_RAD := deg_to_rad(76.0)
const MIN_SHEET_RAD := deg_to_rad(9.0)

func configure(source_wind_field: WindField) -> void:
	wind_field = source_wind_field

func _ready() -> void:
	_spawn_transform = global_transform
	if wind_field == null:
		wind_field = WindField.new()
		wind_field.name = "FallbackWindField"
		add_child(wind_field)
		_owns_wind_field = true
	_build_collision()
	_build_visual_rig()
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and not settings.settings_changed.is_connected(_on_visual_settings_changed):
		settings.settings_changed.connect(_on_visual_settings_changed)
	_board_vfx = BoardVFXScript.new()
	_board_vfx.name = "BoardVFX"
	add_child(_board_vfx)
	_board_vfx.configure(self)
	_camera_rig = SpringFollowCamera.new()
	_camera_rig.name = "SpringFollowCamera"
	_camera_rig.configure(self)
	add_child(_camera_rig)
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	add_to_group("player")

func _physics_process(delta: float) -> void:
	simulation_time += delta
	if Input.is_action_just_pressed("reset_board"):
		reset_to_spawn()
		return

	var tuning: Dictionary = _get_sailing_tuning()
	var steering := Input.get_axis("steer_left", "steer_right")
	var sheet_input := Input.get_axis("sail_in", "sail_out")
	var on_water := global_position.y <= GameConfig.WATER_LEVEL + WATER_RIDE_HEIGHT + 0.18 and velocity.y <= 1.0
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var turn_authority := clampf(0.35 + horizontal_speed / 8.0, 0.35, 1.0)
	var air_control := 0.34 if not on_water else 1.0
	rotate_y(-steering * GameConfig.BOARD_TURN_RATE * turn_authority * air_control * delta)

	var board_forward := -global_transform.basis.z.normalized()
	var board_right := global_transform.basis.x.normalized()
	var wind_sample := wind_field.sample_at(global_position, simulation_time)
	var gust_response: float = float(tuning.gust_response)
	var effective_wind := wind_sample.base_velocity + (wind_sample.gust_velocity + wind_sample.turbulence_velocity) * gust_response
	var apparent := effective_wind - velocity
	_update_sail_trim(sheet_input, apparent, board_forward, board_right, float(tuning.auto_trim), delta)
	var sail_chord := board_forward.rotated(Vector3.UP, _signed_sheet_angle(apparent, board_right))
	_last_aero = SailingPhysics.aerodynamic_forces(
		apparent,
		wind_sample.velocity,
		board_forward,
		sail_chord,
		GameConfig.SAIL_AREA_M2,
		float(tuning.no_go_softening)
	)
	_last_hydro = SailingPhysics.hydrodynamic_forces(
		velocity,
		board_forward,
		GameConfig.PLANING_THRESHOLD_MPS,
		float(tuning.drag_scale),
		lerpf(1.0, 1.45, float(tuning.stability_assist))
	)

	var net_force: Vector3 = _last_aero.force + _last_hydro.force
	var boost_active := Input.is_action_pressed("boost") and boost_charge > 0.0 and on_water
	if boost_active:
		net_force += board_forward * GameConfig.BOOST_FORCE_NEWTONS
		boost_charge = maxf(0.0, boost_charge - delta * 0.24)
	else:
		boost_charge = minf(1.0, boost_charge + delta * 0.085)

	velocity.x += net_force.x / GameConfig.TOTAL_MASS_KG * delta
	velocity.z += net_force.z / GameConfig.TOTAL_MASS_KG * delta
	_limit_horizontal_speed()
	_integrate_vertical(delta, on_water)
	_update_heel(delta, board_right, float(tuning.stability_assist), on_water)
	move_and_slide()
	_update_presentation(delta, apparent, wind_sample.gust_factor)
	if _board_vfx != null:
		_board_vfx.update_from_state(
			Vector2(velocity.x, velocity.z).length(),
			float(_last_hydro.get("planing_factor", 0.0)),
			boost_active,
			is_airborne,
			delta
		)
	_emit_wind_events(wind_sample)
	_emit_telemetry(wind_sample, apparent)

func _update_sail_trim(input_axis: float, apparent: Vector3, forward: Vector3, right: Vector3, auto_trim: float, delta: float) -> void:
	sail_sheet_angle = clampf(sail_sheet_angle + input_axis * GameConfig.SAIL_TRIM_RATE * delta, MIN_SHEET_RAD, MAX_SHEET_RAD)
	if auto_trim <= 0.001 or apparent.length_squared() < 0.1:
		return
	var incoming := -Vector3(apparent.x, 0.0, apparent.z).normalized()
	var wind_angle := absf(forward.signed_angle_to(incoming, Vector3.UP))
	var target := clampf(wind_angle * 0.48, MIN_SHEET_RAD, MAX_SHEET_RAD)
	var assist_weight := 1.0 - exp(-auto_trim * 2.4 * delta)
	sail_sheet_angle = lerpf(sail_sheet_angle, target, assist_weight)

func _signed_sheet_angle(apparent: Vector3, board_right: Vector3) -> float:
	var incoming := -Vector3(apparent.x, 0.0, apparent.z)
	var tack_sign := -signf(incoming.dot(board_right))
	if is_zero_approx(tack_sign):
		tack_sign = 1.0
	return sail_sheet_angle * tack_sign

func _integrate_vertical(delta: float, on_water: bool) -> void:
	if Input.is_action_just_pressed("jump") and on_water:
		velocity.y = GameConfig.JUMP_IMPULSE_MPS * (0.82 + 0.18 * float(_last_hydro.get("planing_factor", 0.0)))
		is_airborne = true
		_landing_air_time = 0.0
		_emit_event("jump_started")
	elif on_water and velocity.y <= 0.2:
		if is_airborne and _landing_air_time > 0.16:
			var score := int(round(_landing_air_time * 180.0 + velocity.length() * 7.0))
			_emit_event("landing_scored", ["Clean landing", score])
		is_airborne = false
		var height_error := GameConfig.WATER_LEVEL + WATER_RIDE_HEIGHT - global_position.y
		velocity.y += height_error * 22.0 * delta
		velocity.y *= exp(-8.5 * delta)
	else:
		is_airborne = true
		_landing_air_time += delta
		velocity.y -= GameConfig.GRAVITY * delta

func _update_heel(delta: float, board_right: Vector3, stability_assist: float, on_water: bool) -> void:
	var lateral_sail_force: float = _last_aero.force.dot(board_right)
	var raw_target := clampf(-lateral_sail_force / 980.0, -1.0, 1.0) * MAX_HEEL_RAD
	var target := raw_target * lerpf(1.0, 0.38, stability_assist)
	if not on_water:
		target += Input.get_axis("steer_left", "steer_right") * deg_to_rad(9.0)
	heel_angle = lerpf(heel_angle, target, 1.0 - exp(-5.2 * delta))

func _limit_horizontal_speed() -> void:
	var horizontal := Vector2(velocity.x, velocity.z)
	if horizontal.length() > GameConfig.MAX_SAFE_SPEED_MPS:
		horizontal = horizontal.normalized() * GameConfig.MAX_SAFE_SPEED_MPS
		velocity.x = horizontal.x
		velocity.z = horizontal.y

func _update_presentation(delta: float, apparent: Vector3, gust_factor: float) -> void:
	if _visual_root == null:
		return
	_visual_root.rotation.z = lerpf(_visual_root.rotation.z, heel_angle, 1.0 - exp(-8.0 * delta))
	if _sail_pivot != null:
		_sail_pivot.rotation.y = lerpf(_sail_pivot.rotation.y, _signed_sheet_angle(apparent, global_transform.basis.x), 1.0 - exp(-10.0 * delta))
		_sail_pivot.rotation.z = -heel_angle * 0.22
	if _sail_surface_material != null:
		var force_pressure := Vector3(_last_aero.get("force", Vector3.ZERO)).length() / 1150.0
		var target_pressure := clampf(maxf(apparent.length() / 18.0, force_pressure), 0.0, 1.0)
		_visual_wind_pressure = lerpf(_visual_wind_pressure, target_pressure, 1.0 - exp(-4.8 * delta))
		_visual_gust_strength = lerpf(_visual_gust_strength, gust_factor, 1.0 - exp(-7.2 * delta))
		var sheet_tension := 1.0 - inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sail_sheet_angle)
		SailSurfaceMaterialScript.update_state(
			_sail_surface_material,
			_visual_wind_pressure,
			_visual_gust_strength,
			sheet_tension
		)

func _emit_wind_events(sample: WindSample) -> void:
	if sample.gust_factor > 0.72 and _last_gust_factor <= 0.72:
		_emit_event("gust_arrived", [sample.gust_factor, sample.direction()])
	_last_gust_factor = sample.gust_factor

func _emit_telemetry(sample: WindSample, apparent: Vector3) -> void:
	var speed_mps := Vector2(velocity.x, velocity.z).length()
	var data := sample.as_telemetry()
	data.merge({
		"speed_mps": speed_mps,
		"speed_knots": speed_mps * 1.943844,
		"apparent_wind_mps": apparent.length(),
		"apparent_wind_vector": apparent,
		"heading_degrees": wrapf(rad_to_deg(rotation.y), 0.0, 360.0),
		"heading_radians": rotation.y,
		"sail_trim": inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sail_sheet_angle),
		"sail_trim_degrees": rad_to_deg(sail_sheet_angle),
		"drive_force_n": maxf(0.0, Vector3(_last_aero.get("force", Vector3.ZERO)).dot(-global_transform.basis.z)),
		"angle_of_attack_degrees": rad_to_deg(float(_last_aero.get("angle_of_attack_rad", 0.0))),
		"lift_coefficient": float(_last_aero.get("lift_coefficient", 0.0)),
		"drag_coefficient": float(_last_aero.get("drag_coefficient", 0.0)),
		"no_go_efficiency": float(_last_aero.get("no_go_efficiency", 0.0)),
		"stalled": bool(_last_aero.get("stalled", false)),
		"planing_factor": float(_last_hydro.get("planing_factor", 0.0)),
		"leeway_degrees": rad_to_deg(float(_last_hydro.get("leeway_angle_rad", 0.0))),
		"heel_degrees": rad_to_deg(heel_angle),
		"airborne": is_airborne,
		"boost_charge": boost_charge,
	})
	_emit_event("telemetry_updated", [data])

func reset_to_spawn() -> void:
	global_transform = _spawn_transform
	velocity = Vector3.ZERO
	sail_sheet_angle = 0.66
	boost_charge = 1.0
	heel_angle = 0.0
	is_airborne = false
	_landing_air_time = 0.0
	_emit_event("run_reset")

func set_spawn_transform(value: Transform3D) -> void:
	_spawn_transform = value

func uses_authored_visuals() -> bool:
	return _uses_authored_visuals

func get_sail_surface_material() -> ShaderMaterial:
	return _sail_surface_material

func _get_sailing_tuning() -> Dictionary:
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and settings.has_method("get_sailing_tuning"):
		return settings.call("get_sailing_tuning")
	return {
		"auto_trim": 0.32,
		"stability_assist": 0.32,
		"no_go_softening": 0.12,
		"gust_response": 0.92,
		"drag_scale": 1.0,
	}

func _emit_event(signal_name: StringName, arguments: Array = []) -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events != null and events.has_signal(signal_name):
		var runtime_signal: Signal = events.get(signal_name)
		runtime_signal.emit.callv(arguments)

func _build_collision() -> void:
	var collision := CollisionShape3D.new()
	collision.name = "BoardCollision"
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.05, 0.30, 3.55)
	collision.shape = shape
	collision.position.y = -0.08
	add_child(collision)

func _build_visual_rig() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRig"
	add_child(_visual_root)
	if _try_build_authored_rig():
		return
	_build_procedural_rig()

func _try_build_authored_rig() -> bool:
	if not ResourceLoader.exists(HERO_ASSET_PATH):
		return false
	var packed := load(HERO_ASSET_PATH) as PackedScene
	if packed == null:
		return false
	var hero := packed.instantiate()
	hero.name = "AuthoredWindsurferHero"
	_visual_root.add_child(hero)
	_sail_pivot = hero.find_child("SailRig", true, false) as Node3D
	if _sail_pivot == null:
		_visual_root.remove_child(hero)
		hero.free()
		return false
	_mark_imported_hero(hero)
	hero.add_to_group("blender_authored_art")
	_uses_authored_visuals = true
	return true

func _mark_imported_hero(root_node: Node) -> void:
	var nodes: Array[Node] = [root_node]
	var cursor := 0
	while cursor < nodes.size():
		var current := nodes[cursor]
		for child in current.get_children():
			nodes.append(child)
		if current is GeometryInstance3D:
			var lower_name := current.name.to_lower()
			var role := ""
			if "sail" in lower_name or "mast" in lower_name or "boom" in lower_name:
				role = "sail"
			elif "board" in lower_name or "fin" in lower_name or "strap" in lower_name:
				role = "board"
			if not role.is_empty():
				current.set_meta("style_role", role)
				current.add_to_group("style_" + role)
			if current is MeshInstance3D and "sailcanopy" in lower_name:
				_attach_sail_surface(current as MeshInstance3D)
		cursor += 1

func _build_procedural_rig() -> void:

	var board_mesh := SphereMesh.new()
	board_mesh.radius = 1.0
	board_mesh.height = 2.0
	board_mesh.radial_segments = 24
	board_mesh.rings = 10
	var board := _mesh_instance("Board", board_mesh, Color("f2e8c7"), "board")
	board.scale = Vector3(0.58, 0.13, 1.92)
	board.position.y = -0.04
	_visual_root.add_child(board)

	_sail_pivot = Node3D.new()
	_sail_pivot.name = "SailPivot"
	_sail_pivot.position = Vector3(0.0, 0.04, -0.28)
	_visual_root.add_child(_sail_pivot)
	_add_cylinder(_sail_pivot, "Mast", Vector3(0.0, 0.0, 0.0), Vector3(0.0, 4.25, 0.0), 0.045, Color("313944"), "sail")
	_add_cylinder(_sail_pivot, "Boom", Vector3(0.0, 2.15, 0.02), Vector3(0.0, 2.3, -1.32), 0.035, Color("343b42"), "sail")
	var sail := _mesh_instance("SailCanopy", _make_sail_mesh(), Color("ed6849"), "sail")
	_sail_pivot.add_child(sail)
	_attach_sail_surface(sail)

	var rider := Node3D.new()
	rider.name = "Rider"
	rider.position = Vector3(0.0, 0.24, 0.50)
	_visual_root.add_child(rider)
	_add_cylinder(rider, "Torso", Vector3(0.0, 0.72, 0.0), Vector3(0.0, 1.72, -0.18), 0.19, Color("223b55"), "board")
	_add_cylinder(rider, "LeftLeg", Vector3(-0.18, 0.1, 0.25), Vector3(-0.14, 0.78, 0.0), 0.075, Color("2b3038"), "board")
	_add_cylinder(rider, "RightLeg", Vector3(0.18, 0.1, 0.25), Vector3(0.14, 0.78, 0.0), 0.075, Color("2b3038"), "board")
	_add_cylinder(rider, "LeftArm", Vector3(-0.16, 1.42, -0.1), Vector3(-0.08, 1.28, -0.72), 0.055, Color("d0a47d"), "board")
	_add_cylinder(rider, "RightArm", Vector3(0.16, 1.42, -0.1), Vector3(0.08, 1.43, -0.65), 0.055, Color("d0a47d"), "board")
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.16
	head_mesh.height = 0.32
	var head := _mesh_instance("RiderHead", head_mesh, Color("d0a47d"), "board")
	head.position = Vector3(0.0, 1.95, -0.23)
	rider.add_child(head)

func _mesh_instance(node_name: String, mesh: Mesh, color: Color, style_role: String) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.set_meta("style_role", style_role)
	instance.add_to_group("style_" + style_role)
	return instance

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.58
	return material

func _add_cylinder(parent: Node3D, node_name: String, start: Vector3, finish: Vector3, radius: float, color: Color, style_role: String) -> void:
	var direction := finish - start
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = direction.length()
	mesh.radial_segments = 10
	var instance := _mesh_instance(node_name, mesh, color, style_role)
	instance.position = (start + finish) * 0.5
	instance.basis = Basis(Quaternion(Vector3.UP, direction.normalized()))
	parent.add_child(instance)

func _make_sail_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array([
		Vector3(0.02, 0.18, -0.02),
		Vector3(0.02, 4.05, -0.02),
		Vector3(0.02, 0.72, -2.18),
	])
	var normals := PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
	var uvs := PackedVector2Array([Vector2(0.0, 1.0), Vector2(0.0, 0.0), Vector2(1.0, 1.0)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var sail_material := _material(Color("ed6849"))
	sail_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	sail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sail_material.albedo_color.a = 0.93
	result.surface_set_material(0, sail_material)
	return result

func _attach_sail_surface(sail: MeshInstance3D) -> void:
	var settings := get_node_or_null("/root/GameSettings")
	_sail_surface_material = SailSurfaceMaterialScript.create(
		bool(settings.reduced_motion) if settings != null else false
	)
	sail.material_override = _sail_surface_material
	sail.set_meta("wind_deformed_sail", true)

func _on_visual_settings_changed(snapshot: Dictionary) -> void:
	SailSurfaceMaterialScript.apply_reduced_motion(
		_sail_surface_material,
		bool(snapshot.get("reduced_motion", false))
	)

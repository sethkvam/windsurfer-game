extends "res://tests/test_case.gd"

const RiderCustomizationScript := preload("res://player/rider_customization.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var root := Node3D.new()
	root.name = "CustomizationRoot"
	root.transform = Transform3D(Basis.IDENTITY.scaled(Vector3(1.2, 0.9, 1.1)), Vector3(2.0, 3.0, -4.0))
	root.add_to_group("presentation_root")
	root.set_meta("keep_me", "unchanged")
	var rider := Node3D.new()
	rider.name = "Rider"
	root.add_child(rider)
	var wet_source := _material("RiderWetsuit", Color("253b50"))
	var vest_source := _material("RiderImpactVest", Color("2d5267"))
	var skin_source := _material("RiderSkin", Color("b87951"))
	var helmet_source := _material("RiderHelmet", Color("f5b544"))
	var torso := _mesh("RiderTorso", vest_source)
	var leg := _mesh("RiderLeftThigh", wet_source)
	var arm := _mesh("RiderLeftUpperArm", wet_source)
	var head := _mesh("RiderHead", skin_source)
	var hand := _mesh("RiderLeftHand", skin_source)
	var helmet := _mesh("RiderHelmet", helmet_source)
	var procedural_torso := _mesh("Torso", _material("FallbackTorso", Color("1f3549")))
	var procedural_leg := _mesh("LeftLeg", _material("FallbackLeg", Color("172d40")))
	for mesh in [torso, leg, arm, head, hand, helmet, procedural_torso, procedural_leg]:
		rider.add_child(mesh)
	var board := _mesh("BoardRailAccentPort", _material("BoardRailAccentPaint", Color("d4d8d3")))
	var sail := _mesh("SailCanopy", _material("SailPanelCoral", Color("ec654b")))
	root.add_child(board)
	root.add_child(sail)
	var collision := CollisionShape3D.new()
	collision.name = "GameplayCollision"
	var collision_shape := BoxShape3D.new()
	collision_shape.size = Vector3(1.0, 2.0, 3.0)
	collision.shape = collision_shape
	collision.position = Vector3(0.0, -0.25, 0.5)
	root.add_child(collision)
	var root_transform := root.transform
	var collision_transform := collision.transform
	var root_groups := root.get_groups()

	var outfit_colors: Array[Color] = []
	for outfit_index in 4:
		var diagnostics := RiderCustomizationScript.apply_to_root(root, _snapshot({"outfit_style": outfit_index}))
		var color := _surface_color(arm)
		outfit_colors.append(color)
		_check(diagnostics.outfit_name == ["Ocean Pro", "Sunset Heat", "Storm Tech", "Retro Wave"][outfit_index], "diagnostics report outfit selection %d" % outfit_index)
		_check(diagnostics.rider_meshes_styled == 8 and diagnostics.helmet_meshes == 1, "diagnostics count only rider semantic meshes")
	_check_all_distinct(outfit_colors, "all four outfit palettes restyle the wetsuit differently")
	_check(RiderCustomizationScript.classify_rider_mesh(procedural_torso) == "wetsuit_primary" and RiderCustomizationScript.classify_rider_mesh(procedural_leg) == "wetsuit_secondary", "procedural rider body semantics are classified")
	_check(board.get_surface_override_material(0) == null and sail.get_surface_override_material(0) == null, "rider pass leaves board and sail mesh materials untouched")

	RiderCustomizationScript.apply_to_root(root, _snapshot({"helmet_style": 3}))
	_check(not helmet.visible and head.visible, "No helmet hides only helmet meshes")
	RiderCustomizationScript.apply_to_root(root, _snapshot({"helmet_style": 1}))
	var aqua_helmet := _surface_color(helmet)
	_check(helmet.visible, "cycling back from No helmet reliably restores helmet visibility")
	RiderCustomizationScript.apply_to_root(root, _snapshot({"helmet_style": 2}))
	_check(not _surface_color(helmet).is_equal_approx(aqua_helmet), "helmet styles use distinct colours")

	var skin_colors: Array[Color] = []
	for skin_index in 4:
		RiderCustomizationScript.apply_to_root(root, _snapshot({"skin_tone": skin_index}))
		var styled_skin := head.get_surface_override_material(0) as StandardMaterial3D
		skin_colors.append(styled_skin.albedo_color)
		_check(styled_skin.metallic == 0.0 and not styled_skin.emission_enabled and styled_skin.roughness >= 0.38, "skin tone %d has a non-emissive, non-metallic PBR response" % skin_index)
	_check_all_distinct(skin_colors, "all four skin-tone palettes differ")
	_check(_surface_color(head).is_equal_approx(_surface_color(hand)), "head and hands share the selected skin tone")

	var first_arm := _surface_color(arm)
	var first_arm_texture := (arm.get_surface_override_material(0) as StandardMaterial3D).albedo_texture
	RiderCustomizationScript.apply_to_root(root, _snapshot({"outfit_style": 3}))
	var retro_arm := _surface_color(arm)
	RiderCustomizationScript.apply_to_root(root, _snapshot({"outfit_style": 0}))
	RiderCustomizationScript.apply_to_root(root, _snapshot({"outfit_style": 3}))
	_check(_surface_color(arm).is_equal_approx(retro_arm), "repeated rider application retints from an immutable baseline without drift")
	# Colour stays material-driven: authored albedo is kept (no analytic atlas
	# art), while shared baked rider detail supplies the normal map.
	var baked_normal: String = RiderCustomizationScript.RIDER_DETAIL_MAPS.normal
	var styled_arm := arm.get_surface_override_material(0) as StandardMaterial3D
	_check(first_arm_texture == wet_source.albedo_texture and styled_arm.normal_texture != null and styled_arm.normal_texture.resource_path == baked_normal, "rider keeps authored colour art and uses the baked detail normal map")
	_check(wet_source.albedo_color.is_equal_approx(Color("253b50")) and is_equal_approx(wet_source.roughness, 0.57) and vest_source.albedo_color.is_equal_approx(Color("2d5267")), "source rider materials remain unchanged")
	_check(not first_arm.is_equal_approx(retro_arm), "outfit changes are visibly material")

	var base_profile := {
		"board": Color(0.24, 0.41, 0.58, 0.37),
		"sail": Color(0.69, 0.31, 0.24, 0.71),
		"roughness": 0.46,
		"nested": {"untouched": true},
	}
	var board_liveries: Array[Color] = []
	var sail_liveries: Array[Color] = []
	for livery_index in 4:
		var customized := RiderCustomizationScript.customize_profile(base_profile, _snapshot({"board_livery": livery_index, "sail_livery": livery_index}))
		board_liveries.append(customized.board)
		sail_liveries.append(customized.sail)
		_check(is_equal_approx(customized.board.a, base_profile.board.a) and is_equal_approx(customized.sail.a, base_profile.sail.a), "livery %d preserves profile alpha" % livery_index)
	_check_all_distinct(board_liveries, "all four board liveries differ")
	_check_all_distinct(sail_liveries, "all four sail liveries differ")
	_check(base_profile.board.is_equal_approx(Color(0.24, 0.41, 0.58, 0.37)) and base_profile.sail.is_equal_approx(Color(0.69, 0.31, 0.24, 0.71)) and base_profile.nested.untouched, "customize_profile never mutates its input")
	var alternate_style_profile := base_profile.duplicate(true)
	alternate_style_profile.board = Color(0.76, 0.63, 0.36, 0.37)
	alternate_style_profile.sail = Color(0.16, 0.54, 0.72, 0.71)
	var styled_a := RiderCustomizationScript.customize_profile(base_profile, _snapshot({"board_livery": 1, "sail_livery": 1}))
	var styled_b := RiderCustomizationScript.customize_profile(alternate_style_profile, _snapshot({"board_livery": 1, "sail_livery": 1}))
	_check(not styled_a.board.is_equal_approx(styled_b.board) and not styled_a.sail.is_equal_approx(styled_b.sail), "liveries blend with, rather than replace, each art profile")

	var texture_pack := _texture_pack()
	var packed_diagnostics := RiderCustomizationScript.apply_texture_pack_to_root(root, _snapshot({"outfit_style": 1}), texture_pack, {})
	var packed_arm := arm.get_surface_override_material(0) as StandardMaterial3D
	_check(packed_diagnostics.rider_meshes_styled == 8 and packed_arm.albedo_texture == wet_source.albedo_texture and packed_arm.normal_texture != texture_pack.textures.normal, "explicit hero rider pack styles only rider meshes without printing atlas art")
	_check(not packed_arm.detail_enabled, "outfit colours come from garment materials, not an analytic mask")
	_check_garment_surfaces()
	var dry_arm_color := packed_arm.albedo_color
	var dry_arm_roughness := packed_arm.roughness
	RiderCustomizationScript.apply_texture_pack_to_root(root, _snapshot({"outfit_style": 1}), texture_pack, {"wetness": 1.0})
	var wet_arm := arm.get_surface_override_material(0) as StandardMaterial3D
	_check(wet_arm.albedo_color.get_luminance() < dry_arm_color.get_luminance() and wet_arm.roughness < dry_arm_roughness, "rider equipment wetness is visibly monotonic")
	var first_packed_wet := wet_arm.albedo_color
	RiderCustomizationScript.apply_texture_pack_to_root(root, _snapshot({"outfit_style": 1}), texture_pack, {"wetness": 1.0})
	_check((arm.get_surface_override_material(0) as StandardMaterial3D).albedo_color.is_equal_approx(first_packed_wet), "rider condition updates do not accumulate tint drift")
	_check(board.get_surface_override_material(0) == null and sail.get_surface_override_material(0) == null, "textured rider pass still leaves board and sail ownership untouched")

	_check(root.transform.is_equal_approx(root_transform) and collision.transform.is_equal_approx(collision_transform), "cosmetics leave gameplay transforms untouched")
	_check(root.get_groups() == root_groups and root.get_meta("keep_me") == "unchanged" and collision.shape == collision_shape, "cosmetics leave groups, metadata, and collision-like nodes untouched")
	root.free()
	if _failures == 0:
		print("PASS rider_customization_test")
	quit(_failures)

## Multi-material garments (board shorts over wetsuit leggings) take a distinct
## outfit colour per surface.
func _check_garment_surfaces() -> void:
	var holder := Node3D.new()
	holder.name = "Rider"
	var mesh := ArrayMesh.new()
	var box := BoxMesh.new()
	for material in [_material("RiderWetsuit", Color("253b50")), _material("RiderBoardShorts", Color("1d5d7a"))]:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.get_mesh_arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	var thigh := MeshInstance3D.new()
	thigh.name = "RiderRightThigh"
	thigh.mesh = mesh
	holder.add_child(thigh)
	var diagnostics := RiderCustomizationScript.apply_to_root(holder, _snapshot({"outfit_style": 1}))
	var leggings := (thigh.get_surface_override_material(0) as StandardMaterial3D).albedo_color
	var shorts := (thigh.get_surface_override_material(1) as StandardMaterial3D).albedo_color
	_check(diagnostics.rider_meshes_styled == 1 and not leggings.is_equal_approx(shorts), "garment surfaces take distinct outfit colours")
	for surface_index in mesh.get_surface_count():
		thigh.set_surface_override_material(surface_index, null)
	holder.free()

func _mesh(node_name: String, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	return instance

func _material(resource_name: String, color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = resource_name
	material.albedo_color = color
	material.roughness = 0.57
	material.metallic = 0.04
	material.albedo_texture = GradientTexture2D.new()
	material.normal_texture = GradientTexture2D.new()
	return material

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

func _snapshot(overrides: Dictionary) -> Dictionary:
	var snapshot := {
		"outfit_style": 0,
		"outfit_name": "Ocean Pro",
		"helmet_style": 0,
		"helmet_name": "Solar",
		"skin_tone": 1,
		"skin_tone_name": "Warm",
		"board_livery": 0,
		"sail_livery": 0,
	}
	for key in overrides:
		snapshot[key] = overrides[key]
	if overrides.has("outfit_style"):
		snapshot.outfit_name = ["Ocean Pro", "Sunset Heat", "Storm Tech", "Retro Wave"][int(snapshot.outfit_style)]
	if overrides.has("helmet_style"):
		snapshot.helmet_name = ["Solar", "Aqua", "Carbon", "No helmet"][int(snapshot.helmet_style)]
	if overrides.has("skin_tone"):
		snapshot.skin_tone_name = ["Deep", "Warm", "Tan", "Light"][int(snapshot.skin_tone)]
	return snapshot

func _surface_color(mesh_instance: MeshInstance3D) -> Color:
	return (mesh_instance.get_surface_override_material(0) as StandardMaterial3D).albedo_color

func _check_all_distinct(colors: Array[Color], message: String) -> void:
	var distinct := true
	for first in colors.size():
		for second in range(first + 1, colors.size()):
			if colors[first].is_equal_approx(colors[second]):
				distinct = false
	_check(distinct, message)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)

extends "res://tests/test_case.gd"

const BoardSurfaceMaterialScript := preload("res://player/board_surface_material.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var shell_source := _material("BoardShell", Color("d9d2bf"), 0.47, 0.04)
	var deck_source := _material("BoardDeckGrip_EVA", Color("2d3032"), 0.84, 0.0)
	var fin_source := _material("BoardFinCarbon", Color("151a20"), 0.34, 0.02)
	var mesh := _three_surface_mesh([shell_source, deck_source, fin_source])
	var board := MeshInstance3D.new()
	board.name = "BoardShell"
	board.mesh = mesh
	var broad_override := _material("OldFlattenedOverride", Color("ff00ff"), 0.1, 0.0)
	board.material_override = broad_override

	var coastal := _profile(Color("fff5d6"), 0.78, 0.0)
	_check(BoardSurfaceMaterialScript.apply_style(board, coastal), "styles a multi-surface board mesh")
	_check(board.material_override == null, "clears a broad material override")
	var shell := board.get_surface_override_material(0) as StandardMaterial3D
	var deck := board.get_surface_override_material(1) as StandardMaterial3D
	var fin := board.get_surface_override_material(2) as StandardMaterial3D
	_check(shell != null and deck != null and fin != null, "creates per-surface material overrides")
	_check(shell != deck and deck != fin, "keeps surface materials distinct")
	# Hero gear reads as clean colour blocks: the analytic atlas art is never
	# printed onto board parts, so authored maps stay in place.
	var expected_shell_albedo: Texture2D = shell_source.albedo_texture
	_check(shell.albedo_texture == shell_source.albedo_texture and shell.normal_texture == shell_source.normal_texture, "keeps authored basecolor/normal maps instead of analytic atlas art")
	_check(shell.roughness_texture == shell_source.roughness_texture and shell.metallic_texture == shell_source.metallic_texture and shell.ao_texture == shell_source.ao_texture, "keeps authored PBR channels")
	_check(shell_source.albedo_color.is_equal_approx(Color("d9d2bf")) and is_equal_approx(shell_source.roughness, 0.47) and not shell_source.clearcoat_enabled, "does not mutate the authored shell material")
	_check(BoardSurfaceMaterialScript.classify_surface(board, shell_source) == "composite_shell", "classifies a composite shell")
	var deck_part := _named_board_part("BoardDeckPad")
	var fin_part := _named_board_part("BoardFin")
	_check(BoardSurfaceMaterialScript.classify_surface(deck_part, deck_source) == "eva_deck_pad", "classifies EVA deck padding")
	_check(BoardSurfaceMaterialScript.classify_surface(fin_part, fin_source) == "carbon_fin", "classifies carbon fins")
	_check(shell.clearcoat_enabled and shell.roughness < deck.roughness and fin.albedo_color.get_luminance() < shell.albedo_color.get_luminance(), "uses physically distinct shell, EVA, and carbon finishes")

	var first_shell_color := shell.albedo_color
	var first_shell_texture := shell.albedo_texture
	_check(BoardSurfaceMaterialScript.apply_style(board, coastal), "reapplies a profile")
	var repeated_shell := board.get_surface_override_material(0) as StandardMaterial3D
	_check(repeated_shell != shell and repeated_shell.albedo_color.is_equal_approx(first_shell_color) and repeated_shell.albedo_texture == first_shell_texture, "restyling is idempotent and retains texture identity")

	var storm := _profile(Color("88e7ff"), 0.34, 0.18)
	_check(BoardSurfaceMaterialScript.apply_style(board, storm), "applies a changed profile")
	var storm_shell := board.get_surface_override_material(0) as StandardMaterial3D
	_check(not storm_shell.albedo_color.is_equal_approx(first_shell_color), "a new profile retints the shell")
	_check(storm_shell.albedo_texture == expected_shell_albedo, "a changed profile retains the selected texture identity")
	_check(storm_shell.albedo_color.is_equal_approx(_expected_shell_color(shell_source.albedo_color, Color("88e7ff"))), "new styles retint from the immutable authored baseline")

	var texture_pack := _texture_pack()
	_check(BoardSurfaceMaterialScript.apply_texture_pack(board, storm, texture_pack, {}), "board accepts an explicit hero texture pack")
	var textured_shell := board.get_surface_override_material(0) as StandardMaterial3D
	_check(textured_shell.albedo_texture == shell_source.albedo_texture and textured_shell.normal_texture == shell_source.normal_texture, "hero pack art does not replace authored board maps")
	_check(not textured_shell.detail_enabled, "board parts carry no analytic customization mask")
	var pristine_color := textured_shell.albedo_color
	var pristine_roughness := textured_shell.roughness
	_check(BoardSurfaceMaterialScript.apply_texture_pack(board, storm, texture_pack, {"wetness": 1.0}), "board condition can be updated through the public seam")
	var wet_shell := board.get_surface_override_material(0) as StandardMaterial3D
	_check(wet_shell.albedo_color.get_luminance() < pristine_color.get_luminance() and wet_shell.roughness < pristine_roughness, "wet board condition is visibly monotonic")
	var first_wet_color := wet_shell.albedo_color
	var first_wet_roughness := wet_shell.roughness
	BoardSurfaceMaterialScript.apply_texture_pack(board, storm, texture_pack, {"wetness": 1.0})
	var repeated_wet_shell := board.get_surface_override_material(0) as StandardMaterial3D
	_check(repeated_wet_shell.albedo_color.is_equal_approx(first_wet_color) and is_equal_approx(repeated_wet_shell.roughness, first_wet_roughness), "condition updates remain idempotent without tint drift")
	_check(shell_source.albedo_texture != texture_pack.textures.basecolor and shell_source.albedo_color.is_equal_approx(Color("d9d2bf")), "texture-pack application leaves authored board resources unchanged")

	_check_baked_shell(shell_source)

	for surface_index in mesh.get_surface_count():
		board.set_surface_override_material(surface_index, null)
	board.remove_meta("_board_surface_material_baseline_v1")
	board.free()
	deck_part.free()
	fin_part.free()
	if _failures == 0:
		print("PASS board_surface_material_test")
	quit(_failures)

func _material(resource_name: String, color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = resource_name
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	material.albedo_texture = GradientTexture2D.new()
	material.normal_texture = GradientTexture2D.new()
	material.roughness_texture = GradientTexture2D.new()
	material.metallic_texture = GradientTexture2D.new()
	material.ao_texture = GradientTexture2D.new()
	return material

func _three_surface_mesh(materials: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for surface_index in materials.size():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(float(surface_index), 0.0, 0.0),
			Vector3(float(surface_index) + 0.5, 0.0, 0.0),
			Vector3(float(surface_index), 0.5, 0.0),
		])
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(surface_index, materials[surface_index])
	return mesh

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

## The real shell mesh ("Board") carries baked, UV-mapped deck/bottom art:
## grayscale ink multiplies the livery and the accent mask takes the sail colour.
func _check_baked_shell(shell_source: StandardMaterial3D) -> void:
	var shell_mesh := MeshInstance3D.new()
	shell_mesh.name = "Board"
	shell_mesh.mesh = _three_surface_mesh([shell_source])
	var profile := _profile(Color("fff5d6"), 0.78, 0.0)
	profile["sail_accent"] = Color("ff6256")
	_check(BoardSurfaceMaterialScript.apply_texture_pack(shell_mesh, profile, _texture_pack(), {}), "styles the baked board shell")
	var styled := shell_mesh.get_surface_override_material(0) as StandardMaterial3D
	var maps: Dictionary = BoardSurfaceMaterialScript.SHELL_GRAPHICS_MAPS
	_check(styled.albedo_texture != null and styled.albedo_texture.resource_path == maps.basecolor, "shell uses the baked deck/bottom graphics")
	_check(styled.detail_enabled and styled.detail_mask != null and styled.detail_mask.resource_path == maps.customization, "shell accent graphics use the baked mask")
	var accent := (styled.detail_albedo as ImageTexture).get_image().get_pixel(0, 0)
	_check(accent.is_equal_approx(Color("ff6256")) , "shell accent is the opaque pure sail livery colour")
	_check(styled.ao_texture != null and styled.ao_texture.resource_path == maps.orm, "shell uses baked contact occlusion")
	shell_mesh.set_surface_override_material(0, null)
	shell_mesh.remove_meta("_board_surface_material_baseline_v1")
	shell_mesh.free()

func _named_board_part(node_name: String) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = node_name
	return part

func _profile(board: Color, roughness: float, metallic: float) -> Dictionary:
	return {"board": board, "roughness": roughness, "metallic": metallic}

func _expected_shell_color(authored: Color, board: Color) -> Color:
	var color := authored.lerp(board, 0.90)
	return Color(clampf(color.r, 0.035, 0.94), clampf(color.g, 0.035, 0.94), clampf(color.b, 0.035, 0.94), authored.a)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)

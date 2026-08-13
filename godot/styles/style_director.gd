class_name StyleDirector
extends Node

## Applies art direction and graphics cost to an already-built world. This
## deliberately never reads or writes sailing_realism.

const VisualProfileData := preload("res://styles/visual_profiles.gd")
const GameSettingsData := preload("res://core/game_settings.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
const BoardSurfaceMaterialScript := preload("res://player/board_surface_material.gd")
const RiderCustomizationScript := preload("res://player/rider_customization.gd")

var _world_root: Node
var _additional_roots: Array[Node] = []
var _outline_shader: Shader

func _ready() -> void:
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)

func apply_current_style(world_root: Node) -> void:
	if not is_instance_valid(world_root):
		return
	_world_root = world_root
	var settings := _settings()
	if settings != null:
		_apply_snapshot(settings.snapshot())

func register_presentation_root(presentation_root: Node) -> void:
	if not is_instance_valid(presentation_root) or _additional_roots.has(presentation_root):
		return
	if is_instance_valid(_world_root) and _world_root.is_ancestor_of(presentation_root):
		return
	_additional_roots.append(presentation_root)
	var settings := _settings()
	if settings != null:
		var snapshot: Dictionary = settings.snapshot()
		var profile := RiderCustomizationScript.customize_profile(
			VisualProfileData.get_profile(int(snapshot.get("art_style", 0))),
			snapshot
		)
		_apply_meshes(presentation_root, profile, bool(snapshot.get("reduced_motion", false)), int(snapshot.get("art_style", 0)))
		RiderCustomizationScript.apply_to_root(presentation_root, snapshot)

func get_current_profile() -> Dictionary:
	var settings := _settings()
	if settings == null:
		return VisualProfileData.get_profile(0)
	var snapshot: Dictionary = settings.snapshot()
	return RiderCustomizationScript.customize_profile(
		VisualProfileData.get_profile(int(snapshot.get("art_style", 0))),
		snapshot
	)

func _on_settings_changed(snapshot: Dictionary) -> void:
	if is_instance_valid(_world_root):
		_apply_snapshot(snapshot)

func _apply_snapshot(snapshot: Dictionary) -> void:
	var profile := RiderCustomizationScript.customize_profile(
		VisualProfileData.get_profile(int(snapshot.get("art_style", 0))),
		snapshot
	)
	_apply_viewport_quality(int(snapshot.get("graphics_quality", 1)))
	_apply_environment(profile)
	_apply_lights(_world_root, profile, int(snapshot.get("graphics_quality", 1)))
	_apply_meshes(_world_root, profile, bool(snapshot.get("reduced_motion", false)), int(snapshot.get("art_style", 0)))
	RiderCustomizationScript.apply_to_root(_world_root, snapshot)
	for presentation_root in _additional_roots:
		if is_instance_valid(presentation_root):
			_apply_meshes(presentation_root, profile, bool(snapshot.get("reduced_motion", false)), int(snapshot.get("art_style", 0)))
			RiderCustomizationScript.apply_to_root(presentation_root, snapshot)
	var settings := _settings()
	var graphics_budget := {"wind_streaks": 62, "spray_particles": 96}
	if settings != null:
		graphics_budget = settings.get_graphics_budget()
	_apply_graphics_budget(_world_root, graphics_budget, int(snapshot.get("graphics_quality", 1)), bool(snapshot.get("reduced_motion", false)))
	for presentation_root in _additional_roots:
		if is_instance_valid(presentation_root):
			_apply_graphics_budget(presentation_root, graphics_budget, int(snapshot.get("graphics_quality", 1)), bool(snapshot.get("reduced_motion", false)))
	var events := _events()
	if events != null:
		events.style_applied.emit(snapshot)

func _apply_viewport_quality(quality: int) -> void:
	# Compatibility rendering cannot use temporal AA, so use bounded multisample
	# coverage to keep the board rails, mast hardware, and fin silhouette crisp.
	var viewport := get_viewport()
	if viewport == null:
		return
	viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(quality, 0, 2)]
	viewport.use_debanding = quality != GameSettingsData.GraphicsQuality.PERFORMANCE

func _apply_environment(profile: Dictionary) -> void:
	var world_environment := _find_world_environment()
	if world_environment == null:
		world_environment = WorldEnvironment.new()
		world_environment.name = "PresentationEnvironment"
		_world_root.add_child(world_environment)
	var environment := world_environment.environment
	if environment == null:
		environment = Environment.new()
		world_environment.environment = environment
	if environment.sky != null and environment.sky.sky_material is ProceduralSkyMaterial:
		var sky_material := environment.sky.sky_material as ProceduralSkyMaterial
		sky_material.sky_top_color = profile.sky.darkened(0.18)
		sky_material.sky_horizon_color = profile.sky.lightened(0.22)
		sky_material.ground_bottom_color = profile.water.darkened(0.36)
		sky_material.ground_horizon_color = profile.fog
		environment.background_mode = Environment.BG_SKY
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	else:
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = profile.sky
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.background_energy_multiplier = 0.8
	environment.ambient_light_color = profile.ambient
	environment.ambient_light_energy = 0.72
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = true
	environment.fog_light_color = profile.fog
	environment.fog_density = float(profile.fog_density)
	environment.fog_sky_affect = 0.7

func _find_world_environment() -> WorldEnvironment:
	if _world_root is WorldEnvironment:
		return _world_root as WorldEnvironment
	var matches := _world_root.find_children("*", "WorldEnvironment", true, false)
	if matches.is_empty():
		return null
	return matches[0] as WorldEnvironment

func _apply_lights(root: Node, profile: Dictionary, quality: int) -> void:
	for node in _walk(root):
		if node is DirectionalLight3D:
			var light := node as DirectionalLight3D
			light.light_color = profile.sun
			light.light_energy = float(profile.sun_energy)
			light.shadow_enabled = quality != GameSettingsData.GraphicsQuality.PERFORMANCE
			light.directional_shadow_max_distance = 105.0 if quality == GameSettingsData.GraphicsQuality.HIGH else 72.0

func _apply_meshes(root: Node, profile: Dictionary, reduced_motion: bool, art_style: int) -> void:
	for node in _walk(root):
		if not node is GeometryInstance3D:
			continue
		var geometry := node as GeometryInstance3D
		var role := _presentation_role(geometry)
		if role.is_empty():
			continue
		if role == "water" and geometry is MeshInstance3D and _style_water_shader(geometry as MeshInstance3D, profile, reduced_motion, art_style):
			continue
		if role == "sail" and geometry is MeshInstance3D and _style_sail_shader(geometry as MeshInstance3D, profile, reduced_motion):
			continue
		if role == "board" and geometry is MeshInstance3D:
			BoardSurfaceMaterialScript.apply_style(geometry as MeshInstance3D, profile)
		else:
			geometry.material_override = _make_surface_material(role, profile, geometry.name.to_lower())
		if geometry is MeshInstance3D:
			var mesh_instance := geometry as MeshInstance3D
			if bool(profile.outline) and role in ["land", "foliage", "sail", "board", "landmark"]:
				mesh_instance.material_overlay = _make_outline_material(profile)
			else:
				mesh_instance.material_overlay = null

func _style_water_shader(mesh_instance: MeshInstance3D, profile: Dictionary, reduced_motion: bool, art_style: int) -> bool:
	var shader_material: ShaderMaterial
	if mesh_instance.material_override is ShaderMaterial:
		shader_material = mesh_instance.material_override as ShaderMaterial
	elif mesh_instance.mesh != null and mesh_instance.mesh.get_surface_count() > 0:
		var surface_material := mesh_instance.mesh.surface_get_material(0)
		if surface_material is ShaderMaterial:
			shader_material = surface_material as ShaderMaterial
	if shader_material == null:
		return false
	# WorldBuilder's water shader deliberately exposes these semantic knobs.
	# Unknown parameters are harmless, allowing authored water shaders to opt in.
	var water_color: Color = profile.water
	shader_material.set_shader_parameter("shallow_color", water_color.lightened(0.18))
	shader_material.set_shader_parameter("deep_color", water_color.darkened(0.44))
	shader_material.set_shader_parameter("shore_foam_color", Color(profile.wind, 1.0))
	shader_material.set_shader_parameter("shore_foam_strength", float([0.82, 0.66, 1.02][clampi(art_style, 0, 2)]))
	var wave_height: float = float([0.16, 0.22, 0.31][clampi(art_style, 0, 2)])
	shader_material.set_shader_parameter("wave_height", 0.07 if reduced_motion else wave_height)
	# Clear a previous StandardMaterial override while preserving the authored shader.
	if not mesh_instance.material_override is ShaderMaterial:
		mesh_instance.material_override = null
	return true

func _style_sail_shader(mesh_instance: MeshInstance3D, profile: Dictionary, reduced_motion: bool) -> bool:
	if not mesh_instance.has_meta("wind_deformed_sail"):
		return false
	var material := mesh_instance.material_override as ShaderMaterial
	if material == null:
		return false
	SailSurfaceMaterialScript.apply_style(
		material,
		profile.sail,
		float(profile.roughness),
		float(profile.metallic)
	)
	SailSurfaceMaterialScript.apply_reduced_motion(material, reduced_motion)
	mesh_instance.material_overlay = _make_outline_material(profile) if bool(profile.outline) else null
	return true

func _presentation_role(node: Node) -> String:
	if node.has_meta("presentation_effect"):
		return ""
	if node.has_meta("style_role"):
		return str(node.get_meta("style_role")).to_lower()
	for role in ["water", "land", "foliage", "sail", "board", "wind", "landmark"]:
		if node.is_in_group("style_" + role):
			return role
	var lower_name := node.name.to_lower()
	if "water" in lower_name or "ocean" in lower_name or "sea" in lower_name:
		return "water"
	if "island" in lower_name or "sand" in lower_name or "shore" in lower_name or "rock" in lower_name:
		return "land"
	if "tree" in lower_name or "palm" in lower_name or "foliage" in lower_name or "bush" in lower_name:
		return "foliage"
	if "sail" in lower_name or "mast" in lower_name or "boom" in lower_name:
		return "sail"
	if "board" in lower_name:
		return "board"
	if "wind" in lower_name or "streak" in lower_name or "gust" in lower_name:
		return "wind"
	if "buoy" in lower_name or "gate" in lower_name or "marker" in lower_name:
		return "landmark"
	return ""

func _make_surface_material(role: String, profile: Dictionary, surface_name := "") -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = profile.get(role, Color.WHITE)
	material.roughness = float(profile.roughness)
	material.metallic = float(profile.metallic)
	if role == "water":
		material.roughness = maxf(0.16, float(profile.roughness) - 0.18)
		material.metallic = minf(0.35, float(profile.metallic) + 0.12)
	if role == "wind":
		var color: Color = profile.wind
		color.a = 0.62
		material.albedo_color = color
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if role == "sail" and ("canopy" in surface_name or "window" in surface_name):
		material.albedo_color.a = 0.86 if "window" not in surface_name else 0.56
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if role == "landmark" and "lens" in surface_name:
		material.emission_enabled = true
		material.emission = profile.landmark.lightened(0.28)
		material.emission_energy_multiplier = 1.8
		material.roughness = 0.18
	return material

func _make_outline_material(profile: Dictionary) -> ShaderMaterial:
	if _outline_shader == null:
		_outline_shader = Shader.new()
		_outline_shader.code = "shader_type spatial; render_mode unshaded, cull_front; uniform vec4 ink_color : source_color; uniform float width = 0.035; void vertex(){ VERTEX += NORMAL * width; } void fragment(){ ALBEDO = ink_color.rgb; ALPHA = ink_color.a; }"
	var material := ShaderMaterial.new()
	material.shader = _outline_shader
	material.set_shader_parameter("ink_color", profile.outline_color)
	material.set_shader_parameter("width", float(profile.outline_width))
	return material

func _apply_graphics_budget(root: Node, budget: Dictionary, quality: int, reduced_motion: bool) -> void:
	for node in _walk(root):
		if node is GPUParticles3D:
			var particles := node as GPUParticles3D
			if not particles.has_meta("presentation_base_amount"):
				particles.set_meta("presentation_base_amount", particles.amount)
			if particles.is_in_group("wind_streaks") or "wind" in particles.name.to_lower():
				particles.amount = int(budget.wind_streaks)
			elif particles.is_in_group("spray_particles") or "spray" in particles.name.to_lower():
				particles.amount = int(budget.spray_particles)
			else:
				var scale: float = float([0.55, 1.0, 1.65][clampi(quality, 0, 2)])
				particles.amount = maxi(1, int(float(particles.get_meta("presentation_base_amount")) * scale))
		if node is MultiMeshInstance3D:
			var multi_mesh_instance := node as MultiMeshInstance3D
			if multi_mesh_instance.multimesh != null and (node.is_in_group("style_wind") or "wind" in node.name.to_lower()):
				var streak_count := int(budget.wind_streaks)
				if reduced_motion:
					streak_count = mini(streak_count, 28)
				multi_mesh_instance.multimesh.visible_instance_count = mini(streak_count, multi_mesh_instance.multimesh.instance_count)
		if node is OmniLight3D or node is SpotLight3D:
			var local_light := node as Light3D
			local_light.shadow_enabled = quality == GameSettingsData.GraphicsQuality.HIGH

func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")

func _events() -> Node:
	return get_node_or_null("/root/GameEvents")

func _walk(root: Node) -> Array[Node]:
	var result: Array[Node] = [root]
	var cursor := 0
	while cursor < result.size():
		var current := result[cursor]
		for child in current.get_children():
			result.append(child)
		cursor += 1
	return result

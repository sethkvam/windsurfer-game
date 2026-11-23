class_name StyleDirector
extends Node

## Applies art direction and graphics cost to an already-built world. This
## deliberately never reads or writes sailing_realism.

const VisualProfileData := preload("res://styles/visual_profiles.gd")
const GameSettingsData := preload("res://core/game_settings.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
const BoardSurfaceMaterialScript := preload("res://player/board_surface_material.gd")
const RiderCustomizationScript := preload("res://player/rider_customization.gd")
const ModelSurfaceMaterialScript := preload("res://styles/model_surface_material.gd")
const ModelTextureLibraryScript := preload("res://styles/model_texture_library.gd")
const SkyMaterialScript := preload("res://world/sky_material.gd")
const IslandSurfaceMaterialScript := preload("res://world/island_surface_material.gd")
const CourseFeatureMaterialScript := preload("res://world/course_feature_material.gd")
const COURSE_KIT_MAPS := {
	"basecolor": "res://assets/textures/models/baked/course_kit_basecolor.png",
	"customization": "res://assets/textures/models/baked/course_kit_customization.png",
}
const WeatherContractScript := preload("res://world/weather_contract.gd")
const TimeOfDayScript := preload("res://world/time_of_day.gd")

var _world_root: Node
var _outline_shader: Shader
var _weather_presentation: Node
var _weather_snapshot: Dictionary = WeatherContractScript.default_weather()
var _condition_snapshot: Dictionary = WeatherContractScript.new_condition()
var _applied_condition_snapshot: Dictionary = WeatherContractScript.new_condition()
var _environment_node: WorldEnvironment
var _directional_lights: Array[DirectionalLight3D] = []
## A Daily Circuit's time of day, over the player's setting; -1 for none.
var _time_of_day_override := -1
## Ocean shaders styled so far, for sunlight-driven caustics and glitter.
var _water_materials: Array[ShaderMaterial] = []

const CONDITION_VISUAL_STEP := 0.01
## The settings a restyle reads. Any other change (volume, camera view, HUD
## options) leaves the styled scene as it is.
const STYLE_SETTINGS := [
	"art_style", "graphics_quality", "reduced_motion", "time_of_day",
	"outfit_style", "helmet_style", "skin_tone", "board_livery", "sail_livery",
]
## STYLE_SETTINGS as the scene was last styled.
var _styled_settings: Dictionary = {}

func _ready() -> void:
	add_to_group("style_director")
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)

func apply_current_style(world_root: Node) -> void:
	if not is_instance_valid(world_root):
		return
	_world_root = world_root
	_environment_node = null
	_directional_lights.clear()
	var settings := _settings()
	if settings != null:
		_apply_snapshot(settings.snapshot())

## Styles a subtree added to a styled scene since its last restyle (a remote
## rider as it joins, a hydrofoil as it is built) to match the scene around it.
static func style_subtree(root: Node) -> void:
	if root == null or not root.is_inside_tree():
		return
	for director: StyleDirector in root.get_tree().get_nodes_in_group("style_director"):
		var settings := director._settings()
		var world := director._world_root
		if settings != null and is_instance_valid(world) and (world == root or world.is_ancestor_of(root)):
			director._style_subtree(root, settings.snapshot(), director._applied_condition_snapshot)

## Styles the geometry under root for snapshot. A remote rider takes the art
## direction without the local player's Rider Lab choices.
func _style_subtree(root: Node, snapshot: Dictionary, condition: Dictionary) -> void:
	var node := root
	while node != null and not node.is_in_group(RiderCustomizationScript.REMOTE_RIDER_GROUP):
		node = node.get_parent()
	if node != null:
		snapshot = snapshot.duplicate()
		for key in RiderCustomizationScript.RIDER_LAB_SETTINGS:
			snapshot.erase(key)
	_apply_meshes(root, _profile_for(snapshot), bool(snapshot.get("reduced_motion", false)), int(snapshot.get("art_style", 0)), snapshot, condition)

func configure_weather(weather_presentation: Node = null) -> void:
	_weather_presentation = weather_presentation

## The art style and Rider Lab profile, lit for the session's time of day.
func _profile_for(snapshot: Dictionary) -> Dictionary:
	var profile := RiderCustomizationScript.customize_profile(
		VisualProfileData.get_profile(int(snapshot.get("art_style", 0))),
		snapshot
	)
	return TimeOfDayScript.tint_profile(profile, time_of_day(snapshot))

## The time of day in effect: a Daily Circuit's, else the player's setting.
func time_of_day(snapshot: Dictionary = {}) -> int:
	if _time_of_day_override >= 0:
		return _time_of_day_override
	if snapshot.is_empty() and _settings() != null:
		snapshot = _settings().snapshot()
	return TimeOfDayScript.clamp_preset(int(snapshot.get("time_of_day", 0)))

## A Daily Circuit lights its session with the day's time of day; -1 returns
## to the player's setting.
func set_time_of_day_override(index: int) -> void:
	var next := -1 if index < 0 else TimeOfDayScript.clamp_preset(index)
	if next == _time_of_day_override:
		return
	_time_of_day_override = next
	var settings := _settings()
	if is_instance_valid(_world_root) and settings != null:
		_apply_snapshot(settings.snapshot())

func _on_settings_changed(snapshot: Dictionary) -> void:
	if is_instance_valid(_world_root) and _style_settings(snapshot) != _styled_settings:
		_apply_snapshot(snapshot)

func _style_settings(snapshot: Dictionary) -> Dictionary:
	var values := {}
	for key in STYLE_SETTINGS:
		values[key] = snapshot.get(key)
	return values

func apply_weather(weather: Dictionary, condition: Dictionary) -> void:
	_weather_snapshot = weather.duplicate(true)
	_condition_snapshot = condition.duplicate(true)
	var settings := _settings()
	if is_instance_valid(_world_root) and settings != null:
		_apply_weather_update(settings.snapshot())

func _apply_snapshot(snapshot: Dictionary) -> void:
	_styled_settings = _style_settings(snapshot)
	var profile := _profile_for(snapshot)
	_apply_viewport_quality(int(snapshot.get("graphics_quality", 1)))
	_apply_environment(profile, _weather_snapshot)
	_apply_lights(_world_root, profile, int(snapshot.get("graphics_quality", 1)), _weather_snapshot)
	_apply_meshes(_world_root, profile, bool(snapshot.get("reduced_motion", false)), int(snapshot.get("art_style", 0)), snapshot, _condition_snapshot)
	if _world_root.is_inside_tree():
		for remote in _world_root.get_tree().get_nodes_in_group(RiderCustomizationScript.REMOTE_RIDER_GROUP):
			if _world_root.is_ancestor_of(remote):
				_style_subtree(remote, snapshot, _condition_snapshot)
	RiderCustomizationScript.apply_to_root(_world_root, snapshot, _condition_snapshot)
	var settings := _settings()
	var graphics_budget := {"wind_streaks": 62, "spray_particles": 96}
	if settings != null:
		graphics_budget = settings.get_graphics_budget()
	_apply_graphics_budget(_world_root, graphics_budget, int(snapshot.get("graphics_quality", 1)), bool(snapshot.get("reduced_motion", false)))
	_applied_condition_snapshot = _condition_snapshot.duplicate(true)
	_apply_weather_presentation(profile, snapshot)
	var events := _events()
	if events != null:
		events.style_applied.emit(snapshot)

func _apply_weather_update(snapshot: Dictionary) -> void:
	var profile := _profile_for(snapshot)
	_apply_environment(profile, _weather_snapshot)
	_apply_lights(_world_root, profile, int(snapshot.get("graphics_quality", 1)), _weather_snapshot)
	_apply_weather_presentation(profile, snapshot)
	_apply_water_weather()
	if _condition_distance(_applied_condition_snapshot, _condition_snapshot) < CONDITION_VISUAL_STEP:
		return
	_apply_equipment_condition(_world_root)
	_applied_condition_snapshot = _condition_snapshot.duplicate(true)

func _apply_weather_presentation(profile: Dictionary, snapshot: Dictionary) -> void:
	if not is_instance_valid(_weather_presentation) or not _weather_presentation.has_method("apply_weather"):
		return
	_weather_presentation.call(
		"apply_weather",
		_weather_snapshot,
		profile,
		int(snapshot.get("graphics_quality", 1)),
		bool(snapshot.get("reduced_motion", false))
	)

## Caustics on the sand need direct sun: cloud, rain and a sun on the horizon
## all dim them. Glitter fades with cloud and rain.
func _apply_water_weather() -> void:
	var sunlight := clampf(float(_weather_snapshot.get("sunlight", 0.78)), 0.0, 1.0)
	var precipitation := clampf(float(_weather_snapshot.get("precipitation", 0.0)), 0.0, 1.0)
	var elevation := float(TimeOfDayScript.preset(time_of_day()).elevation)
	var direct_sun := smoothstep(0.3, 0.85, sunlight) * (1.0 - precipitation) * smoothstep(2.0, 20.0, elevation)
	# Glitter needs only a sun to mirror; a low sun lays the longest path.
	var glitter := smoothstep(0.25, 0.8, sunlight) * (1.0 - precipitation)
	for material in _water_materials:
		material.set_shader_parameter("caustic_strength", direct_sun)
		material.set_shader_parameter("glitter_strength", glitter)

## Wear and wetness change only colour and roughness, so a condition step
## updates the board, sail and rider materials already in place.
func _apply_equipment_condition(root: Node) -> void:
	for node in _walk(root):
		if node is MultiMeshInstance3D:
			# Batched course props carry the condition their style pass gave them.
			if _presentation_role(node) in CONDITIONED_PROP_ROLES:
				ModelSurfaceMaterialScript.update_condition((node as MultiMeshInstance3D).material_override as StandardMaterial3D, _condition_snapshot)
			continue
		if not node is MeshInstance3D:
			continue
		var mesh_instance := node as MeshInstance3D
		var role := _presentation_role(mesh_instance)
		if role == "sail" and mesh_instance.has_meta("wind_deformed_sail"):
			SailSurfaceMaterialScript.apply_equipment_condition(mesh_instance.material_override as ShaderMaterial, _condition_snapshot)
		elif role == "board" or role == "sail" or role in CONDITIONED_PROP_ROLES:
			ModelSurfaceMaterialScript.update_mesh_condition(mesh_instance, _condition_snapshot)
	RiderCustomizationScript.update_condition(root, _condition_snapshot)

## Course trim and reef are styled from the equipment condition too, so a
## condition step updates them in place along with the rig.
const CONDITIONED_PROP_ROLES := ["landmark", "land"]

func _condition_distance(left: Dictionary, right: Dictionary) -> float:
	var distance := 0.0
	for key in ["wetness", "salt", "sun_fade", "abrasion"]:
		distance = maxf(distance, absf(float(left.get(key, 0.0)) - float(right.get(key, 0.0))))
	return distance

func _apply_viewport_quality(quality: int) -> void:
	# Compatibility rendering cannot use temporal AA, so use bounded multisample
	# coverage to keep the board rails, mast hardware, and fin silhouette crisp.
	var viewport := get_viewport()
	if viewport == null:
		return
	viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(quality, 0, 2)]
	viewport.use_debanding = quality != GameSettingsData.GraphicsQuality.PERFORMANCE

func _apply_environment(profile: Dictionary, weather: Dictionary) -> void:
	var world_environment := _find_world_environment()
	if world_environment == null:
		world_environment = WorldEnvironment.new()
		world_environment.name = "PresentationEnvironment"
		_world_root.add_child(world_environment)
		_environment_node = world_environment
	var environment := world_environment.environment
	if environment == null:
		environment = Environment.new()
		world_environment.environment = environment
	var precipitation := clampf(float(weather.get("precipitation", 0.0)), 0.0, 1.0)
	var humidity := clampf(float(weather.get("humidity", 0.52)), 0.0, 1.0)
	var sunlight := clampf(float(weather.get("sunlight", 0.78)), 0.0, 1.0)
	var cloud_dim := clampf(precipitation * 0.58 + (1.0 - sunlight) * 0.34, 0.0, 0.72)
	if environment.sky != null and environment.sky.sky_material is ShaderMaterial:
		var zenith: Color = profile.get("sky_zenith", profile.sky.darkened(0.22))
		var horizon: Color = profile.get("sky_horizon", profile.sky.lightened(0.30))
		SkyMaterialScript.apply_colors(
			environment.sky.sky_material as ShaderMaterial,
			zenith.darkened(cloud_dim * 0.46),
			horizon.darkened(cloud_dim * 0.30),
			profile.water.lerp(profile.fog, 0.35).darkened(0.18 + cloud_dim * 0.2),
			0.32 + cloud_dim * 0.9,
			precipitation
		)
		SkyMaterialScript.apply_glow(
			environment.sky.sky_material as ShaderMaterial,
			profile.get("sky_glow", Color.BLACK),
			float(profile.get("glow_strength", 0.0)) * (1.0 - cloud_dim)
		)
		environment.background_mode = Environment.BG_SKY
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	elif environment.sky != null and environment.sky.sky_material is ProceduralSkyMaterial:
		var sky_material := environment.sky.sky_material as ProceduralSkyMaterial
		sky_material.sky_top_color = profile.sky.darkened(0.18 + cloud_dim * 0.46)
		sky_material.sky_horizon_color = profile.sky.lightened(0.22).darkened(cloud_dim * 0.34)
		sky_material.ground_bottom_color = profile.water.darkened(0.36)
		sky_material.ground_horizon_color = profile.fog.darkened(cloud_dim * 0.20)
		environment.background_mode = Environment.BG_SKY
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	else:
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = profile.sky.darkened(cloud_dim * 0.38)
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.background_energy_multiplier = lerpf(0.52, 0.92, sunlight) * (1.0 - precipitation * 0.16)
	environment.ambient_light_color = profile.ambient.lerp(profile.fog, precipitation * 0.28)
	environment.ambient_light_energy = lerpf(0.48, 0.82, sunlight) * (1.0 - precipitation * 0.12) * float(profile.get("ambient_energy", 1.0))
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# Headroom for sunlit white gear and glints: a white point of 1.0 clips
	# bright colours to pale cream instead of rolling them off.
	environment.tonemap_white = 5.0
	environment.tonemap_exposure = 1.25
	environment.fog_enabled = true
	environment.fog_light_color = profile.fog.darkened(cloud_dim * 0.16)
	environment.fog_density = clampf(float(profile.fog_density) + precipitation * 0.009 + maxf(0.0, humidity - 0.65) * 0.006, 0.0, 0.045)
	environment.fog_sky_affect = lerpf(0.18, 0.70, precipitation)

func _find_world_environment() -> WorldEnvironment:
	if is_instance_valid(_environment_node):
		return _environment_node
	if _world_root is WorldEnvironment:
		_environment_node = _world_root as WorldEnvironment
		return _environment_node
	var matches := _world_root.find_children("*", "WorldEnvironment", true, false)
	if matches.is_empty():
		return null
	_environment_node = matches[0] as WorldEnvironment
	return _environment_node

func _apply_lights(root: Node, profile: Dictionary, quality: int, weather: Dictionary) -> void:
	var precipitation := clampf(float(weather.get("precipitation", 0.0)), 0.0, 1.0)
	var sunlight := clampf(float(weather.get("sunlight", 0.78)), 0.0, 1.0)
	if _directional_lights.is_empty():
		for node in _walk(root):
			if node is DirectionalLight3D:
				_directional_lights.append(node as DirectionalLight3D)
	for light in _directional_lights:
		if not is_instance_valid(light):
			continue
		if light.get_meta("style_role", "") == "sun":
			light.rotation_degrees = TimeOfDayScript.sun_rotation_degrees(time_of_day())
		light.light_color = profile.sun.lerp(profile.fog, precipitation * 0.24)
		light.light_energy = float(profile.sun_energy) * lerpf(0.46, 1.04, sunlight) * (1.0 - precipitation * 0.24)
		light.shadow_enabled = quality != GameSettingsData.GraphicsQuality.PERFORMANCE
		light.directional_shadow_max_distance = 105.0 if quality == GameSettingsData.GraphicsQuality.HIGH else 72.0
	# Lamps such as the beacon's glow brighter as the light goes.
	for node in root.get_tree().get_nodes_in_group("style_lighting") if root.is_inside_tree() else []:
		if node is OmniLight3D and root.is_ancestor_of(node):
			if not node.has_meta("base_light_energy"):
				node.set_meta("base_light_energy", node.light_energy)
			node.light_energy = float(node.get_meta("base_light_energy")) * float(profile.get("lamp_energy", 1.0))

func _apply_meshes(
	root: Node,
	profile: Dictionary,
	reduced_motion: bool,
	art_style: int,
	snapshot: Dictionary,
	condition: Dictionary
) -> void:
	for node in _walk(root, true):
		if not node is GeometryInstance3D:
			continue
		var geometry := node as GeometryInstance3D
		var role := _presentation_role(geometry)
		if role.is_empty():
			continue
		if role == "water" and geometry is MeshInstance3D and _style_water_shader(geometry as MeshInstance3D, profile, reduced_motion, art_style):
			continue
		if role == "sail" and geometry is MeshInstance3D and _style_sail_shader(geometry as MeshInstance3D, profile, reduced_motion, art_style, int(snapshot.get("graphics_quality", 1)), condition):
			continue
		if geometry.has_meta("authored_palette"):
			if geometry.get_meta("authored_palette") == "landmark" and geometry.material_override is ShaderMaterial:
				CourseFeatureMaterialScript.apply_accent(geometry.material_override as ShaderMaterial, profile.landmark)
		elif role == "island" and geometry.material_override is ShaderMaterial:
			IslandSurfaceMaterialScript.apply_colors(geometry.material_override as ShaderMaterial, profile.land, profile.foliage)
		elif role == "board" and geometry is MeshInstance3D:
			BoardSurfaceMaterialScript.apply_style(geometry as MeshInstance3D, profile, condition)
		elif _apply_textured_geometry(geometry, role, profile, art_style, int(snapshot.get("graphics_quality", 1)), condition):
			pass
		else:
			geometry.material_override = _make_surface_material(role, profile, geometry.name.to_lower())
		if geometry is MeshInstance3D:
			var mesh_instance := geometry as MeshInstance3D
			if bool(profile.outline) and role in ["land", "island", "foliage", "sail", "board", "landmark"]:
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
	shader_material.set_shader_parameter("shallow_color", water_color.darkened(0.22))
	shader_material.set_shader_parameter("deep_color", water_color.darkened(0.83))
	shader_material.set_shader_parameter("stylization", 1.0 if art_style == 0 else 0.0)
	# A time of day mirrors its own horizon and zenith in the sea.
	shader_material.set_shader_parameter("sky_horizon", (profile.get("sky_horizon", profile.sky.lightened(0.12)) as Color).darkened(0.20))
	shader_material.set_shader_parameter("sky_zenith", (profile.get("sky_zenith", profile.sky) as Color).darkened(0.40 if not profile.has("sky_zenith") else 0.15))
	shader_material.set_shader_parameter("sun_color", profile.sun)
	shader_material.set_shader_parameter("sky_fill", float(profile.get("sky_fill", 0.0)))
	shader_material.set_shader_parameter("shelf_color", (profile.land as Color).lerp(Color("e6d4a2"), 0.45))
	if not _water_materials.has(shader_material):
		_water_materials.append(shader_material)
	_apply_water_weather()
	for light in _directional_lights:
		if is_instance_valid(light) and light.get_meta("style_role", "") == "sun":
			shader_material.set_shader_parameter("sun_direction", light.global_basis.z.normalized() if light.is_inside_tree() else light.basis.z.normalized())
			break
	shader_material.set_shader_parameter("shore_foam_color", Color(profile.wind, 1.0))
	shader_material.set_shader_parameter("shore_foam_strength", float([0.82, 0.66, 1.02][clampi(art_style, 0, 2)]))
	# Clear a previous StandardMaterial override while preserving the authored shader.
	if not mesh_instance.material_override is ShaderMaterial:
		mesh_instance.material_override = null
	return true

func _style_sail_shader(
	mesh_instance: MeshInstance3D,
	profile: Dictionary,
	reduced_motion: bool,
	art_style: int,
	graphics_quality: int,
	condition: Dictionary
) -> bool:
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
	SailSurfaceMaterialScript.apply_style_texture_pack(material, art_style, graphics_quality)
	SailSurfaceMaterialScript.apply_equipment_condition(material, condition)
	SailSurfaceMaterialScript.apply_reduced_motion(material, reduced_motion)
	# An inverted hull covers the back of a thin, deforming sail with ink.
	# The authored luff and battens already supply its readable edge treatment.
	mesh_instance.material_overlay = null
	return true

func _apply_textured_geometry(
	geometry: GeometryInstance3D,
	role: String,
	profile: Dictionary,
	art_style: int,
	graphics_quality: int,
	condition: Dictionary
) -> bool:
	var hint := geometry.name.to_lower()
	if geometry.has_meta("source_category"):
		hint += " " + str(geometry.get_meta("source_category")).to_lower()
	var atlas := ""
	var tint: Color = profile.get(role, Color.WHITE)
	if role == "sail":
		atlas = "hero_sail"
	elif role == "landmark":
		atlas = "course_trim"
	elif role == "land" and ("rock" in hint or "reef" in hint):
		atlas = "reef"
	if atlas.is_empty():
		return false
	if role == "landmark" and _is_course_kit(geometry):
		_apply_course_kit(geometry, profile, condition)
		return true
	var tint_strength := 0.54
	var pack := {}
	if atlas == "hero_sail":
		# Carbon mast, alloy boom and dark battens frame the colour-blocked
		# canopy; they keep their authored finish and maps instead of the
		# livery tint and the analytic atlas art.
		tint_strength = 0.0
	else:
		pack = ModelTextureLibraryScript.get_pack(art_style, atlas, graphics_quality, ModelSurfaceMaterialScript.DRAWN_MAPS)
	if geometry is MeshInstance3D:
		var mesh_instance := geometry as MeshInstance3D
		if mesh_instance.mesh == null or mesh_instance.mesh.get_surface_count() == 0:
			return false
		mesh_instance.material_override = null
		if mesh_instance.mesh.get_surface_count() == 1:
			var source := mesh_instance.mesh.surface_get_material(0)
			mesh_instance.material_override = ModelSurfaceMaterialScript.create(source, pack, tint, condition, tint_strength)
			return true
		for surface_index in mesh_instance.mesh.get_surface_count():
			var source := mesh_instance.mesh.surface_get_material(surface_index)
			mesh_instance.set_surface_override_material(
				surface_index,
				ModelSurfaceMaterialScript.create(source, pack, tint, condition, tint_strength)
			)
		return true
	if geometry is MultiMeshInstance3D:
		var batch := geometry as MultiMeshInstance3D
		if batch.multimesh == null or batch.multimesh.mesh == null or batch.multimesh.mesh.get_surface_count() == 0:
			return false
		var source := batch.multimesh.mesh.surface_get_material(0)
		batch.material_override = ModelSurfaceMaterialScript.create(source, pack, tint, condition, tint_strength)
		return true
	return false

## Inflatable race-kit meshes (gate pylons, banner, pennants, buoys) share a
## baked, UV-mapped graphics atlas: grayscale navy ink multiplies the style's
## landmark colour and the accent mask paints white checkers and stripes.
func _is_course_kit(geometry: GeometryInstance3D) -> bool:
	var source := _geometry_source_material(geometry)
	return source != null and source.resource_name.begins_with("CourseKit")

func _geometry_source_material(geometry: GeometryInstance3D) -> Material:
	var mesh: Mesh = null
	if geometry is MeshInstance3D:
		mesh = (geometry as MeshInstance3D).mesh
	elif geometry is MultiMeshInstance3D and (geometry as MultiMeshInstance3D).multimesh != null:
		mesh = (geometry as MultiMeshInstance3D).multimesh.mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	return mesh.surface_get_material(0)

func _apply_course_kit(geometry: GeometryInstance3D, profile: Dictionary, condition: Dictionary) -> void:
	var source := _geometry_source_material(geometry)
	var response: StandardMaterial3D = (source as StandardMaterial3D).duplicate(false) if source is StandardMaterial3D else StandardMaterial3D.new()
	var primary: Color = profile.get("landmark", Color("e94e64"))
	response.albedo_color = Color(primary.r, primary.g, primary.b, 1.0)
	response.metallic = 0.0
	response.roughness = 0.42
	var textures := {}
	for role in COURSE_KIT_MAPS:
		var path: String = COURSE_KIT_MAPS[role]
		if ResourceLoader.exists(path):
			textures[role] = load(path)
	var pack := {"availability": "complete" if textures.size() == COURSE_KIT_MAPS.size() else "partial", "textures": textures}
	var material := ModelSurfaceMaterialScript.create(response, pack, Color("f4f1e8"), condition, 0.0, 1.0)
	if geometry is MeshInstance3D:
		(geometry as MeshInstance3D).material_override = material
	else:
		geometry.material_override = material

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

## RecoveryFeedback sizes its own splashes from the spray budget and reduced
## motion, so they are left as it set them.
func _apply_graphics_budget(root: Node, budget: Dictionary, quality: int, reduced_motion: bool) -> void:
	for node in _walk(root):
		# Recovery splashes and board spray size themselves from this budget,
		# with their own shares and reduced-motion cut.
		if node is GPUParticles3D and str(node.get_meta("presentation_effect", "")) not in ["recovery_splash", "board_spray"]:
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

## root and every node below it. skip_remote_riders leaves out remote riders'
## presentations below root, which _style_subtree styles on their own.
func _walk(root: Node, skip_remote_riders := false) -> Array[Node]:
	var result: Array[Node] = [root]
	var cursor := 0
	while cursor < result.size():
		var current := result[cursor]
		for child in current.get_children():
			if not (skip_remote_riders and child.is_in_group(RiderCustomizationScript.REMOTE_RIDER_GROUP)):
				result.append(child)
		cursor += 1
	return result

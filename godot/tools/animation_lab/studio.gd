extends Node

## Offscreen renderer for frame captures, filmstrips and variant grids. It
## draws with `RenderingServer.force_draw` and reads its own SubViewports, so a
## capture completes even when the lab window is hidden or not presenting.
const Catalog := preload("res://tools/animation_lab/catalog.gd")
const Replay := preload("res://tools/animation_lab/replay.gd")
const VIEWS := ["Orbit", "Side", "Front", "Top", "Close"]
const CELL := Vector2i(400, 450)
const LABEL_WIDTH := 150
const TITLE_HEIGHT := 48
const COLUMN_HEIGHT := 28

var _viewport: SubViewport
var _world: Node3D
var _replay: Replay
var _camera: Camera3D

## Returns orbit camera parameters (yaw, pitch, distance, target) for a preset name.
static func camera_preset(view: String) -> Dictionary:
	match view:
		"Side": return {"yaw": -PI / 2.0, "pitch": 0.05, "distance": 10.5, "target": Vector3(0, 1.8, 0)}
		"Front": return {"yaw": PI, "pitch": 0.05, "distance": 10.5, "target": Vector3(0, 1.8, 0)}
		"Top": return {"yaw": 0.0, "pitch": 1.52, "distance": 10.5, "target": Vector3(0, 1.8, 0)}
		"Close": return {"yaw": -0.75, "pitch": 0.12, "distance": 5.5, "target": Vector3(0, 1.0, 0.2)}
	return {"yaw": -0.65, "pitch": 0.18, "distance": 10.5, "target": Vector3(0, 1.8, 0)}

## Aims `camera` from a view (yaw/pitch/distance/target). Tracking follows the
## board and trick rotation of `replay`, never its tuning-dependent rider pose.
static func place_camera(camera: Camera3D, view: Dictionary, replay: Replay, track := true) -> void:
	var yaw: float = view.yaw
	var pitch: float = view.pitch
	var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var target: Vector3 = view.target
	if track and replay != null and is_instance_valid(replay.visual):
		target = replay.board.position + replay.visual.transform * target
	camera.position = target + direction * float(view.distance)
	camera.look_at(target)

## Builds lighting, environment, and the inspection floor grid inside world.
static func build_stage(world: Node3D) -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("172532")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("bbcfe0")
	environment.environment.ambient_light_energy = 0.7
	world.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -30, 0)
	light.light_energy = 1.5
	world.add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 145, 0)
	fill.light_energy = 0.65
	world.add_child(fill)
	# A low inspection floor keeps the entire recovery body visible.
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(60, 60)
	var floor_node := MeshInstance3D.new()
	floor_node.name = "InspectionFloor"
	floor_node.mesh = floor_mesh
	floor_node.position.y = -1.85
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color("1b2b36")
	floor_node.material_override = floor_material
	world.add_child(floor_node)
	var grid := ImmediateMesh.new()
	var grid_material := StandardMaterial3D.new()
	grid_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	grid_material.albedo_color = Color("354754")
	grid.surface_begin(Mesh.PRIMITIVE_LINES, grid_material)
	for i in range(-12, 13):
		grid.surface_add_vertex(Vector3(i, -1.84, -12))
		grid.surface_add_vertex(Vector3(i, -1.84, 12))
		grid.surface_add_vertex(Vector3(-12, -1.84, i))
		grid.surface_add_vertex(Vector3(12, -1.84, i))
	grid.surface_end()
	var grid_node := MeshInstance3D.new()
	grid_node.name = "InspectionGrid"
	grid_node.mesh = grid
	world.add_child(grid_node)

## A full sail loop goes below board level. Those motions use an open studio
## so the inspection floor cannot hide the inverted rig.
static func show_floor(world: Node3D, clip: Dictionary) -> void:
	var open_studio: bool = clip.has("flip") or clip.get("pose", "") == "Storm Orbit"
	world.get_node("InspectionFloor").visible = not open_studio
	world.get_node("InspectionGrid").visible = not open_studio

# Renders the viewport immediately without waiting for the window to present.
static func _draw_now(viewport: SubViewport) -> Image:
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.force_draw(false)
	return viewport.get_texture().get_image()

func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = CELL
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_world = Node3D.new()
	_viewport.add_child(_world)
	build_stage(_world)
	_replay = Replay.new()
	_world.add_child(_replay)
	_camera = Camera3D.new()
	_camera.fov = 45.0
	_camera.current = true
	_world.add_child(_camera)

## Renders each [name, tuning] profile at ascending `ticks` from each view
## ([name, preset]). Returns images indexed [profile][tick][view].
func shoot(clip: Dictionary, profiles: Array, ticks: Array, views: Array, authored: bool, track := true) -> Array:
	show_floor(_world, clip)
	var result := []
	for profile in profiles:
		_replay.configure(clip, profile[1], authored)
		var per_tick := []
		for tick in ticks:
			_replay.seek(tick)
			var per_view := []
			for view in views:
				place_camera(_camera, view[1], _replay, track)
				# One process step applies deferred skeleton updates, and the main
				# loop keeps iterating even while the window is not drawn.
				await get_tree().process_frame
				per_view.append(_draw_now(_viewport))
			per_tick.append(per_view)
		result.append(per_tick)
	return result

## Renders a filmstrip or variant grid. One tick puts profiles in columns and
## views in rows, while several ticks put ticks in columns and view by profile in rows.
func sheet(title: String, clip: Dictionary, profiles: Array, ticks: Array, views: Array, authored: bool, track := true) -> Image:
	var shots := await shoot(clip, profiles, ticks, views, authored, track)
	var columns: Array = []
	var rows: Array = []
	if ticks.size() == 1:
		for profile in profiles:
			columns.append(profile[0])
		for v in views.size():
			rows.append([views[v][0], range(profiles.size()).map(func(p): return shots[p][0][v])])
	else:
		for tick in ticks:
			columns.append("%s · %03d" % [Catalog.phase_at(clip, float(tick) / Catalog.FPS), tick])
		for v in views.size():
			for p in profiles.size():
				rows.append(["%s\n%s" % [views[v][0], profiles[p][0]], range(ticks.size()).map(func(t): return shots[p][t][v])])
	return await compose(title, columns, rows)

## Lays out labelled images in an offscreen 2D viewport and reads it back.
func compose(title: String, columns: Array, rows: Array) -> Image:
	var cell: Vector2i = (rows[0][1][0] as Image).get_size()
	var origin := Vector2(LABEL_WIDTH, TITLE_HEIGHT + COLUMN_HEIGHT)
	var canvas := SubViewport.new()
	canvas.disable_3d = true
	canvas.size = Vector2i(LABEL_WIDTH + cell.x * columns.size(), int(origin.y) + cell.y * rows.size())
	canvas.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(canvas)
	var background := ColorRect.new()
	background.color = Color("101923")
	background.size = canvas.size
	canvas.add_child(background)
	canvas.add_child(_sheet_label(title, Vector2(12, 10), 20, Color("e2eaf1")))
	for c in columns.size():
		canvas.add_child(_sheet_label(columns[c], Vector2(origin.x + c * cell.x + 10, TITLE_HEIGHT), 14, Color("7cddc7")))
	for r in rows.size():
		canvas.add_child(_sheet_label(rows[r][0], Vector2(12, origin.y + r * cell.y + 12), 14, Color("e2eaf1")))
		for c in rows[r][1].size():
			var picture := TextureRect.new()
			picture.texture = ImageTexture.create_from_image(rows[r][1][c])
			picture.position = origin + Vector2(c * cell.x, r * cell.y)
			picture.size = cell
			canvas.add_child(picture)
	await get_tree().process_frame
	var image := _draw_now(canvas)
	canvas.queue_free()
	return image

func _sheet_label(text: String, position: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.position = position
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

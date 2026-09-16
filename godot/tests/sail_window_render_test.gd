extends SceneTree

## Native GPU check: measure how much a changing background remains visible
## through the production sail shader, from both sides and in all art styles.
## Headless shader inspection cannot establish actual alpha/depth behavior.
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("sail_window_render_test requires a graphics device")
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	viewport.add_child(world)
	var sail := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.orientation = PlaneMesh.FACE_X
	plane.size = Vector2(2.2, 4.0)
	sail.mesh = plane
	# Same local metre coordinates used by authored and fallback canopies.
	# Bake the offset into vertices, since the window is defined in mesh space.
	var arrays := plane.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		vertices[i] += Vector3(0, 2.2, 1.1)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	sail.mesh = mesh
	viewport.add_child(sail)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 4.5
	viewport.add_child(camera)
	for style in [0, 1, 2]:
		var material := SailSurfaceMaterial.create()
		SailSurfaceMaterial.apply_style_texture_pack(material, style)
		material.set_shader_parameter("motion_scale", 0.0)
		sail.material_override = material
		for side in [-1.0, 1.0]:
			camera.position = Vector3(side * 4.0, 2.2, 1.1)
			camera.look_at(Vector3(0, 2.2, 1.1), Vector3.UP)
			var readings: Array[Vector2] = []
			for background in [Color.BLACK, Color.WHITE]:
				world.environment.background_color = background
				await process_frame
				await RenderingServer.frame_post_draw
				var pixels := viewport.get_texture().get_image()
				var clear_pixel := camera.unproject_position(Vector3(0, 1.8, 0.65))
				var fabric_pixel := camera.unproject_position(Vector3(0, 3.0, 0.65))
				readings.append(Vector2(luminance(pixels.get_pixelv(Vector2i(clear_pixel))), luminance(pixels.get_pixelv(Vector2i(fabric_pixel)))))
			var contrast := readings[1] - readings[0]
			print("Sail window style=%d side=%+.0f background contrast: window=%.3f fabric=%.3f" % [style, side, contrast.x, contrast.y])
			if contrast.x < 0.55 or contrast.x < contrast.y * 3.0:
				failures += 1
				push_error("Clear panel must reveal the background while upper fabric retains its color")
	print("Sail window GPU failures=", failures)
	quit(failures)

func luminance(color: Color) -> float:
	return Vector3(color.r, color.g, color.b).dot(Vector3(0.2126, 0.7152, 0.0722))

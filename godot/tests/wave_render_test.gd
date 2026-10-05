extends SceneTree

const TestTemp := preload("res://tests/test_temp.gd")
## GPU readback of the production vertex shader. Only lighting/fragment output
## changes: displaced world height is encoded into gray for numerical readback.
const Waves := preload("res://physics/wave_surface.gd")
## Translated off the origin, and inside Home Island's long-swell shoaling band
## (about half strength) so the shader's shelter gradient is read back too.
const TILE := Vector3(-17, 0, -21)
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("wave_render_test requires a graphics device")
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(256,256)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20,20) # Same 0.625 m cells as the shipping ocean.
	plane.subdivide_width = 31
	plane.subdivide_depth = 31
	mesh.mesh = plane
	mesh.extra_cull_margin = Waves.MAX_DISPLACEMENT
	# A translated water tile catches accidental local-coordinate sampling.
	mesh.position = TILE
	var material := OceanSurfaceMaterial.create()
	var shader := Shader.new()
	var source: String = material.shader.code
	source = source.substr(0, source.find("void fragment()"))
	source = source.replace("diffuse_burley, specular_schlick_ggx", "unshaded")
	shader.code = source + "uniform float readback_span = 4.0; void fragment() { ALBEDO = vec3(wave_world_position.y / readback_span + 0.5); }"
	material.shader = shader
	mesh.material_override = material
	viewport.add_child(mesh)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 16
	viewport.add_child(camera)
	camera.position = TILE + Vector3.UP * 20
	camera.look_at(TILE, Vector3.FORWARD)
	var waves := Waves.new()
	var max_error := 0.0
	var failures := 0
	for sea in [0,1,2,3]:
		var span := 18.0 if sea == 3 else 4.0
		var case_error := 0.0
		material.set_shader_parameter("readback_span", span)
		waves.set_sea_state(sea, 0, true)
		waves.set_wind_direction(Vector3.LEFT, 0.0)
		for time in [0.0, 13.75, 3600.0]:
			waves.apply_to(material,time)
			await process_frame
			await RenderingServer.frame_post_draw
			var pixels := viewport.get_texture().get_image()
			for y in range(16,240,13):
				for x in range(16,240,13):
					var point := TILE + Vector3((x+0.5)/256.0*16-8,0,(y+0.5)/256.0*16-8)
					var expected: float = waves.sample_at(point,time).height
					var encoded := pixels.get_pixel(x,y).r
					var actual := (encoded - 0.5) * span
					max_error = maxf(max_error,absf(actual-expected))
					case_error = maxf(case_error,absf(actual-expected))
			pixels.save_png(TestTemp.path("wave-render-%s-%s.png") % [sea,time])
		# Big swells need a wider 8-bit readback range (35 mm quantization).
		if case_error > (0.06 if sea == 3 else 0.025):
			failures += 1
		print("sea=", sea, " GPU height error metres: ", case_error)
	var shelter := Waves.swell_shelter(TILE.x, TILE.z).x
	if shelter < 0.2 or shelter > 0.8:
		failures += 1
	print("GPU height readback maximum error metres: ", max_error, " long-swell shelter: ", shelter)
	quit(0 if failures == 0 else 1)

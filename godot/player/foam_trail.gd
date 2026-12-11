class_name FoamTrail
extends MeshInstance3D

## Foam a board leaves on the water: white churn behind the fin that spreads,
## breaks into lace and fades over several seconds where it was laid. The
## player's board and the ghost each own one.
##
## The mesh is static and shared. Samples live in a small float texture used
## as a ring: each frame writes at most two texels, and the vertex shader
## places, spreads and ages every quad from it. A quad whose two samples are
## not consecutive in time (a gap, a new segment or the ring's seam) collapses
## to nothing.

const CAPACITY := 512
const COLUMNS := 4
const SAMPLE_SPACING := 0.35
## Samples further apart in time than this are not joined.
const MAX_GAP_SECONDS := 0.6
## Metres a strip of foam spreads, per square root of its age in seconds.
const SPREAD := 0.6

static var _shared_mesh: ArrayMesh
static var _shader: Shader

var _image: Image
var _texture: ImageTexture
var _material: ShaderMaterial
var _clock := 0.0
# Ring slot of the newest committed sample, or -1 before the first.
var _committed := -1
var _committed_position := Vector3.ZERO
var _segment_start := true
var _dirty := false


func _init() -> void:
	name = "FoamTrail"
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh = _trail_mesh()
	# The shader places every vertex in world space.
	custom_aabb = AABB(Vector3(-1.0e5, -100.0, -1.0e5), Vector3(2.0e5, 200.0, 2.0e5))
	set_meta("presentation_effect", "wake_foam")
	_image = Image.create_empty(CAPACITY, 2, false, Image.FORMAT_RGBAF)
	# Empty slots are born long ago, so no quad ever joins them.
	_image.fill(Color(0.0, 0.0, -1.0e6, 0.0))
	_texture = ImageTexture.create_from_image(_image)
	_material = ShaderMaterial.new()
	_material.shader = _foam_shader()
	_material.set_shader_parameter("samples", _texture)
	_material.set_shader_parameter("capacity", CAPACITY)
	material_override = _material


## Advances the trail clock by `delta` seconds so existing samples age and uploads pending texels.
func advance(delta: float) -> void:
	_clock += maxf(delta, 0.0)
	_material.set_shader_parameter("now", _clock)
	if _dirty:
		_texture.update(_image)
		_dirty = false


## Lays foam at `tail` this frame. `right` is the board's starboard axis,
## `strength` in 0..1 sets opacity, `width` sets the fresh strip width in
## metres, and `life` sets how many seconds it lasts.
func lay(tail: Vector3, right: Vector3, strength: float, width: float, life: float) -> void:
	var head := (_committed + 1) % CAPACITY
	var flat_right := Vector2(right.x, right.z).normalized()
	# A segment's first sample is flagged by a negative strength.
	var signed_strength := maxf(strength, 0.001) * (-1.0 if _segment_start else 1.0)
	_image.set_pixel(head, 0, Color(tail.x, tail.z, _clock, maxf(life, 0.1)))
	_image.set_pixel(head, 1, Color(flat_right.x, flat_right.y, signed_strength, width))
	_dirty = true
	if _committed < 0 or _segment_start or tail.distance_to(_committed_position) >= SAMPLE_SPACING:
		_committed = head
		_committed_position = tail
		_segment_start = false


## Ends the current foam strip so the next call to `lay()` starts a separate one.
func lift() -> void:
	_segment_start = true


## Sets the tint colour applied to the foam shader.
func set_foam_color(color: Color) -> void:
	_material.set_shader_parameter("foam_color", color)


static func _trail_mesh() -> ArrayMesh:
	if _shared_mesh != null:
		return _shared_mesh
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	# One strip of COLUMNS cells per pair of neighbouring ring slots, each with
	# its own vertices so the shader can collapse it alone.
	for quad in CAPACITY:
		var base := vertices.size()
		for corner in 2:
			for column in COLUMNS + 1:
				vertices.append(Vector3.ZERO)
				uvs.append(Vector2(float(column) / COLUMNS, float(quad)))
				uv2s.append(Vector2(0.0, float(corner)))
		for column in COLUMNS:
			var a := base + column
			var b := base + COLUMNS + 1 + column
			indices.append_array([a, a + 1, b, a + 1, b + 1, b])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	_shared_mesh = ArrayMesh.new()
	_shared_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _shared_mesh


static func _foam_shader() -> Shader:
	if _shader != null:
		return _shader
	_shader = Shader.new()
	_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, world_vertex_coords, shadows_disabled;
""" + preload("res://physics/wave_surface.gd").shader_code() + """

uniform sampler2D samples : filter_nearest, repeat_disable;
uniform int capacity = 512;
uniform float now = 0.0;
uniform float water_level = 0.0;
uniform float max_gap = %f;
uniform float spread = %f;
uniform vec4 foam_color : source_color = vec4(0.90, 0.98, 1.0, 0.9);

varying float age_fraction;
varying float foam_strength;
varying vec3 world_position;

float foam_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float foam_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(foam_hash(i), foam_hash(i + vec2(1.0, 0.0)), f.x),
		mix(foam_hash(i + vec2(0.0, 1.0)), foam_hash(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	int slot_a = int(UV.y + 0.5);
	int slot_b = (slot_a + 1) %% capacity;
	vec4 a0 = texelFetch(samples, ivec2(slot_a, 0), 0);
	vec4 a1 = texelFetch(samples, ivec2(slot_a, 1), 0);
	vec4 b0 = texelFetch(samples, ivec2(slot_b, 0), 0);
	vec4 b1 = texelFetch(samples, ivec2(slot_b, 1), 0);
	// Join only consecutive samples of one strip, while both are alive.
	bool joined = b0.z > a0.z && b0.z - a0.z < max_gap && b1.z > 0.0 && now - a0.z < a0.w;
	bool far_end = UV2.y > 0.5;
	vec4 s0 = far_end ? b0 : a0;
	vec4 s1 = far_end ? b1 : a1;
	float age = max(now - s0.z, 0.0);
	// Fresh foam spreads fast behind the fin, then keeps drifting apart.
	float width = s1.w + spread * sqrt(age);
	vec2 centre = s0.xy;
	vec2 position = joined ? centre + s1.xy * (UV.x - 0.5) * width : a0.xy;
	VERTEX = vec3(position.x, water_level + surface(position).x + 0.03, position.y);
	age_fraction = clamp(age / max(s0.w, 0.1), 0.0, 1.0);
	foam_strength = joined ? abs(s1.z) : 0.0;
	world_position = VERTEX;
}

void fragment() {
	float age = age_fraction;
	// Foam is anchored in world space: it stays where it was laid and
	// dissolves into lace as it ages instead of scrolling with the board.
	vec2 p = world_position.xz;
	// Ragged edges: the strip's border wanders instead of running straight.
	float across = abs(UV.x * 2.0 - 1.0) + (foam_noise(p * 0.9 + 11.0) - 0.5) * 0.45;
	float lace = foam_noise(p * 1.6) * 0.5 + foam_noise(p * 4.1 + 7.1) * 0.32 + foam_noise(p * 10.0) * 0.18;
	// Broad patches survive longest, so old foam lingers as islands of lace.
	float patches = foam_noise(p * 0.45 + 3.3);
	float threshold = mix(0.44, 0.84, sqrt(age)) - patches * 0.16 * age;
	float foam = smoothstep(threshold, threshold + 0.12, lace + (1.0 - across) * 0.12);
	float edges = 1.0 - smoothstep(0.55, 0.95, across);
	// Fresh white water directly behind the fin, streaked along the track.
	float streaks = 0.6 + 0.4 * foam_noise(vec2(UV.x * 9.0, p.x * 0.3 + p.y * 0.3));
	float churn = (1.0 - smoothstep(0.0, 0.07, age)) * (1.0 - smoothstep(0.05, 0.45, across)) * streaks * 0.9;
	float fade = 1.0 - smoothstep(0.5, 1.0, age);
	ALBEDO = foam_color.rgb;
	ALPHA = clamp(max(foam * edges * mix(0.8, 0.38, age), churn), 0.0, 1.0) * fade * foam_strength * foam_color.a;
}
""" % [MAX_GAP_SECONDS, SPREAD]
	return _shader

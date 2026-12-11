class_name ShaderScatter
extends RefCounted

## Particle-free effects for the Performance preset: a static mesh of seeded
## quads whose vertex shader moves every quad, so rain streaks and spray specks
## cost one draw call and no particle simulation. Each quad's four vertices
## share a random seed in COLOR, and UV marks the corner.

const RAIN_STREAKS := 700
const SPRAY_SPECKS := 64
## Camera-centred box the rain wraps through, in metres.
const RAIN_BOX := Vector3(30.0, 18.0, 30.0)


## Rain streaks falling through a box that follows the camera. `amount`
## (0..1) culls streaks for lighter rain, and `wind` slants them.
static func rain_sheet() -> MeshInstance3D:
	var sheet := MeshInstance3D.new()
	sheet.name = "RainScatter"
	sheet.mesh = _seeded_quads(RAIN_STREAKS, 2711)
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Vertices are placed around the camera in the shader, so never cull.
	sheet.custom_aabb = AABB(Vector3(-1.0e5, -1.0e5, -1.0e5), Vector3(2.0e5, 2.0e5, 2.0e5))
	sheet.set_meta("presentation_effect", "rain_scatter")
	var material := ShaderMaterial.new()
	material.shader = _shader(_RAIN_CODE)
	material.set_shader_parameter("box", RAIN_BOX)
	sheet.material_override = material
	return sheet


## Spray specks thrown back off the board's rail in ballistic arcs, in the
## node's own space. `intensity` (0..1) thins and slows them.
static func spray_sheet() -> MeshInstance3D:
	var sheet := MeshInstance3D.new()
	sheet.name = "SprayScatter"
	sheet.mesh = _seeded_quads(SPRAY_SPECKS, 913)
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sheet.custom_aabb = AABB(Vector3(-4.0, -1.0, -1.0), Vector3(8.0, 5.0, 9.0))
	sheet.set_meta("presentation_effect", "spray_scatter")
	var material := ShaderMaterial.new()
	material.shader = _shader(_SPRAY_CODE)
	sheet.material_override = material
	return sheet


static var _shaders := {}

static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var shader := Shader.new()
		shader.code = code
		_shaders[code] = shader
	return _shaders[code]


static func _seeded_quads(count: int, scatter_seed: int) -> ArrayMesh:
	var random := RandomNumberGenerator.new()
	random.seed = scatter_seed
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var corners := [Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
	for quad in count:
		var quad_seed := Color(random.randf(), random.randf(), random.randf(), random.randf())
		for corner in corners:
			vertices.append(Vector3.ZERO)
			uvs.append(corner)
			colors.append(quad_seed)
		var base := quad * 4
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


const _RAIN_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, world_vertex_coords, shadows_disabled;

uniform vec3 box = vec3(30.0, 18.0, 30.0);
uniform float amount : hint_range(0.0, 1.0) = 1.0;
uniform float fall_speed = 19.0;
uniform float streak_length = 0.8;
uniform vec3 wind = vec3(1.2, 0.0, 0.5);
uniform vec4 tint : source_color = vec4(0.78, 0.92, 1.0, 0.45);

varying float streak_alpha;

void vertex() {
    vec4 seed = COLOR;
    // Each streak falls through the camera's box and wraps, anchored in world
    // space so turning or moving the camera never drags the rain along.
    vec3 fall = normalize(vec3(wind.x, -fall_speed, wind.z));
    float speed = fall_speed * (0.85 + seed.w * 0.3);
    vec3 drift = fall * speed * TIME;
    vec3 origin = seed.xyz * box + drift;
    vec3 local = mod(origin - CAMERA_POSITION_WORLD, box) - box * 0.5;
    vec3 centre = CAMERA_POSITION_WORLD + local;
    // Face the camera about the fall axis.
    vec3 to_camera = normalize(CAMERA_POSITION_WORLD - centre);
    vec3 side = normalize(cross(fall, to_camera));
    float width = 0.012 + 0.01 * seed.y;
    VERTEX = centre + side * (UV.x - 0.5) * width + fall * (UV.y - 0.5) * streak_length;
    // Thin out for lighter rain and hide streaks right at the lens.
    float present = step(seed.w, amount);
    streak_alpha = present * smoothstep(1.5, 3.5, length(local));
    if (present < 0.5) {
        VERTEX = CAMERA_POSITION_WORLD - vec3(0.0, 1000.0, 0.0);
    }
}

void fragment() {
    float along = UV.y;
    float across = abs(UV.x * 2.0 - 1.0);
    ALBEDO = tint.rgb;
    ALPHA = tint.a * streak_alpha * smoothstep(0.0, 0.5, along) * (1.0 - across * across);
}
"""


const _SPRAY_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float speed_scale = 1.0;
uniform float lifetime = 0.62;
uniform vec4 tint : source_color = vec4(0.90, 0.98, 1.0, 0.85);
// Launch direction in the board's space: up and back off the rail.
uniform vec3 launch = vec3(0.0, 0.44, 1.0);
uniform float gravity = 8.2;

varying float speck_alpha;

void vertex() {
    vec4 seed = COLOR;
    float age = fract(TIME / lifetime + seed.x);
    float t = age * lifetime;
    // Spread the launch inside a cone and along the rail.
    vec3 direction = normalize(launch + vec3((seed.y - 0.5) * 0.9, (seed.z - 0.5) * 0.35, (seed.w - 0.5) * 0.4));
    float velocity = mix(1.8, 6.6, seed.z) * speed_scale;
    vec3 start = vec3((seed.w - 0.5) * 1.1, 0.0, (seed.y - 0.5) * 0.24);
    vec3 centre = start + direction * velocity * t + vec3(0.0, -0.5 * gravity * t * t, 0.0);
    // Swell off the rail, then shrink into mist.
    float size = mix(0.05, 0.16, seed.y) * (smoothstep(0.0, 0.25, age) * (1.0 - age * 0.8));
    vec3 view_centre = (MODELVIEW_MATRIX * vec4(centre, 1.0)).xyz;
    vec2 corner = (UV - 0.5) * vec2(size * 0.55, size * 1.4);
    POSITION = PROJECTION_MATRIX * vec4(view_centre + vec3(corner, 0.0), 1.0);
    // A speck that falls back to the water is gone.
    speck_alpha = step(fract(seed.x * 7.13), intensity) * (1.0 - age) * step(-0.04, centre.y);
}

void fragment() {
    float round_drop = 1.0 - smoothstep(0.2, 0.5, length(UV - 0.5));
    ALBEDO = tint.rgb;
    ALPHA = tint.a * round_drop * speck_alpha;
}
"""

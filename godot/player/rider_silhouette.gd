class_name RiderSilhouette
extends RefCounted

## Shows the rider's outline through a wave face or the sail. An overlay on
## the rider's meshes draws last, without depth testing, and keeps only the
## pixels where the water or the canopy lies between the camera and the
## rider: the water from the shared wave function, the canopy from its plane.
## Neither the sea nor the sail has to write depth, and the rider's own body
## never counts as cover.

const COLOR := Color(0.74, 0.95, 1.0, 0.8)
## The canopy in its own space: tack, head and clew on the sail's x plane.
const CANOPY_TACK := Vector2(0.02, 0.2)
const CANOPY_HEAD := Vector2(0.02, 4.22)
const CANOPY_CLEW := Vector2(2.2, 0.76)
const CANOPY_PLANE_X := -0.035

static var _shader: Shader

## Shared overlay material applied to every rider mesh while enabled.
var material: ShaderMaterial
var _meshes: Array[MeshInstance3D] = []
var _canopy: Node3D
var _enabled := false


# Overlays every rider mesh under rider_rig, using canopy as the sail canopy plane.
func _init(rider_rig: Node3D, canopy: Node3D) -> void:
	_canopy = canopy
	material = ShaderMaterial.new()
	material.shader = _silhouette_shader()
	# After the sea and the sail, whatever their distance.
	material.render_priority = 100
	material.set_shader_parameter("silhouette_color", COLOR)
	material.set_shader_parameter("canopy_tack", CANOPY_TACK)
	material.set_shader_parameter("canopy_head", CANOPY_HEAD)
	material.set_shader_parameter("canopy_clew", CANOPY_CLEW)
	material.set_shader_parameter("canopy_plane_x", CANOPY_PLANE_X)
	material.set_shader_parameter("water_level", GameConfig.WATER_LEVEL)
	if rider_rig == null:
		return
	for node in rider_rig.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(node as MeshInstance3D)


## Attaches or removes the silhouette overlay material across all tracked rider meshes.
func set_enabled(enabled: bool) -> void:
	if enabled == _enabled:
		return
	_enabled = enabled
	for mesh in _meshes:
		if is_instance_valid(mesh):
			mesh.material_overlay = material if enabled else null


## Follows the sea and the sail rig this tick.
func update(waves: WaveSurface, time: float) -> void:
	if not _enabled:
		return
	if waves != null:
		waves.apply_to(material, time)
	if is_instance_valid(_canopy) and _canopy.is_inside_tree():
		material.set_shader_parameter("world_to_canopy", Projection(_canopy.global_transform.affine_inverse()))
	else:
		material.set_shader_parameter("canopy_plane_x", 1.0e6)


static func _silhouette_shader() -> Shader:
	if _shader != null:
		return _shader
	_shader = Shader.new()
	_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_test_disabled, depth_draw_never, shadows_disabled;
""" + preload("res://physics/wave_surface.gd").shader_code() + """
uniform vec4 silhouette_color : source_color = vec4(0.74, 0.95, 1.0, 0.8);
uniform mat4 world_to_canopy;
uniform vec2 canopy_tack;
uniform vec2 canopy_head;
uniform vec2 canopy_clew;
uniform float canopy_plane_x = -0.035;
uniform float water_level = 0.0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float edge(vec2 a, vec2 b, vec2 p) {
	return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
}

// Does the sail canopy cross the line from this point to the camera?
bool behind_sail(vec3 point, vec3 camera) {
	vec3 a = (world_to_canopy * vec4(point, 1.0)).xyz;
	vec3 b = (world_to_canopy * vec4(camera, 1.0)).xyz;
	float da = a.x - canopy_plane_x;
	float db = b.x - canopy_plane_x;
	if (da * db >= 0.0) {
		return false;
	}
	vec3 hit = mix(a, b, da / (da - db));
	vec2 p = hit.zy;
	float e0 = edge(canopy_tack, canopy_head, p);
	float e1 = edge(canopy_head, canopy_clew, p);
	float e2 = edge(canopy_clew, canopy_tack, p);
	return (e0 <= 0.0 && e1 <= 0.0 && e2 <= 0.0) || (e0 >= 0.0 && e1 >= 0.0 && e2 >= 0.0);
}

// Does a wave rise above the line from this point toward the camera? The
// first half metre is skipped so the water lapping at the board never counts.
bool behind_water(vec3 point, vec3 camera) {
	float crest = water_level + 0.3 + wave_gain * 1.5 + big_wave_gain * 8.0;
	if (point.y > crest && camera.y > crest) {
		return false;
	}
	vec3 toward = camera - point;
	float reach = min(length(toward), 40.0);
	vec3 direction = normalize(toward);
	for (int i = 1; i <= 14; i++) {
		float s = 0.5 + (reach - 0.5) * float(i) / 14.0;
		vec3 q = point + direction * s;
		if (q.y > crest) {
			break;
		}
		if (q.y < water_level + surface(q.xz).x - 0.06) {
			return true;
		}
	}
	return false;
}

void fragment() {
	vec3 camera = CAMERA_POSITION_WORLD;
	if (!behind_water(world_position, camera) && !behind_sail(world_position, camera)) {
		discard;
	}
	// Bright at the rim, faint across the body: it reads as an outline.
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = silhouette_color.rgb;
	ALPHA = silhouette_color.a * mix(0.18, 1.0, pow(rim, 1.6));
}
"""
	return _shader

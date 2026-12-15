class_name SailTelltales
extends MeshInstance3D

## Trim telltales on the sail canopy: two streamers on each face, above the
## boom inside the clear window, so the far pair reads through the monofilm.
## They stream flat aft while the flow is attached, lift and flutter when the
## sail luffs, droop when it stalls and hang in calm air. `RiderPresentation`
## parents this node to the canopy mesh, so it shares the canopy's space, kit
## scaling and rig motion, and supplies the same `SailTrim.State` the HUD's
## trim bar shows. Presentation only: nothing here reaches the simulation.
##
## Every vertex of a streamer sits at its root, and the shader lays the ribbon
## out from there, so the motion costs no per-frame mesh work.

## Streamer roots in canopy space as (chord aft of the mast, height): the upper
## between the window's two battens, the lower between the boom and a batten.
const ROOTS: Array[Vector2] = [Vector2(0.50, 2.20), Vector2(0.50, 1.62)]
const LENGTH_METERS := 0.46
const WIDTH_METERS := 0.055
## How far each streamer stands off its face of the canopy.
const STANDOFF_METERS := 0.03
const SEGMENTS := 8
## Apparent wind at which the streamers fly fully (they hang below
## SailTrim.CALM_APPARENT_MPS).
const FULL_FLOW_MPS := 5.0
const NORMAL_MOTION_SCALE := 1.0
const REDUCED_MOTION_SCALE := 0.24
const SIGNAL_COLOR := Color(1.0, 0.86, 0.16)

## The `SailTrim.State` last supplied.
var state: int = SailTrim.State.NEUTRAL
## Smoothed 0..1 airflow: 0 hangs the streamers, 1 flies them.
var display_flow := 0.0
## Smoothed 0..1 lift of a luffing sail's streamers.
var display_lift := 0.0
## Smoothed 0..1 droop of a stalled sail's streamers.
var display_droop := 0.0

var _material: ShaderMaterial
var _reduced_motion := false


func _init() -> void:
	name = "SailTelltales"
	mesh = _make_mesh()
	# Degenerate rest vertices need explicit bounds that cover every pose.
	custom_aabb = AABB(Vector3(-0.4, ROOTS[1].y - LENGTH_METERS - 0.1, ROOTS[0].x - 0.1), Vector3(0.8, ROOTS[0].y - ROOTS[1].y + 2.0 * LENGTH_METERS + 0.2, LENGTH_METERS + 0.2))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A fixed signal colour, outside the sail's livery and style passes.
	set_meta("presentation_effect", true)
	# Only the rider the camera follows builds telltales, so the shader is
	# compiled once per session without a static cache.
	var shader := Shader.new()
	shader.code = _shader_code()
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter("signal_color", SIGNAL_COLOR)
	_material.set_shader_parameter("ribbon_length", LENGTH_METERS)
	_material.set_shader_parameter("ribbon_width", WIDTH_METERS)
	_material.set_shader_parameter("standoff", STANDOFF_METERS)
	material_override = _material
	set_reduced_motion(false)
	_apply()


## Places the streamers on a canopy whose rest surface lies on `plane_x` and
## is `thickness` deep, both in the canopy's own space.
func fit_canopy(plane_x: float, thickness: float) -> void:
	_material.set_shader_parameter("canopy_plane_x", plane_x)
	_material.set_shader_parameter("standoff", STANDOFF_METERS + thickness * 0.5)


## Moves the streamers toward `trim_state` (a `SailTrim.State`) in
## `airflow_mps` of apparent wind over the sail. `camber` is the canopy's
## signed, motion-scaled camber strength (its wind pressure times its camber
## side), so the streamers ride the cloth as it fills and flips.
func update_state(trim_state: int, airflow_mps: float, camber: float, delta: float) -> void:
	state = trim_state
	var response := 1.0 - exp(-7.0 * maxf(delta, 0.0))
	display_flow = lerpf(display_flow, smoothstep(SailTrim.CALM_APPARENT_MPS, FULL_FLOW_MPS, airflow_mps), response)
	display_lift = lerpf(display_lift, 1.0 if trim_state == SailTrim.State.LUFFING else 0.0, response)
	display_droop = lerpf(display_droop, 1.0 if trim_state == SailTrim.State.STALLED else 0.0, response)
	_material.set_shader_parameter("camber", camber)
	_apply()


## Lowers the streamers' flutter when reduced motion is enabled. Their flat,
## lifted, drooping and hanging poses still show the trim state.
func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	_material.set_shader_parameter("motion_scale", REDUCED_MOTION_SCALE if enabled else NORMAL_MOTION_SCALE)


## Returns whether reduced motion is currently applied.
func is_reduced_motion() -> bool:
	return _reduced_motion


## Freezes flutter at `seconds` for authoring previews, or restores live time
## when negative.
func set_preview_time(seconds: float) -> void:
	_material.set_shader_parameter("preview_time", seconds)


## Returns the streamers' ShaderMaterial.
func get_telltale_material() -> ShaderMaterial:
	return _material


func _apply() -> void:
	_material.set_shader_parameter("flow", display_flow)
	_material.set_shader_parameter("lift", display_lift)
	_material.set_shader_parameter("droop", display_droop)


# One ribbon per root and canopy face. UV.x runs root to tip and UV.y across
# the ribbon; COLOR.r is the face (0 or 1) and COLOR.g a flutter phase.
static func _make_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var ribbon := 0
	for root in ROOTS:
		for face in 2:
			var first := vertices.size()
			var phase := float(ribbon) / float(ROOTS.size() * 2)
			for segment in SEGMENTS + 1:
				for edge in 2:
					vertices.append(Vector3(0.0, root.y, root.x))
					uvs.append(Vector2(float(segment) / float(SEGMENTS), float(edge) - 0.5))
					colors.append(Color(float(face), phase, 0.0))
			for segment in SEGMENTS:
				var a := first + segment * 2
				indices.append_array(PackedInt32Array([a, a + 2, a + 1, a + 1, a + 2, a + 3]))
			ribbon += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result


static func _shader_code() -> String:
	return """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec4 signal_color : source_color = vec4(1.0, 0.86, 0.16, 1.0);
uniform float ribbon_length = 0.46;
uniform float ribbon_width = 0.055;
uniform float standoff = 0.03;
uniform float flow : hint_range(0.0, 1.0) = 0.0;
uniform float lift : hint_range(0.0, 1.0) = 0.0;
uniform float droop : hint_range(0.0, 1.0) = 0.0;
uniform float canopy_plane_x = 0.02;
uniform float camber : hint_range(-1.0, 1.0) = 0.0;
uniform float motion_scale : hint_range(0.0, 1.0) = 1.0;
uniform float preview_time = -1.0;

varying float along;

void vertex() {
	along = UV.x;
	float face = COLOR.r * 2.0 - 1.0;
	float phase = COLOR.g * 6.2831853;
	float clock = preview_time >= 0.0 ? preview_time : TIME;
	// Attached flow lays the ribbon flat aft with a faint ripple. A luffing
	// sail lifts it and shakes it hard. A stalled sail lets it sag and sway.
	float ripple = sin(clock * 13.0 + along * 7.0 + phase) * 0.05 * along;
	float lifted = 0.62 + sin(clock * 10.5 + phase) * 0.34 * motion_scale;
	float sagging = 1.02 + along * 0.38 + sin(clock * 2.1 + phase) * 0.14 * motion_scale;
	float flying = ripple * motion_scale * (1.0 - droop) + lift * lifted - droop * sagging;
	// Without airflow the ribbon hangs straight down its own weight.
	float angle = mix(-1.5707963, flying, flow);
	vec2 direction = vec2(sin(angle), cos(angle));
	vec2 across = vec2(direction.y, -direction.x);
	vec2 point = VERTEX.yz + direction * along * ribbon_length + across * UV.y * ribbon_width;
	// Ride the canopy's camber (SailSurfaceMaterial) so a filled sail never
	// swallows the ribbon on its leeward face.
	float height = clamp((point.x - 0.18) / 4.08, 0.0, 1.0);
	float chord = clamp((point.y - 0.02) / 2.18, 0.0, 1.0);
	float belly = camber * 0.145 * chord * sin(height * 3.14159265);
	float shake = sin(clock * 23.0 + along * 11.0 + phase) * 0.045 * along * lift * flow * motion_scale;
	VERTEX = vec3(canopy_plane_x + belly + face * (standoff + abs(shake)), point.x, point.y);
}

void fragment() {
	// A darker root and tip keep the ribbon's length readable against film.
	float tip = smoothstep(0.86, 1.0, along);
	ALBEDO = mix(signal_color.rgb, signal_color.rgb * 0.55, max(tip, 1.0 - smoothstep(0.0, 0.08, along)));
}
"""

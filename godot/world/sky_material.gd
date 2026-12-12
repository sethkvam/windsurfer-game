class_name SkyMaterial
extends RefCounted

## Stylised daytime sky with a zenith-to-horizon gradient, sun disc and glow,
## soft static clouds, and horizon haze that meets the sea. StyleDirector owns
## the colours and cloud cover, and clouds stay time-independent so the
## radiance map never re-renders per frame.

## Creates a daytime sky shader material with default coastal colours.
static func create() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _shader_code()
	var material := ShaderMaterial.new()
	material.shader = shader
	apply_colors(material, Color("377f9f"), Color("a8d8d2"), Color("24434b"), 0.35, 0.0)
	return material

## Updates the sky gradient colours, cloud coverage, and storm darkening on `material`.
static func apply_colors(
	material: ShaderMaterial,
	zenith: Color,
	horizon: Color,
	ground: Color,
	cloud_coverage: float,
	storminess: float
) -> void:
	if material == null:
		return
	material.set_shader_parameter("zenith_color", zenith)
	material.set_shader_parameter("horizon_color", horizon)
	material.set_shader_parameter("ground_color", ground)
	material.set_shader_parameter("cloud_coverage", clampf(cloud_coverage, 0.0, 1.0))
	material.set_shader_parameter("storminess", clampf(storminess, 0.0, 1.0))

## Adds a warm horizon glow under a low sun from TimeOfDay. Zero strength
## leaves the midday sky unchanged.
static func apply_glow(material: ShaderMaterial, glow: Color, strength: float) -> void:
	if material == null:
		return
	material.set_shader_parameter("glow_color", glow)
	material.set_shader_parameter("glow_strength", clampf(strength, 0.0, 2.0))

static func _shader_code() -> String:
	return """
shader_type sky;

uniform vec4 zenith_color : source_color = vec4(0.22, 0.50, 0.62, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.66, 0.85, 0.82, 1.0);
uniform vec4 ground_color : source_color = vec4(0.14, 0.26, 0.29, 1.0);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.35;
uniform float storminess : hint_range(0.0, 1.0) = 0.0;
uniform vec4 glow_color : source_color = vec4(1.0, 0.62, 0.38, 1.0);
uniform float glow_strength : hint_range(0.0, 2.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int octave = 0; octave < 5; octave++) {
		value += amplitude * noise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		amplitude *= 0.5;
	}
	return value;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float height = dir.y;
	float up = clamp(height, 0.0, 1.0);
	vec3 color = mix(horizon_color.rgb, zenith_color.rgb, pow(smoothstep(0.0, 1.0, up), 0.6));
	// Below the horizon the sky continues as distant sea haze, never a band.
	color = mix(color, ground_color.rgb, smoothstep(0.0, -0.22, height));

	vec3 sun_dir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : normalize(vec3(-0.4, 0.6, -0.5));
	vec3 sun_tint = LIGHT0_ENABLED ? LIGHT0_COLOR : vec3(1.0, 0.92, 0.78);
	float sun_dot = max(dot(dir, sun_dir), 0.0);
	float clear = 1.0 - storminess * 0.85;
	vec3 glow = sun_tint * (pow(sun_dot, 8.0) * 0.18 + pow(sun_dot, 96.0) * 0.45) * clear;
	color += glow;
	// Low sun: a warm band hugs the horizon, brightest under the sun and
	// fading round to the opposite sky.
	vec2 sun_flat = sun_dir.xz / max(length(sun_dir.xz), 0.0001);
	float toward_sun = dot(dir.xz / max(length(dir.xz), 0.0001), sun_flat) * 0.5 + 0.5;
	float band = exp(-abs(height - 0.02) * 9.0);
	color = mix(color, glow_color.rgb, clamp(band * (0.25 + 0.75 * toward_sun * toward_sun) * glow_strength * clear, 0.0, 0.85));

	// Clouds live on a flat layer above the camera, fading into the haze.
	if (height > 0.0) {
		vec2 cloud_uv = dir.xz / (height + 0.08) * 0.55;
		float shape = fbm(cloud_uv + vec2(3.7, 1.9));
		float detail = fbm(cloud_uv * 3.1 + vec2(1.3, 7.7));
		float threshold = mix(0.72, 0.30, cloud_coverage);
		float density = smoothstep(threshold, threshold + 0.22, shape * 0.78 + detail * 0.30);
		density *= smoothstep(0.0, 0.16, height);
		float shade = smoothstep(0.25, 0.85, detail);
		// A low sun paints the clouds in its own colour.
		vec3 lit = mix(vec3(0.97, 0.97, 0.95), sun_tint, 0.18 + glow_strength * 0.35) * mix(1.0, 0.62, storminess);
		vec3 shadowed = mix(horizon_color.rgb * 0.82, vec3(0.42, 0.46, 0.52), storminess);
		vec3 cloud = mix(shadowed, lit, shade) + sun_tint * pow(sun_dot, 12.0) * 0.25 * clear;
		color = mix(color, cloud, density * mix(0.85, 0.95, storminess));
	}

	// Sun disc stays above the clouds only in clear weather.
	float disc = smoothstep(0.9993, 0.9996, sun_dot) * clear;
	color += sun_tint * disc * 2.2;
	COLOR = color;
}
"""

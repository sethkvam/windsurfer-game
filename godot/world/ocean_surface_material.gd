class_name OceanSurfaceMaterial
extends RefCounted

## Texture-free ocean shading. WaveSurface exclusively supplies displacement;
## StyleDirector and accessibility settings control only color and decoration.

const RENDER_PRIORITY := -1

static func create(reduced_motion := false) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _shader_code()
	var material := ShaderMaterial.new()
	material.shader = shader
	# Reading the depth texture makes the ocean a transparent draw, sorted by
	# its AABB centre at the world origin. Draw it before every other
	# transparent surface so it never paints over the sail canopy (A22).
	material.render_priority = RENDER_PRIORITY
	material.set_shader_parameter("shallow_color", Color(0.09, 0.52, 0.62, 1.0))
	material.set_shader_parameter("deep_color", Color(0.012, 0.12, 0.24, 1.0))
	material.set_shader_parameter("foam_strength", 0.46)
	material.set_shader_parameter("specular_strength", 0.62)
	material.set_shader_parameter("shore_foam_color", Color(0.86, 0.97, 1.0, 1.0))
	material.set_shader_parameter("shore_foam_width", 2.6)
	material.set_shader_parameter("shore_foam_strength", 0.78)
	material.set_shader_parameter("shore_flow_speed", 0.46)
	material.set_shader_parameter("sun_direction", Vector3(-0.42, 0.78, -0.46).normalized())
	preload("res://physics/wave_surface.gd").new().apply_to(material, 0.0)
	apply_reduced_motion(material, reduced_motion)
	return material

static func apply_reduced_motion(material: ShaderMaterial, reduced_motion: bool) -> void:
	if material == null:
		return
	material.set_shader_parameter("shore_flow_speed", 0.10 if reduced_motion else 0.46)

static func _shader_code() -> String:
	return """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 shallow_color : source_color = vec4(0.09, 0.52, 0.62, 1.0);
uniform vec4 deep_color : source_color = vec4(0.012, 0.12, 0.24, 1.0);
""" + preload("res://physics/wave_surface.gd").shader_code() + """
uniform float stylization = 0.0;
uniform vec4 sky_horizon : source_color = vec4(0.39, 0.55, 0.64, 1.0);
uniform vec4 sky_zenith : source_color = vec4(0.13, 0.29, 0.46, 1.0);
uniform vec4 sun_color : source_color = vec4(1.0, 0.84, 0.60, 1.0);
uniform float foam_strength : hint_range(0.0, 2.0) = 0.46;
uniform float specular_strength : hint_range(0.0, 2.0) = 0.62;
uniform vec4 shore_foam_color : source_color = vec4(0.86, 0.97, 1.0, 1.0);
uniform float shore_foam_width : hint_range(0.2, 6.0) = 2.6;
uniform float shore_foam_strength : hint_range(0.0, 2.0) = 0.78;
uniform float shore_flow_speed : hint_range(0.0, 2.0) = 0.46;
uniform vec3 sun_direction = vec3(-0.42, 0.78, -0.46);
// WindField.apply_gusts_to publishes the travelling gust band.
uniform float gust_cycles = 0.0;
uniform vec2 gust_along = vec2(1.0, 0.0);
uniform float gust_wavelength = 128.0;
uniform float gust_strength = 0.0;
// WindField.apply_shadows_to publishes each sail's wind shadow: the caster's
// x, z and flow direction, then length, peak deficit and core half-width.
uniform int shadow_count = 0;
uniform vec4 shadow_casters[8];
uniform vec4 shadow_shapes[8];

varying float wave_crest;
varying vec3 wave_world_position;

float noise(vec2 p) {
    vec2 cell = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    vec4 h = fract(sin(vec4(dot(cell, vec2(127.1, 311.7)),
        dot(cell + vec2(1.0, 0.0), vec2(127.1, 311.7)),
        dot(cell + vec2(0.0, 1.0), vec2(127.1, 311.7)),
        dot(cell + vec2(1.0), vec2(127.1, 311.7)))) * 43758.5453);
    return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

// The same phase and envelope as WindField.sample_at. Noise wobbles the band
// edges by up to 8 m and thins it into patches, so the gust reads as cat's paws
// rather than a ruled stripe; it never shades water outside the band.
float gust_presence(vec2 p) {
    float edge = (noise(p * 0.02) - 0.5) * 0.12;
    float wave = 0.5 + 0.5 * sin(TAU * (gust_cycles - dot(p, gust_along) / gust_wavelength + edge));
    float patches = mix(0.5, 1.0, noise(p * 0.045 - gust_along * wave_time * 0.3));
    return wave * wave * (3.0 - 2.0 * wave) * patches * gust_strength;
}

// The same wake profile as WindField.shadow_deficit_at, eased so its whole
// length reads, and combed into lanes that drift along the flow so it reads
// as moving air: the air there is slower, so the ripples die down.
float shadow_presence(vec2 p) {
    float clear_air = 1.0;
    for (int i = 0; i < shadow_count; i++) {
        vec4 caster = shadow_casters[i];
        vec4 shape = shadow_shapes[i];
        vec2 offset = p - caster.xy;
        float along = dot(offset, caster.zw);
        if (along <= 0.0 || along >= shape.x) {
            continue;
        }
        float across = offset.y * caster.z - offset.x * caster.w;
        float half_width = shape.z + 0.22 * along;
        float lateral = exp(-(across * across) / (half_width * half_width));
        float fade = pow(1.0 - along / shape.x, 1.5) * smoothstep(0.0, shape.z, along);
        float lanes = mix(0.5, 1.0, noise(vec2(along * 0.07 - wave_time * 0.6, across * 0.8 + float(i) * 17.0)));
        clear_air *= 1.0 - shape.y * fade * lateral * lanes;
    }
    return clamp(pow(1.0 - clear_air, 0.75) * 2.4, 0.0, 1.0);
}

void vertex() {
    vec2 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
    vec3 sample = surface(p);
    VERTEX.y += sample.x;
    NORMAL = normalize(vec3(-sample.y, 1.0, -sample.z));
    wave_crest = sample.x;
    wave_world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    vec2 p = wave_world_position.xz;
    vec3 sample = surface(p);
    float gust = gust_presence(p);
    float shadow = shadow_presence(p);
    // Small capillary ripples perturb lighting only. Fade subpixel detail at
    // distance so the horizon does not sparkle or alias in first person.
    float distance_fade = 1.0 - smoothstep(18.0, 95.0, length(VERTEX));
    float ripple_warp = noise(p * 0.43 + wave_time * 0.04) * 6.0;
    vec2 ripples = vec2(
        sin(dot(p, vec2(7.1, 2.3)) - wave_time * 3.6 + ripple_warp) + 0.45 * sin(dot(p, vec2(-4.8, 8.2)) - wave_time * 4.2),
        cos(dot(p, vec2(3.7, 6.1)) - wave_time * 3.1 + ripple_warp) + 0.4 * cos(dot(p, vec2(9.2, -3.4)) - wave_time * 4.8)
    ) * 0.012 * wave_gain * distance_fade * (1.0 + gust * 1.2) * (1.0 - shadow * 0.8);
    vec3 world_normal = normalize(vec3(-sample.y - ripples.x, 1.0, -sample.z - ripples.y));
    vec3 facet = normalize(cross(dFdx(wave_world_position), dFdy(wave_world_position)));
    facet *= sign(facet.y);
    world_normal = normalize(mix(world_normal, facet, stylization * 0.65));
    NORMAL = normalize((VIEW_MATRIX * vec4(world_normal, 0.0)).xyz);
    vec3 world_view = normalize(CAMERA_POSITION_WORLD - wave_world_position);
    float facing = max(dot(world_normal, world_view), 0.0);
    float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);

    float raw_scene_depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
    #if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        vec3 depth_ndc = vec3(SCREEN_UV, raw_scene_depth) * 2.0 - 1.0;
        float geometry_mask = 1.0 - step(0.9999, raw_scene_depth);
    #else
        vec3 depth_ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_scene_depth);
        float geometry_mask = step(0.0001, raw_scene_depth);
    #endif
    vec4 reconstructed = INV_PROJECTION_MATRIX * vec4(depth_ndc, 1.0);
    vec3 scene_position = reconstructed.xyz / reconstructed.w;
    float water_to_scene = max(0.0, VERTEX.z - scene_position.z);
    float shallows = exp(-water_to_scene * 0.32) * geometry_mask;
    float crest_light = smoothstep(-0.25, 0.85, sample.x);
    vec3 water = mix(deep_color.rgb, shallow_color.rgb, clamp(shallows * 0.7 + crest_light * 0.24, 0.0, 1.0));
    // Gusts roughen the surface into darker cat's paws: deeper body colour
    // and less mirrored sky, which is what keeps them visible at a distance.
    water = mix(water, deep_color.rgb * 0.4, gust * 0.8);
    // Broad sky response plus a narrow warm glint. All directions are world
    // space: turning the camera must not rotate the sun on the ocean.
    vec3 reflected = reflect(-world_view, world_normal);
    float sky_height = smoothstep(-0.1, 0.65, reflected.y);
    vec3 sky = mix(sky_horizon.rgb, sky_zenith.rgb, sky_height);
    water = mix(water, sky, fresnel * 0.72 * (1.0 - gust * 0.55));
    // A wind shadow leaves a slick: smoother, paler water that mirrors more
    // sky, the way calm air behind a sail looks from the water.
    water = mix(water, mix(shallow_color.rgb, sky, 0.6) * 1.12, shadow * 0.32);
    // Sunlight scattering through thin wave crests: turquoise glow when the
    // camera looks toward the sun across the swell.
    vec3 sun_level = normalize(vec3(sun_direction.x, sun_direction.y * 0.35, sun_direction.z));
    float backlit = pow(clamp(dot(-world_view, sun_level), 0.0, 1.0), 3.0);
    float crest_thin = smoothstep(-0.1, 0.9, sample.x) * (1.0 - facing * 0.6);
    vec3 scatter_color = mix(shallow_color.rgb, vec3(0.22, 0.86, 0.80), 0.55);
    water += scatter_color * (backlit * 0.55 + 0.12) * crest_thin * wave_gain;
    vec3 half_vector = normalize(world_view + normalize(sun_direction));
    float sun_glint = pow(max(dot(world_normal, half_vector), 0.0), 240.0);
    float broad_glint = pow(max(dot(world_normal, half_vector), 0.0), 28.0);

    vec2 foam_uv = p * 0.85 + vec2(-wave_time * 0.22, wave_time * 0.09);
    float breakup = noise(foam_uv) * 0.7 + noise(foam_uv * 3.1) * 0.3;
    float crest_mask = smoothstep(0.32, 0.85, sample.x) * smoothstep(0.48, 0.73, breakup);
    crest_mask *= smoothstep(0.08, 0.28, length(sample.yz)) * wave_gain;
    // A narrow cap follows the actual long-swell ridge, including set lulls.
    // Darken its leading face (negative along-travel gradient) to read travel.
    vec3 swell = big_surface(p);
    float along_slope = dot(swell.yz, normalize(wave_6.xy));
    float cap = smoothstep(0.6, 1.5, swell.x) * (1.0 - smoothstep(0.025, 0.10, abs(along_slope)));
    float leading_face = smoothstep(0.02, 0.22, -along_slope) * big_wave_gain;
    water = mix(water, deep_color.rgb * 0.65, leading_face * 0.3);
    crest_mask = mix(crest_mask, max(crest_mask * 0.25, cap * (0.65 + 0.35 * breakup)), big_wave_gain);
    float shoreline = (1.0 - smoothstep(0.06, shore_foam_width * 0.28, water_to_scene)) * geometry_mask;
    shoreline *= smoothstep(0.28, 0.70, breakup + 0.12 * sin(wave_time * shore_flow_speed + p.x)) * shore_foam_strength;
    float foam = clamp(crest_mask * max(foam_strength, big_wave_gain * 0.85) + shoreline, 0.0, 0.92);
    ALBEDO = mix(water, shore_foam_color.rgb * 0.7, foam);
    ROUGHNESS = mix(0.30, 0.48, foam) + gust * 0.12 - shadow * 0.14;
    METALLIC = 0.0;
    SPECULAR = 0.24 * (1.0 - gust * 0.6);
    EMISSION = sun_color.rgb * (sun_glint * 0.85 + broad_glint * 0.09) * specular_strength * (1.0 - foam);
}
"""

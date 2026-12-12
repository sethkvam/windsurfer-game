class_name WaveSurface
extends RefCounted

## Analytic multi-component ocean surface in world XZ metres and seconds,
## traveling along +direction with phase k.dot(xz) - omega * t.
## Swell turns toward sustained weather over minutes, independently of gusts.
## The renderer consumes these same component coefficients and clock.

# Long swell, secondary swell, and crossed wind chop. z is deep-water
# dispersion sqrt(g * |k|), and w is amplitude in metres at Rolling Swell.
const COMPONENTS := [
	Vector4(0.145, 0.048, 1.224, 0.56),
	Vector4(0.225, 0.135, 1.604, 0.29),
	Vector4(0.38, -0.16, 2.011, 0.16),
	Vector4(-0.27, 0.61, 2.558, 0.085),
	Vector4(0.76, 0.32, 2.844, 0.042),
	Vector4(-0.82, 0.92, 3.477, 0.022),
]
const CREST_SHAPE := 0.18
## Closely spaced 96/120 m swells form sets through interference (~74 s
## between envelopes at a fixed point). The 170 m swell adds a broad shoulder.
## Short chop stays at Rolling Swell strength because scaling it makes an unrideable sea.
const BIG_COMPONENTS := [
	Vector4(0.062133895, 0.020568462, 0.801151510, 3.1),
	Vector4(0.049707116, 0.016454769, 0.716571694, 2.1),
	Vector4(0.032957639, 0.016728098, 0.602040644, 0.6),
]
const ALL_COMPONENTS := COMPONENTS + BIG_COMPONENTS
const BIG_SEA_STATE := 3
const SEA_GAINS := [0.0, 0.22, 1.0, 1.0]
const TRANSITION_SECONDS := 2.0
const BIG_TRANSITION_SECONDS := 12.0
## Sum of all amplitudes * (1 + CREST_SHAPE), rounded up for shader culling.
const MAX_DISPLACEMENT := 9.0
const DIRECTION_TAU_SECONDS := 60.0
## Long swells shoal to calm water before fixed obstacles, so a trough cannot
## carry a board under an island or reef shelf and a crest cannot cover one.
## Calm begins this far beyond an island's waterline radius...
const SHORE_CALM_MARGIN := 3.0
## ...and inside the boundary reef's inner edge (WORLD_RADIUS - 8.4 m).
const REEF_CALM_RADIUS := 160.0
const SHOAL_DISTANCE := 40.0
static var _shoals: Array[Vector4] = []
var _from := 0.0
var _from_rate := 0.0
var _target := 0.0
var _start := 0.0
var _big_from := 0.0
var _big_from_rate := 0.0
var _big_target := 0.0
var _big_start := 0.0
## The selected condition (GameSettings.SEA_NAMES order) behind the gains.
var sea_condition := 0
var _direction_from := 0.0
var _direction_rate := 0.0
var _direction_target := 0.0
var _direction_start := 0.0

## Sets the target swell travel direction from horizontal wind `direction` at `time`.
func set_wind_direction(direction: Vector3, time: float, immediate := false) -> void:
	if Vector2(direction.x, direction.z).length_squared() < 0.01:
		return
	var target := atan2(direction.z, direction.x) - atan2(COMPONENTS[0].y, COMPONENTS[0].x)
	if absf(wrapf(target - _direction_target, -PI, PI)) < 0.00001 and not immediate:
		return
	var current := direction_at(time)
	_direction_from = current.x
	_direction_rate = current.y
	_direction_target = current.x + wrapf(target - current.x, -PI, PI)
	_direction_start = time
	if immediate:
		_direction_from = _direction_target
		_direction_rate = 0.0


## Returns the swell rotation angle (x, radians) and angular rate (y, rad/s) at `time`.
func direction_at(time: float) -> Vector2:
	# Analytic critically damped turn. A new forecast preserves angle AND rate.
	var elapsed := maxf(time - _direction_start, 0.0)
	var offset := _direction_from - _direction_target
	var coefficient := _direction_rate + offset / DIRECTION_TAU_SECONDS
	var decay := exp(-elapsed / DIRECTION_TAU_SECONDS)
	return Vector2(_direction_target + (offset + coefficient * elapsed) * decay, (_direction_rate - coefficient * elapsed / DIRECTION_TAU_SECONDS) * decay)


## Convenience wrapper switching between Flat Water (0) and Gentle Chop (1).
func set_condition(chop: bool, time: float, immediate := false) -> void:
	set_sea_state(1 if chop else 0, time, immediate)


## Transitions the ocean surface toward sea `condition` (GameSettings.SEA_NAMES order) at `time`.
func set_sea_state(condition: int, time: float, immediate := false) -> void:
	sea_condition = clampi(condition, 0, SEA_GAINS.size() - 1)
	var target: float = SEA_GAINS[sea_condition]
	var big_target := 1.0 if condition == BIG_SEA_STATE else 0.0
	if target == _target and big_target == _big_target and not immediate:
		return
	var current := gain_at(time)
	var big_current := big_gain_at(time)
	_from = current.x
	_from_rate = current.y
	_target = target
	_start = time
	_big_from = big_current.x
	_big_from_rate = big_current.y
	_big_target = big_target
	_big_start = time
	if immediate:
		_from = target
		_from_rate = 0.0
		_big_from = big_target
		_big_from_rate = 0.0


## Returns the chop and rolling-swell gain (x) and its time derivative (y) at `time`.
func gain_at(time: float) -> Vector2:
	return _blend_gain(_from, _from_rate, _target, (time - _start), TRANSITION_SECONDS)


## Returns the big-wave swell gain (x) and its time derivative (y) at `time`.
func big_gain_at(time: float) -> Vector2:
	return _blend_gain(_big_from, _big_from_rate, _big_target, (time - _big_start), BIG_TRANSITION_SECONDS)

## Every transition behind sample_at, so an online client can sample exactly
## the host's sea (see WindField.host_state).
func export_state() -> PackedFloat64Array:
	return PackedFloat64Array([_from, _from_rate, _target, _start, _big_from, _big_from_rate, _big_target, _big_start, _direction_from, _direction_rate, _direction_target, _direction_start])

## Adopts a host's export_state. Anything malformed is rejected unchanged.
func import_state(state: Variant) -> bool:
	if not state is PackedFloat64Array or (state as PackedFloat64Array).size() != 12:
		return false
	var values := state as PackedFloat64Array
	for value in values:
		if not is_finite(value):
			return false
	_from = values[0]
	_from_rate = values[1]
	_target = values[2]
	_start = values[3]
	_big_from = values[4]
	_big_from_rate = values[5]
	_big_target = values[6]
	_big_start = values[7]
	_direction_from = values[8]
	_direction_rate = values[9]
	_direction_target = values[10]
	_direction_start = values[11]
	return true

static func _blend_gain(from: float, rate: float, target: float, elapsed: float, duration: float) -> Vector2:
	var u := clampf(elapsed / duration, 0.0, 1.0)
	var blend := u * u * (3.0 - 2.0 * u)
	var tangent := u * (1.0 - u) * (1.0 - u)
	return Vector2(lerpf(from, target, blend) + rate * duration * tangent, (target - from) * 6.0 * u * (1.0 - u) / duration + rate * (1.0 - 4.0 * u + 3.0 * u * u))

## Samples water height, surface normal, orbital velocity, vertical elevation
## rate, and XZ gradient at world `position` and `time`.
func sample_at(position: Vector3, time: float) -> Dictionary:
	var small_gain := gain_at(time)
	var big_gain := big_gain_at(time)
	var direction := direction_at(time)
	var height := 0.0
	var gradient := Vector2.ZERO
	var vertical_speed := 0.0
	var orbital := Vector2.ZERO
	var swell_height := 0.0
	var swell_gradient := Vector2.ZERO
	var swell_speed := 0.0
	var swell_orbital := Vector2.ZERO
	for i in ALL_COMPONENTS.size():
		var big := i >= COMPONENTS.size()
		var gain := big_gain if big else small_gain
		if gain == Vector2.ZERO:
			continue
		var component: Vector4 = ALL_COMPONENTS[i]
		var k := Vector2(component.x, component.y).rotated(direction.x)
		var k_rate := Vector2(-k.y, k.x) * direction.y
		var phase := k.x * position.x + k.y * position.z - component.z * time + float(i) * 1.71
		# A bound second harmonic narrows crests and broadens troughs without
		# folding the height field. Keep its derivative exact for contact.
		var shape := sin(phase) - CREST_SHAPE * cos(2.0 * phase)
		var derivative := cos(phase) + 2.0 * CREST_SHAPE * sin(2.0 * phase)
		var wave := component.w * shape
		var wave_height := gain.x * wave
		var wave_gradient := k * component.w * derivative * gain.x
		var wave_speed := gain.y * wave + gain.x * component.w * (k_rate.dot(Vector2(position.x, position.z)) - component.z) * derivative
		var wave_orbital := k.normalized() * component.z * component.w * shape * gain.x
		if big:
			swell_height += wave_height
			swell_gradient += wave_gradient
			swell_speed += wave_speed
			swell_orbital += wave_orbital
		else:
			height += wave_height
			gradient += wave_gradient
			vertical_speed += wave_speed
			orbital += wave_orbital
	if big_gain != Vector2.ZERO:
		var shelter := swell_shelter(position.x, position.z)
		height += shelter.x * swell_height
		gradient += shelter.x * swell_gradient + swell_height * Vector2(shelter.y, shelter.z)
		vertical_speed += shelter.x * swell_speed
		orbital += shelter.x * swell_orbital
	# The fluid moves horizontally along the traveling crest. Its vertical
	# velocity satisfies the surface kinematic boundary: Dh/Dt = dh/dt + u.grad(h).
	return {"height": GameConfig.WATER_LEVEL + height, "normal": Vector3(-gradient.x, 1.0, -gradient.y).normalized(), "velocity": Vector3(orbital.x, vertical_speed + orbital.dot(gradient), orbital.y), "elevation_rate": vertical_speed, "gradient": gradient}

## Long-swell strength (1 open water, 0 calm) and its XZ gradient.
static func swell_shelter(x: float, z: float) -> Vector3:
	var strength := 1.0
	var gradient := Vector2.ZERO
	for shoal in shoals():
		var offset := Vector2(x - shoal.x, z - shoal.y)
		var distance := maxf(offset.length(), 0.0001)
		var u := clampf((distance - shoal.z) / (shoal.w - shoal.z), 0.0, 1.0)
		var fade := u * u * (3.0 - 2.0 * u)
		var fade_gradient := offset / distance * 6.0 * u * (1.0 - u) / (shoal.w - shoal.z)
		gradient = gradient * fade + fade_gradient * strength
		strength *= fade
	return Vector3(strength, gradient.x, gradient.y)

## Returns shoaling zones as Vector4(center_x, center_z, calm_distance, open_water_distance).
## The boundary reef fades outward toward open water.
static func shoals() -> Array[Vector4]:
	if _shoals.is_empty():
		for island in GameConfig.ISLANDS:
			var calm: float = island[2] + SHORE_CALM_MARGIN
			_shoals.append(Vector4(island[1].x, island[1].z, calm, calm + SHOAL_DISTANCE))
		_shoals.append(Vector4(0.0, 0.0, REEF_CALM_RADIUS, REEF_CALM_RADIUS - SHOAL_DISTANCE))
	return _shoals


## Uploads current wave time, gains, and rotated wave vectors to an ocean `material`.
func apply_to(material: ShaderMaterial, time: float) -> void:
	material.set_shader_parameter("wave_time", time)
	material.set_shader_parameter("wave_gain", gain_at(time).x)
	material.set_shader_parameter("big_wave_gain", big_gain_at(time).x)
	material.set_shader_parameter("crest_shape", CREST_SHAPE)
	var angle := direction_at(time).x
	for i in ALL_COMPONENTS.size():
		var component: Vector4 = ALL_COMPONENTS[i]
		var k := Vector2(component.x, component.y).rotated(angle)
		material.set_shader_parameter("wave_%d" % i, Vector4(k.x, k.y, component.z, component.w))


## Shared shader fragment for ocean geometry and water-conforming wake ribbons.
static func shader_code() -> String:
	var shoal_calls := ""
	for shoal in shoals():
		shoal_calls += "    shelter = shoal(p, vec4(%.4f, %.4f, %.4f, %.4f), shelter);\n" % [shoal.x, shoal.y, shoal.z, shoal.w]
	return """
uniform float wave_time = 0.0;
uniform float wave_gain = 0.0;
uniform float big_wave_gain = 0.0;
uniform float crest_shape = 0.18;
uniform vec4 wave_0;
uniform vec4 wave_1;
uniform vec4 wave_2;
uniform vec4 wave_3;
uniform vec4 wave_4;
uniform vec4 wave_5;
uniform vec4 wave_6;
uniform vec4 wave_7;
uniform vec4 wave_8;
vec3 wave_sample(vec2 p, vec4 wave, float offset, float gain) {
    float phase = dot(p, wave.xy) - wave.z * wave_time + offset;
    float shape = sin(phase) - crest_shape * cos(2.0 * phase);
    float derivative = cos(phase) + 2.0 * crest_shape * sin(2.0 * phase);
    return vec3(shape, derivative * wave.xy) * wave.w * gain;
}
// WaveSurface.swell_shelter: long swells calm before islands and the reef.
vec3 shoal(vec2 p, vec4 s, vec3 shelter) {
    vec2 offset = p - s.xy;
    float d = max(length(offset), 0.0001);
    float u = clamp((d - s.z) / (s.w - s.z), 0.0, 1.0);
    float fade = u * u * (3.0 - 2.0 * u);
    vec2 fade_gradient = offset / d * 6.0 * u * (1.0 - u) / (s.w - s.z);
    return vec3(shelter.x * fade, shelter.yz * fade + fade_gradient * shelter.x);
}
// The same long swells supply both contact geometry and crest cues.
vec3 big_surface(vec2 p) {
    vec3 swell = wave_sample(p, wave_6, 6.0 * 1.71, big_wave_gain)
        + wave_sample(p, wave_7, 7.0 * 1.71, big_wave_gain)
        + wave_sample(p, wave_8, 8.0 * 1.71, big_wave_gain);
    vec3 shelter = vec3(1.0, 0.0, 0.0);
""" + shoal_calls + """    return vec3(shelter.x * swell.x, shelter.x * swell.yz + swell.x * shelter.yz);
}
// The same nine waves and bound harmonic as WaveSurface.sample_at.
vec3 surface(vec2 p) {
    vec4 waves[6] = vec4[6](wave_0, wave_1, wave_2, wave_3, wave_4, wave_5);
    vec3 result = big_surface(p);
    for (int i = 0; i < 6; i++) {
        result += wave_sample(p, waves[i], float(i) * 1.71, wave_gain);
    }
    return result;
}

"""
